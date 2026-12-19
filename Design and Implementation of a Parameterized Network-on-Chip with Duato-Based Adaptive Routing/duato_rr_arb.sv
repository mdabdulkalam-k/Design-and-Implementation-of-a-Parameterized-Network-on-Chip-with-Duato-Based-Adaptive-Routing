// =============================================================================
// duato_rr_arb.sv  -  Round-robin arbiter helper (used by switch allocator)
// -----------------------------------------------------------------------------
// Grants one of N requests. The search starts just after the last winner, so
// every requester gets its turn (no starvation).
//   req    : request bits
//   update : advance the pointer past the winner (only if a grant is made)
//   grant  : one-hot winner
//   idx    : index of the winner
//   any    : at least one request was granted
// =============================================================================
module duato_rr_arb #(
  parameter int N = 4
) (
  input  logic                    clk,
  input  logic                    rst_n,
  input  logic [N-1:0]            req,
  input  logic                    update,
  output logic [N-1:0]            grant,
  output logic [$clog2(N)-1:0]    idx,
  output logic                    any
);

  logic [$clog2(N)-1:0] ptr;

  always_comb begin : pick
    int j;
    grant = '0;
    idx   = '0;
    any   = 1'b0;
    for (int k = 0; k < N; k++) begin
      j = (int'(ptr) + k) % N;
      if (!any && req[j]) begin
        grant[j] = 1'b1;
        idx      = $clog2(N)'(j);
        any      = 1'b1;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n)
      ptr <= '0;
    else if (update && any)
      ptr <= $clog2(N)'((int'(idx) + 1) % N);
  end

endmodule : duato_rr_arb
