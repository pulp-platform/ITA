// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Lanes of the adder tree, with arbitrary dot products (models/dotp_any_result.sv).
module ita_sumdotp_props import ita_package::*; (
  input logic sign_mode_i, input logic signed [N-1:0][M-1:0][WI-1:0] inp1_i, inp2_i,
  input logic signed [N-1:0][WO-1:0] oup_o
);
  for (genvar i = 0; i < N; i++) begin : lane
    logic [M-1:0][WI:0] operand;
    for (genvar j = 0; j < M; j++) begin : element
      // Softmax outputs have no sign, all other inputs do.
      assign operand[j] = {sign_mode_i & inp1_i[i][j][WI-1], inp1_i[i][j]};
    end
    always_comb begin
      a_input:  assert (ita_sumdotp.calculate_dotp[i].i_dotp.inp1_i == operand);
      a_weight: assert (ita_sumdotp.calculate_dotp[i].i_dotp.inp2_i == inp2_i[i]);
      a_output: assert (oup_o[i] == ita_sumdotp.calculate_dotp[i].i_dotp.oup_o);
    end
  end
endmodule

`ifndef PARAMS_ita_sumdotp
  `define PARAMS_ita_sumdotp
`endif
bind ita_sumdotp ita_sumdotp_props #(`PARAMS_ita_sumdotp) props (.*);
