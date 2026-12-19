// =============================================================================
// duato_router_top.sv  -  Block B11: one 5-port Duato VC router
// -----------------------------------------------------------------------------
// Wires blocks B2 to B10 together for one router at mesh position (MY_X, MY_Y).
//
// Per input VC k = port*NUM_VCS + vc:
//   duato_vc_fifo (B2) -> duato_vc_lane (B3 inside, B4) -> VC allocator (B5)
//                                                       -> switch allocator (B6)
// Per crossbar output p:
//   switch allocator -> crossbar (B7) -> output stage (B8) -> link
// Credits:
//   output stage send -> credit manager (B9) -> credit_ok / cnt to lanes and B5
//   downstream credit_in -> credit manager
//   FIFO pop (switch grant) -> credit return (B10) -> upstream credit_out
//
// Data path per cycle:
//   head flit at FIFO output -> route in lane -> VC alloc (once per packet)
//   -> switch alloc (per flit) -> crossbar -> output register -> link
// =============================================================================
module duato_router_top
  import duato_pkg::*;
#(
  parameter int MY_X = 0,
  parameter int MY_Y = 0
) (
  input  logic                            clk,
  input  logic                            rst_n,

  // incoming links, one slice per input port
  input  logic [NUM_PORTS*FLIT_WIDTH-1:0] in_flit,
  input  logic [NUM_PORTS-1:0]            in_valid,
  input  logic [NUM_PORTS*VC_ID_W-1:0]    in_vc,
  output logic [NUM_PORTS*NUM_VCS-1:0]    in_credit_out,

  // outgoing links, one slice per output port
  output logic [NUM_PORTS*FLIT_WIDTH-1:0] out_flit,
  output logic [NUM_PORTS-1:0]            out_valid,
  output logic [NUM_PORTS*VC_ID_W-1:0]    out_vc,
  input  logic [NUM_PORTS*NUM_VCS-1:0]    out_credit_in
);

  localparam int NI = NUM_PORTS*NUM_VCS;

  // ------------------------------------------------ per input VC (wires)
  wire [FLIT_WIDTH-1:0]    fifo_rd   [NI];
  wire                     fifo_empty[NI];
  wire                     va_req_a  [NI];
  wire [PORT_ID_W-1:0]     lane_rxy  [NI];
  wire [NUM_PORTS-1:0]     lane_radpt[NI];
  wire                     sa_req_a  [NI];
  wire [PORT_ID_W-1:0]     lane_oport[NI];
  wire [VC_ID_W-1:0]       lane_ovc  [NI];

  // ------------------------------------------------ flattened control
  logic [NI-1:0]                  req_flat;
  logic [NI*PORT_ID_W-1:0]        req_xy_flat;
  logic [NI*NUM_PORTS-1:0]        req_adapt_flat;
  logic [NI-1:0]                  va_grant_flat;
  logic [NI*PORT_ID_W-1:0]        va_port_flat;
  logic [NI*VC_ID_W-1:0]          va_vc_flat;
  logic [NI-1:0]                  sa_req_flat;
  logic [NI*PORT_ID_W-1:0]        sa_port_flat;
  logic [NI-1:0]                  sa_grant;
  logic [NUM_PORTS*VC_ID_W-1:0]   sa_in_vc;
  logic [NUM_PORTS*PORT_ID_W-1:0] sa_out_sel;
  logic [NUM_PORTS-1:0]           sa_out_valid;

  logic [NUM_PORTS*FLIT_WIDTH-1:0] hol_flit;
  logic [NUM_PORTS*FLIT_WIDTH-1:0] xbar_flit;
  logic [NUM_PORTS-1:0]            xbar_valid;
  logic [NUM_PORTS*VC_ID_W-1:0]    xbar_vc;

  logic [NI-1:0]                   send;
  logic [NI-1:0]                   rel;
  logic [NI-1:0]                   credit_ok;
  logic [NI*CNT_W-1:0]             cnt_flat;

  // ------------------------------------------------ input VCs: FIFO + lane
  for (genvar gp = 0; gp < NUM_PORTS; gp++) begin : g_in
    for (genvar gv = 0; gv < NUM_VCS; gv++) begin : g_vc
      localparam int K = gp*NUM_VCS + gv;

      duato_vc_fifo u_fifo (
        .clk     (clk),
        .rst_n   (rst_n),
        .wr_en   (in_valid[gp] && (int'(in_vc[gp*VC_ID_W +: VC_ID_W]) == gv)),
        .wr_data (in_flit[gp*FLIT_WIDTH +: FLIT_WIDTH]),
        .rd_en   (sa_grant[K]),
        .rd_data (fifo_rd[K]),
        .empty   (fifo_empty[K]),
        .full    (),
        .cnt     ()
      );

      duato_vc_lane #(.MY_X(MY_X), .MY_Y(MY_Y)) u_lane (
        .clk            (clk),
        .rst_n          (rst_n),
        .fifo_empty     (fifo_empty[K]),
        .fifo_head      (flit_t'(fifo_rd[K])),
        .va_req         (va_req_a[K]),
        .va_route_xy    (lane_rxy[K]),
        .va_route_adapt (lane_radpt[K]),
        .va_grant       (va_grant_flat[K]),
        .va_port        (va_port_flat[K*PORT_ID_W +: PORT_ID_W]),
        .va_vc          (va_vc_flat[K*VC_ID_W +: VC_ID_W]),
        .sa_req         (sa_req_a[K]),
        .out_port       (lane_oport[K]),
        .out_vc         (lane_ovc[K]),
        .sa_grant       (sa_grant[K]),
        .credit_ok_all  (credit_ok),
        .state          ()
      );
    end
  end

  // ------------------------------------------------ pack lane outputs
  always_comb begin : pack_lanes
    for (int k = 0; k < NI; k++) begin
      req_flat[k]                             = va_req_a[k];
      req_xy_flat[k*PORT_ID_W +: PORT_ID_W]   = lane_rxy[k];
      req_adapt_flat[k*NUM_PORTS +: NUM_PORTS]= lane_radpt[k];
      sa_req_flat[k]                          = sa_req_a[k];
      sa_port_flat[k*PORT_ID_W +: PORT_ID_W]  = lane_oport[k];
    end
  end

  // ------------------------------------------------ B5: VC allocator
  duato_vc_alloc u_va (
    .clk        (clk),
    .rst_n      (rst_n),
    .req        (req_flat),
    .req_xy     (req_xy_flat),
    .req_adapt  (req_adapt_flat),
    .rel        (rel),
    .cnt_flat   (cnt_flat),
    .grant      (va_grant_flat),
    .grant_port (va_port_flat),
    .grant_vc   (va_vc_flat)
  );

  // ------------------------------------------------ B6: switch allocator
  duato_sw_alloc u_sa (
    .clk        (clk),
    .rst_n      (rst_n),
    .sa_req     (sa_req_flat),
    .sa_port    (sa_port_flat),
    .sa_grant   (sa_grant),
    .in_sel_vc  (sa_in_vc),
    .out_valid  (sa_out_valid),
    .out_sel_in (sa_out_sel)
  );

  // ------------------------------------------------ head flit of each input port
  always_comb begin : hol_mux
    int v;
    for (int i = 0; i < NUM_PORTS; i++) begin
      v = int'(sa_in_vc[i*VC_ID_W +: VC_ID_W]);
      hol_flit[i*FLIT_WIDTH +: FLIT_WIDTH] = fifo_rd[i*NUM_VCS + v];
    end
  end

  // ------------------------------------------------ B7: crossbar
  duato_crossbar u_xbar (
    .in_flit (hol_flit),
    .sel_in  (sa_out_sel),
    .valid   (sa_out_valid),
    .out_flit(xbar_flit)
  );

  assign xbar_valid = sa_out_valid;

  // downstream VC of each crossbar output = output VC of the winning input VC
  always_comb begin : xbar_vc_mux
    int s;
    int v;
    for (int p = 0; p < NUM_PORTS; p++) begin
      s = int'(sa_out_sel[p*PORT_ID_W +: PORT_ID_W]);
      v = int'(sa_in_vc[s*VC_ID_W +: VC_ID_W]);
      xbar_vc[p*VC_ID_W +: VC_ID_W] = lane_ovc[s*NUM_VCS + v];
    end
  end

  // ------------------------------------------------ B8: output stage
  duato_output_stage u_out (
    .clk        (clk),
    .rst_n      (rst_n),
    .xbar_flit  (xbar_flit),
    .xbar_valid (xbar_valid),
    .xbar_vc    (xbar_vc),
    .link_flit  (out_flit),
    .link_valid (out_valid),
    .link_vc    (out_vc),
    .send       (send),
    .rel        (rel)
  );

  // ------------------------------------------------ B9: credit manager
  duato_credit_mgr u_cm (
    .clk      (clk),
    .rst_n    (rst_n),
    .send     (send),
    .credit_in(out_credit_in),
    .cnt_flat (cnt_flat),
    .credit_ok(credit_ok)
  );

  // ------------------------------------------------ B10: credit return upstream
  duato_credit_return u_cr (
    .clk        (clk),
    .rst_n      (rst_n),
    .popped     (sa_grant),
    .credit_out (in_credit_out)
  );

endmodule : duato_router_top
