// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The adder tree with arbitrary results, for the proofs about control and flow control.
module ita_sumdotp import ita_package::*; (
  input  logic                                 sign_mode_i,
  input  logic signed [N-1:0][M-1:0][WI-1:0]   inp1_i,
  input  logic signed [N-1:0][M-1:0][WI-1:0]   inp2_i,
  output logic signed [N-1:0][WO-1:0]          oup_o
);
endmodule
