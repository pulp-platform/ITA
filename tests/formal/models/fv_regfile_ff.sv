// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Flip-flop models of the latch-based register files, for the proofs that use one clock.
// regfile.tcl proves that they behave like the originals, whose clock gates need two clock phases.
module fv_regfile_ff #(
    parameter ADDR_WIDTH = 5, parameter DATA_WIDTH = 32, parameter N_READ = 2, parameter N_EN = 1
) (
    input  logic                                 clk,
    input  logic                                 rst_n,
    input  logic [N_READ-1:0]                    ReadEnable,
    input  logic [N_READ-1:0][ADDR_WIDTH-1:0]    ReadAddr,
    output logic [N_READ-1:0][DATA_WIDTH-1:0]    ReadData,
    input  logic                                 WriteEnable,
    input  logic [ADDR_WIDTH-1:0]                WriteAddr,
    input  logic [N_EN-1:0][DATA_WIDTH/N_EN-1:0] WriteData,
    input  logic [N_EN-1:0]                      WriteSelect
);
  logic [N_EN-1:0][DATA_WIDTH/N_EN-1:0] mem [2**ADDR_WIDTH];
  logic [N_READ-1:0][ADDR_WIDTH-1:0]    raddr;

  always_ff @(posedge clk)
    for (int k = 0; k < 2**ADDR_WIDTH; k++)
      for (int l = 0; l < N_EN; l++)
        if (WriteEnable && WriteAddr == k && WriteSelect[l]) mem[k][l] <= WriteData[l];

  for (genvar z = 0; z < N_READ; z++) begin : port
    always_ff @(posedge clk or negedge rst_n)
      if (!rst_n) raddr[z] <= '0;
      else if (ReadEnable[z]) raddr[z] <= ReadAddr[z];
    assign ReadData[z] = mem[raddr[z]];
  end
endmodule
