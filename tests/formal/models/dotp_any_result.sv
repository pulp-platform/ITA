// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// A dot product with an arbitrary result, for the proofs about the wiring of the adder tree.
module ita_dotp #(
    parameter integer M = 64, parameter integer WI = 8, parameter integer WO = 26, parameter integer WS = WI + 1
) (
    input logic signed [WS*M-1:0] inp1_i, input logic signed [WI*M-1:0] inp2_i,
    output logic signed [WO-1:0] oup_o
);
endmodule
