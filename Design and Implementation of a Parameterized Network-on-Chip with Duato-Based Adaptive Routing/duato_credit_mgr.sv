// =============================================================================
// duato_credit_mgr.sv  -  Block B9: downstream credit counters
// -----------------------------------------------------------------------------
// One counter per OUTPUT (port, VC), 5 x 4 = 20 counters. Each counter holds
// the number of free slots in the downstream input VC FIFO.
//   * reset value = VC_DEPTH (all downstream FIFOs empty)
//   * send     : a flit was loaded into this output's register   -> count - 1
//   * credit_in: downstream freed a slot on this VC               -> count + 1
//   * both in the same cycle -> unchanged
// The counter is registered, so an incoming credit becomes visible one cycle
// later (LLD Case 3, recommended "registered" option).
// credit_ok = (count != 0) is the gate used by switch allocation.
// cnt_flat exposes the counts so VC allocation can prefer less congested ports.
// =============================================================================
module duato_credit_mgr
  import duato_pkg::*;
(
  input  logic                                clk,
  input  logic                                rst_n,
  input  logic [NUM_PORTS*NUM_VCS-1:0]        send,
  input  logic [NUM_PORTS*NUM_VCS-1:0]        credit_in,
  output logic [NUM_PORTS*NUM_VCS*CNT_W-1:0]  cnt_flat,
  output logic [NUM_PORTS*NUM_VCS-1:0]        credit_ok
);

  localparam int NO = NUM_PORTS*NUM_VCS;

  logic [CNT_W-1:0] cnt [NO];

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      for (int k = 0; k < NO; k++) cnt[k] <= CNT_W'(VC_DEPTH);
    end else begin
      for (int k = 0; k < NO; k++) begin
        if (send[k] && !credit_in[k])
          cnt[k] <= cnt[k] - CNT_W'(1);
        else if (credit_in[k] && !send[k] && (cnt[k] != CNT_W'(VC_DEPTH)))
          cnt[k] <= cnt[k] + CNT_W'(1);
      end
    end
  end

  always_comb begin : outputs
    for (int k = 0; k < NO; k++) begin
      credit_ok[k]              = (cnt[k] != '0);
      cnt_flat[k*CNT_W +: CNT_W] = cnt[k];
    end
  end

endmodule : duato_credit_mgr
