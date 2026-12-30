// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

module ita_input_sampler_props import ita_package::*; (
  input logic clk_i, rst_ni, valid_i, ready_i, input inp_t inp_i, inp_o, input bias_t inp_bias_i, inp_bias_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_reset: assert property (@(posedge clk_i) disable iff (0)
      !rst_ni |-> inp_o == '0 && inp_bias_o == '0);
  a_sample_inp:  assert property (valid_i && ready_i |=> inp_o == $past(inp_i));
  a_sample_bias: assert property (valid_i && ready_i |=> inp_bias_o == $past(inp_bias_i));
  a_hold_inp:    assert property (!(valid_i && ready_i) |=> $stable(inp_o));
  a_hold_bias:   assert property (!(valid_i && ready_i) |=> $stable(inp_bias_o));
endmodule

`ifndef PARAMS_ita_input_sampler
  `define PARAMS_ita_input_sampler
`endif
bind ita_input_sampler ita_input_sampler_props #(`PARAMS_ita_input_sampler) props (.*);
