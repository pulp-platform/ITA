// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

module ita_inp2_mux_props import ita_package::*; (
  input logic clk_i, input logic calc_en_i, input weight_t weight_i, inp2_o
);
  default clocking @(posedge clk_i); endclocking
  a_pass:  assert property (calc_en_i  |-> inp2_o == weight_i);
  a_quiet: assert property (!calc_en_i |-> inp2_o == '0);
endmodule

`ifndef PARAMS_ita_inp2_mux
  `define PARAMS_ita_inp2_mux
`endif
bind ita_inp2_mux ita_inp2_mux_props #(`PARAMS_ita_inp2_mux) props (.*);
