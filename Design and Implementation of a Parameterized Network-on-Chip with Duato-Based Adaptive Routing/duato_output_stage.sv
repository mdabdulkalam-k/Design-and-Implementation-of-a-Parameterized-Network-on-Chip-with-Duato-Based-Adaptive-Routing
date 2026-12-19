// =============================================================================
// duato_output_stage.sv  -  Block B8: registered output stage
// -----------------------------------------------------------------------------
// One register stage per output port. The register holds the flit, its valid
// bit and the downstream VC id, and drives the link.
//
// Two side signals for the rest of the router:
//   send : combinational. Output p is loading a flit on VC w this cycle.
//          The credit manager decrements that counter on this edge.
//   rel  : registered. A TAIL flit was loaded on (p, w) in the previous
//          cycle, so the packet has left the router on that VC. The VC
//          allocator marks the output VC free when rel is high.
// =============================================================================
module duato_output_stage
  import duato_pkg::*;
(
  input  logic                              clk,
  input  logic                              rst_n,

  input  logic [NUM_PORTS*FLIT_WIDTH-1:0]   xbar_flit,
  input  logic [NUM_PORTS-1:0]              xbar_valid,
  input  logic [NUM_PORTS*VC_ID_W-1:0]      xbar_vc,

  output logic [NUM_PORTS*FLIT_WIDTH-1:0]   link_flit,
  output logic [NUM_PORTS-1:0]              link_valid,
  output logic [NUM_PORTS*VC_ID_W-1:0]      link_vc,

  output logic [NUM_PORTS*NUM_VCS-1:0]      send,
  output logic [NUM_PORTS*NUM_VCS-1:0]      rel
);

  function automatic logic flit_is_tail(input logic [FLIT_WIDTH-1:0] raw);
    flit_t f;
    f = flit_t'(raw);
    return (f.ftype == FLIT_TAIL) || (f.ftype == FLIT_HEAD_TAIL);
  endfunction

  always_comb begin : send_calc
    for (int p = 0; p < NUM_PORTS; p++) begin
      for (int w = 0; w < NUM_VCS; w++) begin
        send[p*NUM_VCS + w] = xbar_valid[p] &&
                              (int'(xbar_vc[p*VC_ID_W +: VC_ID_W]) == w);
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      link_flit  <= '0;
      link_valid <= '0;
      link_vc    <= '0;
      rel        <= '0;
    end else begin
      for (int p = 0; p < NUM_PORTS; p++) begin
        link_flit[p*FLIT_WIDTH +: FLIT_WIDTH] <= xbar_flit[p*FLIT_WIDTH +: FLIT_WIDTH];
        link_valid[p]                         <= xbar_valid[p];
        link_vc[p*VC_ID_W +: VC_ID_W]         <= xbar_vc[p*VC_ID_W +: VC_ID_W];
        for (int w = 0; w < NUM_VCS; w++) begin
          rel[p*NUM_VCS + w] <= xbar_valid[p] &&
                                (int'(xbar_vc[p*VC_ID_W +: VC_ID_W]) == w) &&
                                flit_is_tail(xbar_flit[p*FLIT_WIDTH +: FLIT_WIDTH]);
        end
      end
    end
  end

endmodule : duato_output_stage
