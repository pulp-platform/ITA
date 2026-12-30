// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The first result of a linear layer with one tile, from the weights to the output:
//   requantize(sum_j input[j] * weight[lane][j] + bias[lane])
// One input is 1, the others are 0, and the multiplier of the requantizer is 1. This checks the way
// of every weight and bias to its lane; the arithmetic is proven in fv_dotp and fv_requantizer.
module fv_ita_linear import ita_package::*; #(
  parameter int ONE = 0 // position of the input that is 1
) (
  input logic clk_i, input ctrl_t ctrl, input inp_weight_t inp_weight_i, input bias_t inp_bias_i
);
  logic rst_ni = 0;
  always_ff @(posedge clk_i) rst_ni <= 1;
  ctrl_t ctrl_i;
  always_comb begin
    ctrl_i = ctrl;
    ctrl_i.start = 1; ctrl_i.layer = Linear; ctrl_i.activation = Identity;
    ctrl_i.tile_s = 1; ctrl_i.tile_e = 1; ctrl_i.tile_p = 1; ctrl_i.tile_f = 1;
    ctrl_i.eps_mult = {N_REQUANT_CONSTS{8'd1}};
  end
  inp_t inp_i;
  for (genvar j = 0; j < M; j++) begin : element
    assign inp_i[j] = j == ONE ? 8'd1 : 8'd0;
  end
  logic inp_ready_o, inp_weight_ready_o, inp_bias_ready_o, valid_o, busy_o, ready_i;
  requant_oup_t oup_o;
  ita dut (.inp_valid_i(1'b1), .inp_weight_valid_i(1'b1), .inp_bias_valid_i(1'b1), .*);
  assign ready_i = 1;

  default clocking @(posedge clk_i); endclocking
  m_const: assume property ($stable(ctrl));
  m_shift: assume property (ctrl.right_shift[0] <= 35);

  logic [$clog2(N_WRITE_EN)-1:0] beat = 0;
  logic loaded = 0, taken = 0, seen = 0;
  logic signed [N-1:0][M-1:0][WI-1:0] weight;
  bias_t bias;
  always_ff @(posedge clk_i) if (rst_ni) begin
    if (inp_weight_ready_o && !loaded) begin
      for (int b = 0; b < N*M/N_WRITE_EN; b++)
        weight[(int'(beat) * N*M/N_WRITE_EN + b) / M][(int'(beat) * N*M/N_WRITE_EN + b) % M] <= inp_weight_i[b];
      beat <= beat + 1;
      if (beat == N_WRITE_EN - 1) loaded <= 1;
    end
    if (inp_ready_o && !taken) begin taken <= 1; bias <= inp_bias_i; end
    if (valid_o) seen <= 1;
  end
  for (genvar i = 0; i < N; i++) begin : lane
    logic signed [27:0] sum;
    logic signed [35:0] r;
    requant_t expected;
    always_comb begin
      sum = 28'(signed'(bias[i])) + 28'(signed'(weight[i][ONE]));
      r = sum;
      if (ctrl.right_shift[0] != 0) r = (r + (36'sd1 <<< (ctrl.right_shift[0] - 1))) >>> ctrl.right_shift[0];
      r += 36'(signed'(ctrl.add[0]));
      expected = r > 127 ? 8'sd127 : r < -128 ? -8'sd128 : r[7:0];
    end
    a_first_result: assert property (valid_o && !seen |-> signed'(oup_o[i]) == expected);
  end
  c_first_result: cover property (valid_o && !seen);
endmodule
