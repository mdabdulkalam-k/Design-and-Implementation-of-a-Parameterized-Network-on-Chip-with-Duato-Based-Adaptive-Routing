// =============================================================================
// duato_credit_return.sv  -  Block B10: upstream credit return
// -----------------------------------------------------------------------------
// When a flit leaves an input VC FIFO (it won the switch), one slot is free
// again, so a credit must go back to the upstream router on that same VC.
// The pulse is registered: it leaves one cycle after the pop.
// =============================================================================
module duato_credit_return
  import duato_pkg::*;
(
  input  logic                             clk,
  input  logic                             rst_n,
  input  logic [NUM_PORTS*NUM_VCS-1:0]     popped,      // flit left input VC k
  output logic [NUM_PORTS*NUM_VCS-1:0]     credit_out   // registered pulse upstream
);

  always_ff @(posedge clk) begin
    if (!rst_n) credit_out <= '0;
    else        credit_out <= popped;
  end

endmodule : duato_credit_return
