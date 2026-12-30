// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The register files of ITA under their own names, as flip-flop models (see fv_regfile_ff.sv).
module ita_register_file_1w_multi_port_read #(
    parameter ADDR_WIDTH = 5, parameter DATA_WIDTH = 32, parameter N_READ = 2, parameter N_WRITE = 1
) (
    input  logic                              clk, rst_n, test_en_i,
    input  logic [N_READ-1:0]                 ReadEnable,
    input  logic [N_READ-1:0][ADDR_WIDTH-1:0] ReadAddr,
    output logic [N_READ-1:0][DATA_WIDTH-1:0] ReadData,
    input  logic                              WriteEnable,
    input  logic [ADDR_WIDTH-1:0]             WriteAddr,
    input  logic [DATA_WIDTH-1:0]             WriteData
);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(N_READ)) ff (
      .WriteSelect(1'b1), .*);
endmodule

module ita_register_file_1w_multi_port_read_we #(
    parameter ADDR_WIDTH = 5, parameter DATA_WIDTH = 32, parameter N_READ = 2, parameter N_WRITE = 1,
    parameter N_EN = 4
) (
    input  logic                                 clk, rst_n,
    input  logic [N_READ-1:0]                    ReadEnable,
    input  logic [N_READ-1:0][ADDR_WIDTH-1:0]    ReadAddr,
    output logic [N_READ-1:0][DATA_WIDTH-1:0]    ReadData,
    input  logic                                 WriteEnable,
    input  logic [ADDR_WIDTH-1:0]                WriteAddr,
    input  logic [N_EN-1:0][DATA_WIDTH/N_EN-1:0] WriteData,
    input  logic [N_EN-1:0]                      WriteSelect
);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(N_READ), .N_EN(N_EN)) ff (.*);
endmodule
