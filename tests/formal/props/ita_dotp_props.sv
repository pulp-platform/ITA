// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Dot product. Each stage adds the product of its own two operands, exactly. By induction over the
// stages, the output is the exact sum of all products. fv_dotp_step in system/dotp_step.sv shows that
// the sum fits.
module ita_dotp_props #(
  parameter int M = 64, parameter int WI = 8, parameter int WO = 26, parameter int WS = WI + 1
) (
  input logic signed [WS*M-1:0] inp1_i, input logic signed [WI*M-1:0] inp2_i, input logic signed [WO-1:0] oup_o,
  input logic signed [WO-1:0] int_dotp [0:M-1]
);
  always_comb begin
    a_first:  assert (int_dotp[0] == signed'(inp1_i[0 +: WS]) * signed'(inp2_i[0 +: WI]));
    a_output: assert (oup_o == int_dotp[M-1]);
  end
  for (genvar i = 1; i < M; i++) begin : stage
    always_comb
      a_adds: assert (int_dotp[i] == int_dotp[i-1] + signed'(inp1_i[WS*i +: WS]) * signed'(inp2_i[WI*i +: WI]));
  end
endmodule

`ifndef PARAMS_ita_dotp
  `define PARAMS_ita_dotp
`endif
bind ita_dotp ita_dotp_props #(`PARAMS_ita_dotp) props (.*);
