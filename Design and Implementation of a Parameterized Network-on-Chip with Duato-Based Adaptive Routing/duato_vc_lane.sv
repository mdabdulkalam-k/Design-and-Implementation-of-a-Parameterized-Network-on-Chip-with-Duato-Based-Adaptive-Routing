// =============================================================================
// duato_vc_lane.sv  -  Block B4: per-input-VC control state machine
// -----------------------------------------------------------------------------
// One instance per input (port, VC): 20 instances. It owns the packet currently
// at the head of its FIFO and walks the lane states of LLD Section 6.3:
//
//   VC_IDLE    : FIFO empty -> wait. FIFO non-empty -> VC_ROUTING.
//   VC_ROUTING : route computed from the head flit; latched. -> VC_VA
//   VC_VA      : request a downstream VC from the VC allocator (B5).
//                VC granted -> VC_ACTIVE, out_port/out_vc latched.
//   VC_ACTIVE  : request the switch each cycle while a flit is waiting and the
//                downstream credit is non-zero. A flit leaves on sa_grant.
//                Leaving a TAIL or HEAD_TAIL flit -> VC_IDLE.
//
// Wormhole: only the head flit is routed. Body and tail flits reuse the
// latched output port and output VC.
// =============================================================================
module duato_vc_lane
  import duato_pkg::*;
#(
  parameter int MY_X = 0,
  parameter int MY_Y = 0
) (
  input  logic                          clk,
  input  logic                          rst_n,

  // head-of-line flit of this VC's FIFO
  input  logic                          fifo_empty,
  input  flit_t                         fifo_head,

  // VC allocation handshake (B5)
  output logic                          va_req,
  output logic [PORT_ID_W-1:0]          va_route_xy,
  output logic [NUM_PORTS-1:0]          va_route_adapt,
  input  logic                          va_grant,
  input  logic [PORT_ID_W-1:0]          va_port,
  input  logic [VC_ID_W-1:0]            va_vc,

  // switch allocation handshake (B6)
  output logic                          sa_req,
  output logic [PORT_ID_W-1:0]          out_port,
  output logic [VC_ID_W-1:0]            out_vc,
  input  logic                          sa_grant,
  input  logic [NUM_PORTS*NUM_VCS-1:0]  credit_ok_all,

  output vc_state_e                     state
);

  logic [PORT_ID_W-1:0] rt_xy;
  logic [NUM_PORTS-1:0] rt_adapt;
  logic [PORT_ID_W-1:0] r_xy;
  logic [NUM_PORTS-1:0] r_adapt;
  logic [PORT_ID_W-1:0] r_port;
  logic [VC_ID_W-1:0]   r_vc;
  logic                 head_is_tail;

  // Route computation on the head flit (combinational; latched in ROUTING).
  duato_route_compute #(.MY_X(MY_X), .MY_Y(MY_Y)) u_rc (
    .dest_x      (fifo_head.dest_x),
    .dest_y      (fifo_head.dest_y),
    .route_xy    (rt_xy),
    .route_adapt (rt_adapt)
  );

  assign head_is_tail = (fifo_head.ftype == FLIT_TAIL) ||
                        (fifo_head.ftype == FLIT_HEAD_TAIL);

  // ---- state register and latches
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state  <= VC_IDLE;
      r_xy   <= '0;
      r_adapt <= '0;
      r_port <= '0;
      r_vc   <= '0;
    end else begin
      case (state)
        VC_IDLE: begin
          if (!fifo_empty) state <= VC_ROUTING;
        end
        VC_ROUTING: begin
          r_xy    <= rt_xy;
          r_adapt <= rt_adapt;
          state   <= VC_VA;
        end
        VC_VA: begin
          if (va_grant) begin
            r_port <= va_port;
            r_vc   <= va_vc;
            state  <= VC_ACTIVE;
          end
        end
        VC_ACTIVE: begin
          if (sa_grant && head_is_tail) state <= VC_IDLE;
        end
        default: state <= VC_IDLE;
      endcase
    end
  end

  // ---- outputs
  assign va_req         = (state == VC_VA);
  assign va_route_xy    = r_xy;
  assign va_route_adapt = r_adapt;

  assign out_port = r_port;
  assign out_vc   = r_vc;
  assign sa_req   = (state == VC_ACTIVE) && !fifo_empty &&
                    credit_ok_all[int'(r_port)*NUM_VCS + int'(r_vc)];

endmodule : duato_vc_lane
