// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// More latch-based memories under their own names, as flip-flop models (see fv_regfile_ff.sv).
module register_file_1r_1w #(parameter ADDR_WIDTH = 5, parameter DATA_WIDTH = 32) (
    input  logic clk, ReadEnable, input logic [ADDR_WIDTH-1:0] ReadAddr, output logic [DATA_WIDTH-1:0] ReadData,
    input  logic WriteEnable, input logic [ADDR_WIDTH-1:0] WriteAddr, input logic [DATA_WIDTH-1:0] WriteData
);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(1)) ff (
      .rst_n(1'b1), .WriteSelect(1'b1), .*);
endmodule

module hwpe_stream_fifo_scm #(parameter ADDR_WIDTH = 5, parameter DATA_WIDTH = 32) (
    input  logic clk, rst_n, ReadEnable, input logic [ADDR_WIDTH-1:0] ReadAddr, output logic [DATA_WIDTH-1:0] ReadData,
    input  logic WriteEnable, input logic [ADDR_WIDTH-1:0] WriteAddr, input logic [DATA_WIDTH-1:0] WriteData
);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(1)) ff (
      .rst_n(1'b1), .WriteSelect(1'b1), .*);
endmodule
