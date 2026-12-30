// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Requantizer: round(x * mult / 2**shift) + add, saturated to 8 bits, two cycles later.
module ita_requantizer_props import ita_package::*; #(
  parameter bit USE_LEMMAS = 0,
  parameter bit UNSIGNED  = 0,
  // The product has 35 bits. A larger shift selects a rounding bit outside of it.
  parameter int MAX_SHIFT = 35
) (
  input logic clk_i, input logic rst_ni, input requant_const_t eps_mult_i,
  input requant_const_t right_shift_i, input logic calc_en_i, input oup_t result_i,
  input requant_oup_t add_i, input requant_mode_e mode_i, input logic calc_en_q_i, input requant_oup_t requant_oup_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  logic calc_q;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) calc_q <= 0; else calc_q <= calc_en_i;
  `EXPECT(e_calc, calc_en_q_i == calc_q)
  `EXPECT(e_mode, @(posedge clk_i) disable iff (0) mode_i == (UNSIGNED ? Unsigned : Signed))
  `EXPECT(e_shift, @(posedge clk_i) disable iff (0) right_shift_i <= MAX_SHIFT)

  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> requant_oup_o == '0);
  a_idle:  assert property (!calc_en_i |=> ##1 requant_oup_o == '0);

  for (genvar i = 0; i < N; i++) begin : lane
    typedef logic signed [39:0] wide_t;
    logic signed [WO:0]     x;
    logic signed [EMS+WO:0] product; // the same term as in the design, so the solver needs no multiplier
    wide_t rounded, rounded_q, sum;
    requant_t expected;
    always_comb begin
      if (ita_requantizer.mode_i === Unsigned) x = {1'b0, ita_requantizer.result_i[i]};
      else                         x = signed'(ita_requantizer.result_i[i]);
      product = signed'({1'b0, ita_requantizer.eps_mult_i}) * signed'(x);
      // Half is rounded up, also for negative numbers, as in PyITA.
      rounded = right_shift_i == 0 ? wide_t'(product)
                                   : (wide_t'(product) + (wide_t'(1) <<< (right_shift_i - 1))) >>> right_shift_i;
    end
    always_ff @(posedge clk_i) rounded_q <= rounded;
    assign sum      = rounded_q + wide_t'(signed'(ita_requantizer.add_q1[i]));
    assign expected = sum > 127 ? 8'sd127 : sum < -128 ? -8'sd128 : sum[7:0];

    // First stage. The product needs only 34 of its 35 bits.
    wire product_ok = product[EMS+WO] == product[EMS+WO-1];
    wire round_ok   = calc_en_i -> wide_t'(signed'(ita_requantizer.shifted_d[i])) == rounded;
    if (USE_LEMMAS) begin : lemma
      m_product: assume property (@(posedge clk_i) disable iff (0) product_ok);
      m_round:   assume property (@(posedge clk_i) disable iff (0) round_ok);
    end else begin : lemma
      l_product: assert property (@(posedge clk_i) disable iff (0) product_ok);
      l_round:   assert property (@(posedge clk_i) disable iff (0) product_ok -> round_ok);
    end
    a_math: assert property (calc_en_i |=> ##1 signed'(requant_oup_o[i]) == $past(expected));
    a_zero_mult: assert property (calc_en_i && eps_mult_i == 0 |=> ##1 requant_oup_o[i] == $past(add_i[i], 2));
  end
  c_negative_half: cover property (calc_en_i && right_shift_i == 1 && lane[0].product == -1);
  c_saturate_high: cover property (calc_en_i ##1 lane[0].sum > 127);
  c_saturate_low:  cover property (calc_en_i ##1 lane[0].sum < -128);
endmodule

`ifndef PARAMS_ita_requantizer
  `define PARAMS_ita_requantizer
`endif
bind ita_requantizer ita_requantizer_props #(`PARAMS_ita_requantizer) props (.*);
