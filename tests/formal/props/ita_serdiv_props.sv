// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Serial divider. The softmax uses it as an unsigned divider with the dividend 65280.
module ita_serdiv_props #(
  parameter int WIDTH = 8, // of the divider, see the bind below
  parameter bit SOFTMAX = 0 // only the operands of the softmax
) (
  input logic clk_i, input logic rst_ni, input logic [WIDTH-1:0] op_a_i, input logic [WIDTH-1:0] op_b_i,
  input logic [1:0] opcode_i, input logic in_vld_i, input logic flush_i, input logic out_rdy_i,
  input logic in_rdy_o, out_vld_o, input logic [WIDTH-1:0] res_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  if (SOFTMAX) begin : g_softmax
    `EXPECT(e_operands, @(posedge clk_i) op_a_i == ita_package::SoftmaxScalar && opcode_i == 0 && !flush_i &&
                        op_b_i < 2**ita_package::SoftmaxAccDataWidth)
  end

  logic [WIDTH-1:0] a, b;
  logic [1:0] op;
  logic busy;
  logic [$clog2(WIDTH+4)-1:0] cycles; // since the operands were accepted
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin
      a <= 0; b <= 0; op <= 0; busy <= 0; cycles <= 0;
    end else begin
      if (in_vld_i && in_rdy_o) begin
        a <= op_a_i; b <= op_b_i; op <= opcode_i; busy <= 1; cycles <= 0;
      end else if (flush_i || (out_vld_o && out_rdy_i)) busy <= 0;
      else if (cycles != '1) cycles <= cycles + 1;
    end

  // RISC-V semantics, which the divider inherited: x/0 is all ones, x%0 is x, and the overflow of
  // the smallest number divided by -1 wraps.
  logic [WIDTH-1:0] abs_a, abs_b, uq, ur, expected;
  logic is_signed, neg_a, neg_b;
  assign is_signed = op[0];
  assign neg_a     = is_signed && a[WIDTH-1];
  assign neg_b     = is_signed && b[WIDTH-1];
  assign abs_a     = neg_a ? -a : a;
  assign abs_b     = neg_b ? -b : b;
  assign uq        = abs_a / abs_b;
  assign ur        = abs_a % abs_b;
  always_comb
    if (b == 0) expected = op[1] ? a : '1;
    else        expected = op[1] ? (neg_a ? -ur : ur) : (neg_a ^ neg_b ? -uq : uq);

  a_idle_ready: assert property (!flush_i |-> in_rdy_o == !busy);
  a_out_busy:   assert property (busy == (ita_serdiv.state_q != ita_serdiv.IDLE) && (out_vld_o -> busy));
  a_exclusive:  assert property (!(in_rdy_o && out_vld_o));
  a_latency:    assert property (busy && cycles > WIDTH |-> out_vld_o || flush_i);
  a_out_stable: assert property (out_vld_o && !out_rdy_i && !flush_i |=>
                                 (out_vld_o || flush_i) && $stable(res_o));
  a_flush:      assert property (flush_i |-> !in_rdy_o && !out_vld_o);
  a_flushed:    assert property (flush_i |=> in_rdy_o || flush_i);

  if (!SOFTMAX) begin : g_all
    a_udiv: assert property (out_vld_o && op == 0 |-> res_o == expected);
    a_urem: assert property (out_vld_o && op == 2 |-> res_o == expected);
    a_div:  assert property (out_vld_o && op == 1 && b != 0 |-> res_o == expected);
    a_rem:  assert property (out_vld_o && op == 3 && b != 0 |-> res_o == expected);
    // The leading zeros of a dividend of -1 are counted wrongly, so -1/1 is 0. ITA never uses the
    // signed operations.
    a_div_other: assert property (out_vld_o && op == 1 && b != 0 && a != '1 |-> res_o == expected);
    a_rem_other: assert property (out_vld_o && op == 3 && b != 0 && a != '1 |-> res_o == expected);
    a_signed_by_zero: assert property (out_vld_o && op[0] && b == 0 |-> res_o == expected);
  end else begin : g_all
    // res == a / b without a division.
    logic [2*WIDTH-1:0] low;
    assign low = (2*WIDTH)'(res_o) * b;
    // One proof for each position of the first one of the divisor, which is much easier.
    // The sum of a row is at least 256 (a_sum_min in softmax_checks.sv).
    for (genvar m = 8; m < WIDTH - 1; m++) begin : msb
      a_quotient: assert property (out_vld_o && b[WIDTH-1:m] == 1 |-> low <= a && a < low + b);
    end
    a_fits:     assert property (out_vld_o && b >= 256 |-> res_o < 256);
    a_by_zero:  assert property (out_vld_o && b == 0 |-> res_o == '1);
  end
  c_result: cover property (out_vld_o && res_o == 3);
  c_slow:   cover property (out_vld_o && cycles == WIDTH);
endmodule

`ifndef PARAMS_ita_serdiv
  `define PARAMS_ita_serdiv
`endif
bind ita_serdiv ita_serdiv_props #(.WIDTH(WIDTH) `PARAMS_ita_serdiv) props (.*);
