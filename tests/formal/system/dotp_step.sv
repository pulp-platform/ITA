// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// One stage at an arbitrary position: if the sum so far is within its bound, the new one is within
// the next bound, which 26 bits can hold.
module fv_dotp_step import ita_package::*; (
  input logic clk_i, input logic signed [WO-1:0] prev_i, input logic signed [WI:0] a_i,
  input logic signed [WI-1:0] b_i, input logic [$clog2(M)-1:0] pos_i
);
  localparam int MaxProduct = 255 * 128;
  logic signed [WO-1:0] product;
  ita_dotp #(.M(1), .WI(WI), .WO(WO)) dut (.inp1_i(a_i), .inp2_i(b_i), .oup_o(product));
  default clocking @(posedge clk_i); endclocking
  m_operand: assume property (a_i >= -128 && a_i <= 255); // what ita_sumdotp can produce

  int prev, bound;
  assign prev  = int'(prev_i);
  assign bound = int'(pos_i) * MaxProduct;
  a_product_bound: assert property (int'(product) <= MaxProduct && int'(product) >= -MaxProduct);
  a_fits: assert property (prev <= bound && prev >= -bound |->
      prev + int'(product) < 2**(WO-1) && prev + int'(product) >= -(2**(WO-1)));
endmodule
