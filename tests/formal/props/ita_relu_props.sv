// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

module ita_relu_props import ita_package::*; (input requant_t data_i, input requant_t data_o);
  always_comb begin
    a_positive:       assert (data_i <= 0 || data_o == data_i);
    a_not_positive:   assert (data_i > 0 || data_o == 0);
    a_never_negative: assert (data_o >= 0);
  end
endmodule

`ifndef PARAMS_ita_relu
  `define PARAMS_ita_relu
`endif
bind ita_relu ita_relu_props #(`PARAMS_ita_relu) props (.*);
