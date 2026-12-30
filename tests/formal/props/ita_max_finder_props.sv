// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

module ita_max_finder_props import ita_package::*; (
  input logic clk_i, input requant_oup_t x_i, input requant_t prev_max_i, max_o, max_diff_o
);
  default clocking @(posedge clk_i); endclocking

  logic [N-1:0] is_max;
  for (genvar i = 0; i < N; i++) begin : lane
    assign is_max[i] = max_o == x_i[i];
    a_upper_bound: assert property (max_o >= x_i[i]);
  end
  a_not_below_prev: assert property (max_o >= prev_max_i);
  a_is_an_input:    assert property (max_o == prev_max_i || |is_max);
  // The difference needs 8 bits without a sign.
  a_diff: assert property (int'(unsigned'(max_diff_o)) == int'(max_o) - int'(prev_max_i));
  c_new_max:  cover property (max_o != prev_max_i);
  c_keep_max: cover property (max_o == prev_max_i && !(|is_max));
endmodule

`ifndef PARAMS_ita_max_finder
  `define PARAMS_ita_max_finder
`endif
bind ita_max_finder ita_max_finder_props #(`PARAMS_ita_max_finder) props (.*);
