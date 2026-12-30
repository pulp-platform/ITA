// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The maximum for any N. The tree in ita_max_finder.sv works only for N = 16; for that size,
// fv_max_finder in leaf_checks.sv proves the same function. Proofs about control use small arrays.
module ita_max_finder import ita_package::*; (
  input  logic         clk_i,
  input  logic         rst_ni,
  input  requant_oup_t x_i,
  input  requant_t     prev_max_i,
  output requant_t     max_o,
  output requant_t     max_diff_o
);
  always_comb begin
    max_o = prev_max_i;
    for (int i = 0; i < N; i++) if (signed'(x_i[i]) > max_o) max_o = x_i[i];
    max_diff_o = max_o - prev_max_i;
  end
endmodule
