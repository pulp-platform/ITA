// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

module ita_output_controller_props (input logic clk_i, fifo_empty_i, pop_from_fifo_o, ready_i, valid_o);
  default clocking @(posedge clk_i); endclocking
  a_valid:       assert property (valid_o == !fifo_empty_i);
  a_pop:         assert property (pop_from_fifo_o == (valid_o && ready_i));
  a_no_underrun: assert property (fifo_empty_i |-> !pop_from_fifo_o);
endmodule

`ifndef PARAMS_ita_output_controller
  `define PARAMS_ita_output_controller
`endif
bind ita_output_controller ita_output_controller_props #(`PARAMS_ita_output_controller) props (.*);
