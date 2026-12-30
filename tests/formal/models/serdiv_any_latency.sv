// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Divider for the proofs about the softmax and the complete accelerator. It takes any number of
// cycles, which covers the latency of ita_serdiv. Its result is not a quotient but the divisor
// itself: the softmax only passes the result on, so finding the divisor of a row where the quotient
// belongs shows that each row gets its own quotient. The division itself is proven in serdiv.tcl.
module ita_serdiv #(parameter WIDTH = 32) (
  input  logic             clk_i,
  input  logic             rst_ni,
  input  logic [WIDTH-1:0] op_a_i,
  input  logic [WIDTH-1:0] op_b_i,
  input  logic [1:0]       opcode_i,
  input  logic             in_vld_i,
  output logic             in_rdy_o,
  input  logic             flush_i,
  output logic             out_vld_o,
  input  logic             out_rdy_i,
  output logic [WIDTH-1:0] res_o
);
  logic busy, finish; // `finish` is arbitrary
  logic [WIDTH-1:0] b;
  assign in_rdy_o  = !busy;
  assign out_vld_o = busy && finish;
  assign res_o     = b;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) busy <= 0;
    else if (in_vld_i && in_rdy_o) begin busy <= 1; b <= op_b_i; end
    else if (out_vld_o && out_rdy_i) busy <= 0;

  // What the real divider needs for a quotient of 8 bits (see serdiv.tcl).
  a_operands: assert property (@(posedge clk_i) disable iff (!rst_ni)
      in_vld_i |-> op_a_i == ita_package::SoftmaxScalar && op_b_i >= 256 && opcode_i == 0 && !flush_i);
endmodule
