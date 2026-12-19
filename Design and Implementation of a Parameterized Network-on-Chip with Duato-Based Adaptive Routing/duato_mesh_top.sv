// =============================================================================
// duato_mesh_top.sv  -  Block B12: NX x NY mesh of Duato routers (default 4x4)
// -----------------------------------------------------------------------------
// Node index r = x + y*NX. Each router has four neighbour ports and a Local
// port to its processing element (PE).
//
// Direction index (port encoding of duato_pkg): N=0, E=1, S=2, W=3, Local=4.
//   N: (x, y+1)   E: (x+1, y)   S: (x, y-1)   W: (x-1, y)
// A link pairs an output on one side with an input on the other side:
//   router r output q  ->  neighbour input OPP[q]   (OPP = {2,3,0,1})
// Credits flow the opposite way on the same link.
//
// Edge routers: the neighbour ports that would lie outside the mesh are tied
// off (no flit, no credit). The routing function never selects them, because
// destinations are inside the mesh.
//
// PE interface (per node, Local port). Flit and credit handshakes are the
// credit-based scheme of the HLD:
//   pe_in_*    : PE sends a flit into the router only when it holds a credit
//                (pe_in_credit returns the router's credits to the PE)
//   pe_out_*   : router delivers flits to the PE
//   pe_out_credit: PE returns a credit each time it consumes a delivered flit
// =============================================================================
module duato_mesh_top
  import duato_pkg::*;
#(
  parameter int NX = 4,
  parameter int NY = 4
) (
  input  logic                              clk,
  input  logic                              rst_n,

  input  logic [NX*NY*FLIT_WIDTH-1:0]       pe_in_flit,
  input  logic [NX*NY-1:0]                  pe_in_valid,
  input  logic [NX*NY*VC_ID_W-1:0]          pe_in_vc,
  output logic [NX*NY*NUM_VCS-1:0]          pe_in_credit,

  output logic [NX*NY*FLIT_WIDTH-1:0]       pe_out_flit,
  output logic [NX*NY-1:0]                  pe_out_valid,
  output logic [NX*NY*VC_ID_W-1:0]          pe_out_vc,
  input  logic [NX*NY*NUM_VCS-1:0]          pe_out_credit
);

  localparam int NN = NX*NY;

  // direction offsets, indexed by port encoding N, E, S, W
  localparam int DX  [4] = '{0, 1, 0, -1};
  localparam int DY  [4] = '{1, 0, -1, 0};
  localparam int OPP [4] = '{2, 3, 0, 1};

  // Router link signals. Router outputs come from the router instances below.
  // Router inputs and the PE-facing ports are built in ONE always_comb block so
  // that every element has a single driver (multiple continuous assigns to
  // slices of one unpacked array element are not reliable across tools).
  logic [NUM_PORTS*FLIT_WIDTH-1:0] rf_out   [NN];   // router output flits
  logic [NUM_PORTS-1:0]            rv_out   [NN];   // router output valids
  logic [NUM_PORTS*VC_ID_W-1:0]    rvc_out  [NN];   // router output VC ids
  logic [NUM_PORTS*NUM_VCS-1:0]    rcr_in   [NN];   // router credit pulses upstream

  logic [NUM_PORTS*FLIT_WIDTH-1:0] rin_flit [NN];   // router input flits
  logic [NUM_PORTS-1:0]            rin_valid[NN];
  logic [NUM_PORTS*VC_ID_W-1:0]    rin_vc   [NN];
  logic [NUM_PORTS*NUM_VCS-1:0]    rout_cr  [NN];   // credits arriving at router outputs

  always_comb begin : wire_links
    for (int y = 0; y < NY; y++) begin
      for (int x = 0; x < NX; x++) begin
        int r;
        int nx;
        int ny;
        int nb;
        r = x + y*NX;
        // neighbour directions N, E, S, W
        for (int q = 0; q < 4; q++) begin
          nx = x + DX[q];
          ny = y + DY[q];
          if (nx >= 0 && nx < NX && ny >= 0 && ny < NY) begin
            nb = nx + ny*NX;
            rin_flit [r][q*FLIT_WIDTH +: FLIT_WIDTH] = rf_out [nb][OPP[q]*FLIT_WIDTH +: FLIT_WIDTH];
            rin_valid[r][q]                          = rv_out [nb][OPP[q]];
            rin_vc   [r][q*VC_ID_W +: VC_ID_W]       = rvc_out[nb][OPP[q]*VC_ID_W +: VC_ID_W];
            rout_cr  [r][q*NUM_VCS +: NUM_VCS]       = rcr_in [nb][OPP[q]*NUM_VCS +: NUM_VCS];
          end else begin
            rin_flit [r][q*FLIT_WIDTH +: FLIT_WIDTH] = '0;
            rin_valid[r][q]                          = 1'b0;
            rin_vc   [r][q*VC_ID_W +: VC_ID_W]       = '0;
            rout_cr  [r][q*NUM_VCS +: NUM_VCS]       = '0;
          end
        end
        // Local port <-> processing element
        rin_flit [r][4*FLIT_WIDTH +: FLIT_WIDTH] = pe_in_flit [r*FLIT_WIDTH +: FLIT_WIDTH];
        rin_valid[r][4]                          = pe_in_valid[r];
        rin_vc   [r][4*VC_ID_W +: VC_ID_W]       = pe_in_vc   [r*VC_ID_W +: VC_ID_W];
        rout_cr  [r][4*NUM_VCS +: NUM_VCS]       = pe_out_credit[r*NUM_VCS +: NUM_VCS];

        pe_in_credit[r*NUM_VCS +: NUM_VCS]       = rcr_in[r][4*NUM_VCS +: NUM_VCS];
        pe_out_flit [r*FLIT_WIDTH +: FLIT_WIDTH] = rf_out[r][4*FLIT_WIDTH +: FLIT_WIDTH];
        pe_out_valid[r]                          = rv_out[r][4];
        pe_out_vc   [r*VC_ID_W +: VC_ID_W]       = rvc_out[r][4*VC_ID_W +: VC_ID_W];
      end
    end
  end

  // ---- the routers
  for (genvar gy = 0; gy < NY; gy++) begin : g_row
    for (genvar gx = 0; gx < NX; gx++) begin : g_col
      localparam int R = gx + gy*NX;
      duato_router_top #(.MY_X(gx), .MY_Y(gy)) u_router (
        .clk           (clk),
        .rst_n         (rst_n),
        .in_flit       (rin_flit[R]),
        .in_valid      (rin_valid[R]),
        .in_vc         (rin_vc[R]),
        .in_credit_out (rcr_in[R]),
        .out_flit      (rf_out[R]),
        .out_valid     (rv_out[R]),
        .out_vc        (rvc_out[R]),
        .out_credit_in (rout_cr[R])
      );
    end
  end

endmodule : duato_mesh_top
