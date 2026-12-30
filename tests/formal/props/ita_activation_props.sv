// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Activation unit: the way of the values. The arithmetic is proven in the properties of ita_gelu and
// ita_requantizer.
module ita_activation_props import ita_package::*; import fv_gelu_pkg::*; (
  input logic clk_i, rst_ni, input gelu_const_t b_i, c_i, input requant_mode_e requant_mode_i,
  input requant_const_t requant_mult_i, requant_shift_i, input requant_t requant_add_i,
  input activation_e activation_i, activation_q2_i, input logic calc_en_i, calc_en_q_i,
  input requant_oup_t data_i, data_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  // The unit has a synchronous reset.
  logic first = 1;
  always_ff @(posedge clk_i) first <= 0;
  `EXPECT(e_reset, @(posedge clk_i) disable iff (0) first |-> !rst_ni)
  // Some inputs belong to later stages and have to follow the first one.
  activation_e act, act_q, act_q2;
  logic valid, valid_q, valid_q2;
  assign act   = activation_i;
  assign valid = calc_en_i;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin act_q <= Identity; act_q2 <= Identity; valid_q <= 0; valid_q2 <= 0; end
    else begin act_q <= act; act_q2 <= act_q; valid_q <= valid; valid_q2 <= valid_q; end
  // Without a value, the kind of activation is of no interest. ita.sv does not reset its last two copies.
  `EXPECT(e_stages, calc_en_q_i == valid_q && (valid_q2 -> activation_q2_i == act_q2))
  `EXPECT(e_legal, act inside {Identity, Gelu, Relu})
  `EXPECT(e_mode, requant_mode_i == Signed)

  a_enables: assert property (valid |-> ##2 ita_activation.i_requantizer.calc_en_i ##1 ita_activation.i_requantizer.calc_en_q_i);
  a_constants: assert property (ita_activation.i_requantizer.eps_mult_i == requant_mult_i &&
      ita_activation.i_requantizer.right_shift_i == requant_shift_i && ita_activation.i_requantizer.mode_i == Signed &&
      ita_activation.i_requantizer.add_i == {N{requant_add_i}});
  for (genvar i = 0; i < N; i++) begin : lane
    requant_t x, x_q2;
    assign x    = data_i[i];
    assign x_q2 = $past(x, 2);
    a_identity: assert property (valid && act == Identity |-> ##4 signed'(data_o[i]) == $past(x, 4));
    a_requantized: assert property (valid && act != Identity |-> ##4 data_o[i] == ita_activation.i_requantizer.requant_oup_o[i]);
    a_relu: assert property (valid && act == Relu |-> ##2
        signed'(ita_activation.i_requantizer.result_i[i]) == (x_q2 > 0 ? int'(x_q2) : 0));
    a_gelu_input: assert property (valid && act == Gelu |-> ita_activation.gelu_instances[i].i_gelu.data_i == x &&
        ita_activation.gelu_instances[i].i_gelu.calc_en_i ##1 ita_activation.gelu_instances[i].i_gelu.calc_en_q_i);
    a_gelu_output: assert property (valid && act == Gelu |-> ##2
        ita_activation.i_requantizer.result_i[i] == ita_activation.gelu_instances[i].i_gelu.data_o);
    a_unused_quiet: assert property (valid && act != Gelu |-> ita_activation.gelu_instances[i].i_gelu.data_i == 0);
  end
  c_switch: cover property (valid && act == Gelu ##1 valid && act == Relu ##1 valid && act == Identity ##4 1);
endmodule

`ifndef PARAMS_ita_activation
  `define PARAMS_ita_activation
`endif
bind ita_activation ita_activation_props #(`PARAMS_ita_activation) props (.*);
