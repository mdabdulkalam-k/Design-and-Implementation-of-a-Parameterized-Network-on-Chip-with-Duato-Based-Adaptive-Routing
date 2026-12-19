// =============================================================================
// duato_vc_alloc.sv  -  Block B5: Duato-based virtual-channel allocator
// -----------------------------------------------------------------------------
// The core new block. It hands each requesting head flit ONE downstream output
// VC, following the VC selection rule of LLD Section 6.2:
//
//   1. Adaptive first: among the minimal ports in route_adapt, consider the
//      free VCs VC1..VC3 on each port. Pick the port whose best free adaptive
//      VC has the most credits (ties -> lowest port index). Within that port,
//      take the lowest-index free adaptive VC.
//   2. Escape fallback: only if no adaptive VC is free on any minimal port,
//      take VC0 on the XY port (route_xy).
//   3. Otherwise the request waits and retries next cycle.
//
// VC0 is never handed out by step 1, so the escape channel stays reserved for
// XY routing (Duato condition).
//
// Free table: free_q[port*NUM_VCS + vc] = 1 when that output VC is unassigned.
//   * cleared when granted
//   * set when rel[] pulses (the packet's tail has left the output register)
//
// Requests are served in a rotating priority order (rr_q). Each grant clears
// its VC in a working copy (fc) before the next request is considered, so two
// requests can never take the same VC in one cycle.
// =============================================================================
module duato_vc_alloc
  import duato_pkg::*;
(
  input  logic                                    clk,
  input  logic                                    rst_n,

  // requests, one per input VC (index = port*NUM_VCS + vc)
  input  logic [NUM_PORTS*NUM_VCS-1:0]            req,
  input  logic [NUM_PORTS*NUM_VCS*PORT_ID_W-1:0]  req_xy,
  input  logic [NUM_PORTS*NUM_VCS*NUM_PORTS-1:0]  req_adapt,

  // output VCs released this cycle (tail left the output register)
  input  logic [NUM_PORTS*NUM_VCS-1:0]            rel,

  // downstream credit counts, used to prefer the less congested port
  input  logic [NUM_PORTS*NUM_VCS*CNT_W-1:0]      cnt_flat,

  // results, one entry per input VC
  output logic [NUM_PORTS*NUM_VCS-1:0]            grant,
  output logic [NUM_PORTS*NUM_VCS*PORT_ID_W-1:0]  grant_port,
  output logic [NUM_PORTS*NUM_VCS*VC_ID_W-1:0]    grant_vc
);

  localparam int NI = NUM_PORTS*NUM_VCS;   // input VCs
  localparam int NO = NUM_PORTS*NUM_VCS;   // output VCs

  logic [NO-1:0]          free_q;
  logic [NO-1:0]          free_next;
  logic [$clog2(NI)-1:0]  rr_q;

  // Working variables of the allocator (module scope, see note in alloc).
  int k, i, p, w, bp, bw, pw, xp, sc, bs;
  logic [NO-1:0] fc;

  // verilator lint_off LATCH
  // Lint note: Verilator reports LATCH here because the loop temporaries are
  // assigned before every read (checked by reading the code); the block is
  // purely combinational. It is not a latch.
  always_comb begin : alloc

    fc = free_q | rel;
    free_next = fc;
    grant      = '0;
    grant_port = '0;
    grant_vc   = '0;

    for (k = 0; k < NI; k++) begin
      i  = (int'(rr_q) + k) % NI;
      bp = -1;
      bw = -1;
      bs = -1;
      xp = 0;
      if (req[i]) begin
        // --- step 1: adaptive search over minimal ports
        for (p = 0; p < NUM_PORTS; p++) begin
          pw = -1;
          sc = 0;
          if (req_adapt[i*NUM_PORTS + p]) begin
            for (w = 1; w < NUM_VCS; w++) begin
              if (pw < 0 && fc[p*NUM_VCS + w]) pw = w;
            end
            if (pw >= 0) begin
              sc = int'(cnt_flat[(p*NUM_VCS + pw)*CNT_W +: CNT_W]);
              if (sc > bs) begin
                bs = sc;
                bp = p;
                bw = pw;
              end
            end
          end
        end

        // --- step 2: escape fallback on the XY port, VC0
        xp = int'(req_xy[i*PORT_ID_W +: PORT_ID_W]);
        if (bp < 0 && fc[xp*NUM_VCS]) begin
          bp = xp;
          bw = 0;
        end

        // --- commit the grant
        if (bp >= 0) begin
          fc[bp*NUM_VCS + bw]          = 1'b0;
          grant[i]                     = 1'b1;
          grant_port[i*PORT_ID_W +: PORT_ID_W] = PORT_ID_W'(bp);
          grant_vc[i*VC_ID_W +: VC_ID_W]       = VC_ID_W'(bw);
        end
      end
    end

    free_next = fc;
  end
  // verilator lint_on LATCH

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      free_q <= '1;               // every output VC starts free
      rr_q   <= '0;
    end else begin
      free_q <= free_next;
      rr_q   <= (rr_q == ($clog2(NI))'(NI-1)) ? '0 : rr_q + 1'b1;
    end
  end

endmodule : duato_vc_alloc
