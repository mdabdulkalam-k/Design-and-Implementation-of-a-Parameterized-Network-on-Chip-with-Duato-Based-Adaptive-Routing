// =============================================================================
// duato_route_compute.sv  -  Block B3: route computation
// -----------------------------------------------------------------------------
// Given a head flit's destination and this router's own coordinates, produce:
//   route_xy    : the XY (dimension-order) output port  -> escape path, VC0
//   route_adapt : one bit per port, set for every MINIMAL output port
//                 (a port that reduces the X or Y distance to the destination)
//
// Port encoding: N=0, E=1, S=2, W=3, Local=4.
// Y grows northward: dest_y > MY_Y means North (same as the senior Track B).
// A destination equal to this router gives route_xy = Local and route_adapt =
// {Local}.
//
// ASSUMPTION: destinations are inside the mesh. Out-of-mesh destinations are
// not checked here (Stage 2 assertion item).
// =============================================================================
module duato_route_compute
  import duato_pkg::*;
#(
  parameter int MY_X = 0,
  parameter int MY_Y = 0
) (
  input  logic [X_WIDTH-1:0]    dest_x,
  input  logic [Y_WIDTH-1:0]    dest_y,
  output logic [PORT_ID_W-1:0]  route_xy,
  output logic [NUM_PORTS-1:0]  route_adapt
);

  int dx;
  int dy;

  always_comb begin : route
    dx = int'(dest_x) - MY_X;
    dy = int'(dest_y) - MY_Y;

    // Minimal adaptive set: every direction that reduces a distance.
    route_adapt = '0;
    if (dx > 0) route_adapt[PORT_E] = 1'b1;
    if (dx < 0) route_adapt[PORT_W] = 1'b1;
    if (dy > 0) route_adapt[PORT_N] = 1'b1;
    if (dy < 0) route_adapt[PORT_S] = 1'b1;
    if (dx == 0 && dy == 0) route_adapt[PORT_L] = 1'b1;

    // XY: resolve X first, then Y, then eject.
    if      (dx > 0) route_xy = PORT_E;
    else if (dx < 0) route_xy = PORT_W;
    else if (dy > 0) route_xy = PORT_N;
    else if (dy < 0) route_xy = PORT_S;
    else             route_xy = PORT_L;
  end

endmodule : duato_route_compute
