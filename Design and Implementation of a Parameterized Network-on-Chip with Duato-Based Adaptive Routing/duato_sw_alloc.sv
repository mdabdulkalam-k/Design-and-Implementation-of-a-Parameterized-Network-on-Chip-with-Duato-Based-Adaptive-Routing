// =============================================================================
// duato_sw_alloc.sv  -  Block B6: separable switch allocator
// -----------------------------------------------------------------------------
// Two stages, as in LLD Figure 1:
//
//   Stage 1 (per input port, 4:1 round-robin): one input VC per port may
//     cross the switch in a cycle, since a port has a single path into the
//     crossbar. The winner's output port is taken from its latched route.
//
//   Stage 2 (per output port, 5:1 round-robin): among the input ports whose
//     stage-1 winner wants this output, pick one.
//
// An input port wins at most one output (its stage-1 winner has one port), and
// an output serves at most one input, so the crossbar sees a valid matching.
// The pointer of an input arbiter advances only when its winner is granted;
// the pointer of an output arbiter advances on every grant it makes.
// =============================================================================
module duato_sw_alloc
  import duato_pkg::*;
(
  input  logic                                    clk,
  input  logic                                    rst_n,

  input  logic [NUM_PORTS*NUM_VCS-1:0]            sa_req,    // input VC wants to cross
  input  logic [NUM_PORTS*NUM_VCS*PORT_ID_W-1:0]  sa_port,   // its output port

  output logic [NUM_PORTS*NUM_VCS-1:0]            sa_grant,  // input VC wins the switch
  output logic [NUM_PORTS*VC_ID_W-1:0]            in_sel_vc, // stage-1 winner VC per input port
  output logic [NUM_PORTS-1:0]                    out_valid, // crossbar output in use
  output logic [NUM_PORTS*PORT_ID_W-1:0]          out_sel_in // input port feeding each output
);

  logic [NUM_PORTS-1:0] in_any;
  logic [NUM_PORTS-1:0] in_gnt;
  logic [VC_ID_W-1:0]   s1_idx [NUM_PORTS];
  logic [PORT_ID_W-1:0] w_port [NUM_PORTS];
  logic [NUM_PORTS-1:0] o_req  [NUM_PORTS];
  logic [NUM_PORTS-1:0] g2     [NUM_PORTS];
  logic [PORT_ID_W-1:0] s2_idx [NUM_PORTS];
  logic [NUM_PORTS-1:0] s2_any;

  // ---- stage 1: one VC per input port
  for (genvar i = 0; i < NUM_PORTS; i++) begin : g_s1
    logic [NUM_VCS-1:0] g1;
    duato_rr_arb #(.N(NUM_VCS)) u_arb (
      .clk   (clk),
      .rst_n (rst_n),
      .req   (sa_req[i*NUM_VCS +: NUM_VCS]),
      .update(in_gnt[i]),
      .grant (g1),
      .idx   (s1_idx[i]),
      .any   (in_any[i])
    );
  end

  // winner's requested output port
  always_comb begin : winner_port
    for (int i = 0; i < NUM_PORTS; i++) begin
      w_port[i] = sa_port[(i*NUM_VCS + int'(s1_idx[i]))*PORT_ID_W +: PORT_ID_W];
    end
  end

  // stage-2 request matrix: o_req[p][i] = input i's winner wants output p
  always_comb begin : s2_requests
    for (int p = 0; p < NUM_PORTS; p++) begin
      for (int i = 0; i < NUM_PORTS; i++) begin
        o_req[p][i] = in_any[i] && (int'(w_port[i]) == p);
      end
    end
  end

  // ---- stage 2: one input port per output
  for (genvar p = 0; p < NUM_PORTS; p++) begin : g_s2
    duato_rr_arb #(.N(NUM_PORTS)) u_arb (
      .clk   (clk),
      .rst_n (rst_n),
      .req   (o_req[p]),
      .update(1'b1),
      .grant (g2[p]),
      .idx   (s2_idx[p]),
      .any   (s2_any[p])
    );
  end

  // ---- combine the two stages
  always_comb begin : grants
    for (int i = 0; i < NUM_PORTS; i++) begin
      in_gnt[i] = 1'b0;
      for (int p = 0; p < NUM_PORTS; p++) begin
        if (g2[p][i]) in_gnt[i] = 1'b1;
      end
      in_sel_vc[i*VC_ID_W +: VC_ID_W] = s1_idx[i];
      for (int v = 0; v < NUM_VCS; v++) begin
        sa_grant[i*NUM_VCS + v] = in_gnt[i] && (int'(s1_idx[i]) == v);
      end
    end
    for (int p = 0; p < NUM_PORTS; p++) begin
      out_valid[p]                          = s2_any[p];
      out_sel_in[p*PORT_ID_W +: PORT_ID_W]  = s2_idx[p];
    end
  end

endmodule : duato_sw_alloc
