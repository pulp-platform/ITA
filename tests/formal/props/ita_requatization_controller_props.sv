// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

module ita_requatization_controller_props import ita_package::*; (
  input step_e requantizer_step_i, input ctrl_t ctrl_i, input requant_const_t requant_mult_o, requant_shift_o,
  input requant_t requant_add_o, input requant_mode_e requant_mode_o,
  input requant_const_t activation_requant_mult_o, activation_requant_shift_o,
  input requant_t activation_requant_add_o, input requant_mode_e activation_requant_mode_o
);
  // Each of the eight steps with weights has constants of its own.
  for (genvar s = Q; s <= F2; s++) begin : step
    always_comb if (requantizer_step_i == step_e'(s)) begin
      a_mult:  assert (requant_mult_o  == ctrl_i.eps_mult[s-1]);
      a_shift: assert (requant_shift_o == ctrl_i.right_shift[s-1]);
      a_add:   assert (requant_add_o   == ctrl_i.add[s-1]);
    end
  end
  always_comb begin
    // A linear layer uses the first set.
    if (requantizer_step_i == MatMul)
      a_matmul: assert (requant_mult_o == ctrl_i.eps_mult[0] && requant_shift_o == ctrl_i.right_shift[0] &&
                        requant_add_o == ctrl_i.add[0]);
    a_activation: assert (activation_requant_mult_o == ctrl_i.activation_requant_mult &&
        activation_requant_shift_o == ctrl_i.activation_requant_shift &&
        activation_requant_add_o == ctrl_i.activation_requant_add);
    a_signed: assert (requant_mode_o == Signed && activation_requant_mode_o == Signed);
  end
endmodule

`ifndef PARAMS_ita_requatization_controller
  `define PARAMS_ita_requatization_controller
`endif
bind ita_requatization_controller ita_requatization_controller_props #(`PARAMS_ita_requatization_controller) props (.*);
