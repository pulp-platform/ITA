// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// FormalRNM does not support the streaming operators in these two modules. Here they are without
// them. streaming/run.sh compares both versions in Verilator.
`ifdef STREAMING_TB
  `define FV_NAME(name) name``_model
`else
  `define FV_NAME(name) name
`endif

module `FV_NAME(ita_inp1_mux) import ita_package::*; (
  input logic clk_i, input logic rst_ni, input logic calc_en_i, input inp_t inp_i, output weight_t inp1_o
);
  assign inp1_o = calc_en_i ? {N{inp_i}} : '0;
endmodule

module `FV_NAME(ita_fifo_controller) import ita_package::*; (
  input logic clk_i, input logic rst_ni, input requant_oup_t requant_oup_i, input logic activation_done_i,
  input logic fifo_full_i, output logic push_to_fifo_o, output fifo_data_t data_to_fifo_o
);
  assign push_to_fifo_o = activation_done_i;
  assign data_to_fifo_o = activation_done_i ? requant_oup_i : '0;
endmodule
