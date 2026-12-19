// =============================================================================
// duato_crossbar.sv  -  Block B7: 5 x 5 crossbar
// -----------------------------------------------------------------------------
// in_flit[i] is the head flit of input port i's winning VC (chosen by stage 1
// of the switch allocator, in the top level). Each output p copies the input
// named by sel_in[p] when valid[p] is set. Each input drives at most one
// output and each output takes at most one input per cycle.
// =============================================================================
module duato_crossbar
  import duato_pkg::*;
(
  input  logic [NUM_PORTS*FLIT_WIDTH-1:0] in_flit,
  input  logic [NUM_PORTS*PORT_ID_W-1:0]  sel_in,
  input  logic [NUM_PORTS-1:0]            valid,
  output logic [NUM_PORTS*FLIT_WIDTH-1:0] out_flit
);

  always_comb begin : xbar
    int s;
    s = 0;
    out_flit = '0;
    for (int p = 0; p < NUM_PORTS; p++) begin
      if (valid[p]) begin
        s = int'(sel_in[p*PORT_ID_W +: PORT_ID_W]);
        out_flit[p*FLIT_WIDTH +: FLIT_WIDTH] = in_flit[s*FLIT_WIDTH +: FLIT_WIDTH];
      end
    end
  end

endmodule : duato_crossbar
