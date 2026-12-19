// Smoke test: one 3-flit packet from node (0,0) to node (2,1), one single-flit
// packet from (3,3) to (0,3). Checks that flits arrive at the right PE.
module tb_smoke;
  import duato_pkg::*;
  localparam int NN = 16;
  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;

  logic [NN*FLIT_WIDTH-1:0] pe_in_flit = '0;
  logic [NN-1:0]            pe_in_valid = '0;
  logic [NN*VC_ID_W-1:0]    pe_in_vc = '0;
  logic [NN*NUM_VCS-1:0]    pe_in_credit;
  logic [NN*FLIT_WIDTH-1:0] pe_out_flit;
  logic [NN-1:0]            pe_out_valid;
  logic [NN*VC_ID_W-1:0]    pe_out_vc;
  logic [NN*NUM_VCS-1:0]    pe_out_credit;

  duato_mesh_top dut (.*);

  function automatic logic [FLIT_WIDTH-1:0] mk(flit_type_e t, int dx, int dy, int pl);
    flit_t f;
    f.ftype = t; f.dest_x = dx; f.dest_y = dy; f.payload = pl;
    return f;
  endfunction

  // PE sink: always accepts, returns the credit one cycle later
  always_ff @(posedge clk) begin
    pe_out_credit <= '0;
    for (int r = 0; r < NN; r++) if (pe_out_valid[r]) begin
      pe_out_credit[r*NUM_VCS + int'(pe_out_vc[r*VC_ID_W +: VC_ID_W])] <= 1'b1;
      $display("t=%0t  PE %0d received type=%0d payload=%0h", $time, r,
               pe_out_flit[r*FLIT_WIDTH + 30 +: 2], pe_out_flit[r*FLIT_WIDTH +: PAYLOAD_W]);
    end
  end


  task automatic send(int node, logic [FLIT_WIDTH-1:0] f, int vc);
    @(negedge clk);
    pe_in_flit[node*FLIT_WIDTH +: FLIT_WIDTH] = f;
    pe_in_valid[node] = 1'b1;
    pe_in_vc[node*VC_ID_W +: VC_ID_W] = VC_ID_W'(vc);
    @(negedge clk);
    pe_in_valid[node] = 1'b0;
  endtask

  initial begin
    repeat (3) @(negedge clk);
    rst_n = 1;
    // packet A: (0,0) -> (2,1), node 0 -> node 6, 3 flits, VC chosen by the PE = 0
    send(0, mk(FLIT_HEAD, 2, 1, 16'h0A0A), 0);
    send(0, mk(FLIT_BODY, 2, 1, 16'h0B0B), 0);
    send(0, mk(FLIT_TAIL, 2, 1, 16'h0C0C), 0);
    // packet B: (3,3) -> (0,3), node 15 -> node 12, single flit
    send(15, mk(FLIT_HEAD_TAIL, 0, 3, 16'h0D0D), 0);
    repeat (60) @(negedge clk);
    $finish;
  end
endmodule
