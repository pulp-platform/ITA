// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// GELU against the integer model of PyITA.
module ita_gelu_props import ita_package::*; import fv_gelu_pkg::*; #(
  parameter bit USE_LEMMAS    = 0,
  parameter bit ANY_CONSTANTS = 0
) (
  input logic clk_i, input logic rst_ni, input gelu_const_t b_i, input gelu_const_t c_i,
  input logic calc_en_i, calc_en_q_i, input requant_t data_i, input gelu_out_t data_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  logic calc_q;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) calc_q <= 0; else calc_q <= calc_en_i;
  `EXPECT(e_calc, @(posedge clk_i) disable iff (0) calc_en_q_i == calc_q)
  if (!ANY_CONSTANTS) begin : g_constants
    `EXPECT(e_constants, @(posedge clk_i) disable iff (0) constants_ok(b_i, c_i))
  end

  // The model in two stages, like the design.
  int abs_q, d, d_square, d_square_q, c_q, l, s;
  logic negative_q;
  requant_t data_q;
  gelu_out_t erf, product;
  assign abs_q    = data_i < 0 ? -int'(data_i) : int'(data_i);
  assign d        = (abs_q > -int'(b_i) ? -int'(b_i) : abs_q) + int'(b_i);
  assign d_square = d * d;
  assign l        = d_square_q + c_q;
  assign s        = (negative_q ? -l : l) + c_q;
  always_ff @(posedge clk_i) begin
    d_square_q <= d_square; c_q <= int'(c_i); negative_q <= data_i < 0; data_q <= data_i;
  end
  // The product, written like in the design, so that the solver sees the same term. a_operands
  // compares its operands with those of the model. It cannot overflow: |data| <= 2**7 and
  // |s| <= 2**16, and the product has 26 bits.
  always_comb begin
    erf     = ita_gelu.erf_sgn_q1 ? -(ita_gelu.poly_sq_q1 + ita_gelu.c_q1) : ita_gelu.poly_sq_q1 + ita_gelu.c_q1;
    product = ita_gelu.data_q1 * (erf + ita_gelu.c_q1);
  end

  wire square_ok = calc_en_i -> int'(ita_gelu.poly_sq_d) == d_square;
  if (USE_LEMMAS) begin : lemma
    m_square: assume property (square_ok);
  end else begin : lemma
    l_square: assert property (square_ok);
  end
  l_square_max: assert property (d >= -172 && d <= 0 && d_square <= 29584);
  a_operands: assert property (calc_en_i |=> ita_gelu.data_q1 == data_q && int'(ita_gelu.gelu_sum_q1) == s &&
                                             s >= -65536 && s <= 65536);
  a_product: assert property (calc_en_q_i |-> ita_gelu.gelu_out_q1 == product);
  a_output:  assert property (data_o == $past(ita_gelu.gelu_out_q1));

  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> data_o == 0);
  a_zero:  assert property (calc_en_i && data_i == 0 |=> ##1 data_o == 0);
  a_hold:  assert property (!calc_en_i |=> ##1 $stable(data_o));

  // PyITA computes with -127 instead of -128, so the results differ for this input.
  int golden_q, golden_q2;
  always_ff @(posedge clk_i) begin
    golden_q  <= gelu(data_i == -8'sd128 ? -8'sd127 : data_i, b_i, c_i);
    golden_q2 <= golden_q;
  end
  a_golden: assert property (calc_en_i |=> ##1 int'(data_o) == golden_q2);
endmodule

`ifndef PARAMS_ita_gelu
  `define PARAMS_ita_gelu
`endif
bind ita_gelu ita_gelu_props #(`PARAMS_ita_gelu) props (.*);
