// =============================================================================
// duato_vc_fifo.sv  -  Block B2: one virtual-channel FIFO (4 flits deep)
// -----------------------------------------------------------------------------
// One instance per (input port, VC): 5 x 4 = 20 instances in the router.
//
// Behaviour (LLD Figure 1 / Section 6.7):
//   * wr_en writes wr_data at wr_ptr, then advances wr_ptr.
//   * rd_en removes the head flit, then advances rd_ptr.
//   * rd_data always shows the head flit (first-word fall-through), so the
//     route-computation stage can look at it without an extra clock.
//   * cnt counts stored flits (0..VC_DEPTH).
//   * Storage array is written WITHOUT reset so it synthesises as memory.
//     Only pointers and count are reset.
//
// Flow control: the upstream credit counter (B9) guarantees that a write never
// arrives when the FIFO is full. Writes to a full FIFO are therefore ignored
// here; the Stage 2 assertions check that this never happens.
// =============================================================================
module duato_vc_fifo
  import duato_pkg::*;
#(
  parameter int DEPTH = VC_DEPTH,
  parameter int WIDTH = FLIT_WIDTH
) (
  input  logic              clk,
  input  logic              rst_n,

  input  logic              wr_en,
  input  logic [WIDTH-1:0]  wr_data,

  input  logic              rd_en,
  output logic [WIDTH-1:0]  rd_data,   // head flit (valid when !empty)

  output logic              empty,
  output logic              full,
  output logic [CNT_W-1:0]  cnt        // number of stored flits
);

  localparam int PTR_BITS = $clog2(DEPTH);

  // Width check: the flit type must match the configured FLIT_WIDTH.
  if ($bits(flit_t) != FLIT_WIDTH) begin : g_width_check
    $error("duato_pkg: flit_t is %0d bits but FLIT_WIDTH is %0d", $bits(flit_t), FLIT_WIDTH);
  end

  logic [WIDTH-1:0]    mem [DEPTH];    // no reset: synthesises as memory
  logic [PTR_BITS-1:0] wr_ptr;
  logic [PTR_BITS-1:0] rd_ptr;
  logic [CNT_W-1:0]    count;

  // Effective operations this cycle (write to a full FIFO and read from an
  // empty FIFO are ignored).
  logic do_wr, do_rd;
  assign do_wr = wr_en && (count != CNT_W'(DEPTH));
  assign do_rd = rd_en && (count != '0);

  assign rd_data = mem[rd_ptr];
  assign empty   = (count == '0);
  assign full    = (count == CNT_W'(DEPTH));
  assign cnt     = count;

  // Storage: written on the clock edge, no reset.
  always_ff @(posedge clk) begin
    if (do_wr) mem[wr_ptr] <= wr_data;
  end

  // Pointers and count: reset.
  always_ff @(posedge clk) begin
    if (!rst_n) begin
      wr_ptr <= '0;
      rd_ptr <= '0;
      count  <= '0;
    end else begin
      if (do_wr) wr_ptr <= wr_ptr + PTR_BITS'(1);   // wraps at DEPTH (power of 2)
      if (do_rd) rd_ptr <= rd_ptr + PTR_BITS'(1);
      case ({do_wr, do_rd})
        2'b10:   count <= count + CNT_W'(1);
        2'b01:   count <= count - CNT_W'(1);
        default: count <= count;            // both or neither: unchanged
      endcase
    end
  end

endmodule : duato_vc_fifo
