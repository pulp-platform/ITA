// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The original latch-based register files next to their flip-flop models, with the same inputs.
// Runs in multi-clock mode, where the clock is a signal and the latches of the clock gates work.
module fv_regfile #(
    parameter int ADDR_WIDTH = 2, parameter int DATA_WIDTH = 4, parameter int N_READ = 2
) (
    input logic clk, input logic rst_n,
    input logic [N_READ-1:0] ReadEnable, input logic [N_READ-1:0][ADDR_WIDTH-1:0] ReadAddr,
    input logic WriteEnable, input logic [ADDR_WIDTH-1:0] WriteAddr,
    input logic [DATA_WIDTH-1:0] WriteData
);
  logic [N_READ-1:0][DATA_WIDTH-1:0] data_latch, data_ff;
  ita_register_file_1w_multi_port_read #(
      .ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(N_READ)
  ) dut (.test_en_i(1'b0), .ReadData(data_latch), .*);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(N_READ)) model (
      .WriteSelect(1'b1), .ReadData(data_ff), .*);

  fv_written_words #(.ADDR_WIDTH(ADDR_WIDTH)) written (.clk, .rst_n, .WriteEnable, .WriteAddr);
  // An open latch passes on the word that the model has just stored.
  for (genvar k = 0; k < 2**ADDR_WIDTH; k++) begin : word
    always_comb if (rst_n && written.valid[k])
      l_word: assert (dut.MemContentxDP[k] == model.mem[k] &&
                      (dut.ClocksxC[k] -> clk && dut.WDataIntxD == model.mem[k]));
  end
  for (genvar z = 0; z < N_READ; z++) begin : port
    always_comb if (rst_n) l_address: assert (dut.RAddrRegxDP[z] == model.raddr[z]);
    a_same: assert property (@(posedge clk) disable iff (!rst_n)
        written.valid[model.raddr[z]] |-> data_latch[z] == data_ff[z]);
    c_read: cover property (@(posedge clk) disable iff (!rst_n)
        written.valid[model.raddr[z]] && data_ff[z] != 0);
  end
endmodule

module fv_regfile_we #(
    parameter int ADDR_WIDTH = 1, parameter int DATA_WIDTH = 8, parameter int N_EN = 4
) (
    input logic clk, input logic rst_n, input logic ReadEnable, input logic [ADDR_WIDTH-1:0] ReadAddr,
    input logic WriteEnable, input logic [ADDR_WIDTH-1:0] WriteAddr,
    input logic [N_EN-1:0][DATA_WIDTH/N_EN-1:0] WriteData, input logic [N_EN-1:0] WriteSelect
);
  logic [N_EN-1:0][DATA_WIDTH/N_EN-1:0] data_latch, data_ff;
  ita_register_file_1w_multi_port_read_we #(
      .ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(1), .N_EN(N_EN)
  ) dut (.ReadData(data_latch), .*);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(1), .N_EN(N_EN)) model (
      .ReadData(data_ff), .*);

  for (genvar l = 0; l < N_EN; l++) begin : part
    fv_written_words #(.ADDR_WIDTH(ADDR_WIDTH)) written (
        .clk, .rst_n, .WriteEnable(WriteEnable && WriteSelect[l]), .WriteAddr);
    for (genvar k = 0; k < 2**ADDR_WIDTH; k++) begin : word
      always_comb if (rst_n && written.valid[k])
        l_word: assert (dut.MemContentxDP[k][l] == model.mem[k][l] &&
                        (dut.ClocksxC[k][l] -> clk && dut.WDataIntxD[l] == model.mem[k][l]));
    end
    a_same: assert property (@(posedge clk) disable iff (!rst_n)
        written.valid[model.raddr[0]] |-> data_latch[l] == data_ff[l]);
    c_read: cover property (@(posedge clk) disable iff (!rst_n)
        written.valid[model.raddr[0]] && data_ff[l] != 0);
  end
endmodule

// The memories of the HWPE buffers. They have no reset, so the read address counts from the first read.
module fv_hwpe_memories #(parameter int ADDR_WIDTH = 2, parameter int DATA_WIDTH = 4) (
    input logic clk, input logic ReadEnable, input logic [ADDR_WIDTH-1:0] ReadAddr,
    input logic WriteEnable, input logic [ADDR_WIDTH-1:0] WriteAddr, input logic [DATA_WIDTH-1:0] WriteData
);
  logic [DATA_WIDTH-1:0] data_scm, data_fifo, data_ff;
  register_file_1r_1w #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH)) dut_scm (.ReadData(data_scm), .*);
  hwpe_stream_fifo_scm #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH)) dut_fifo (
      .rst_n(1'b1), .ReadData(data_fifo), .*);
  fv_regfile_ff #(.ADDR_WIDTH(ADDR_WIDTH), .DATA_WIDTH(DATA_WIDTH), .N_READ(1)) model (
      .rst_n(1'b1), .WriteSelect(1'b1), .ReadData(data_ff), .*);

  logic [2**ADDR_WIDTH-1:0] valid = '0;
  logic was_read = 0;
  always_ff @(posedge clk) begin
    if (WriteEnable) valid[WriteAddr] <= 1;
    if (ReadEnable) was_read <= 1;
  end
  for (genvar k = 0; k < 2**ADDR_WIDTH; k++) begin : word
    always_comb if (valid[k]) begin
      l_scm: assert (dut_scm.MemContentxDP[k] == model.mem[k] &&
                     (dut_scm.ClocksxC[k] -> clk && dut_scm.WDataIntxD == model.mem[k]));
      l_fifo: assert (dut_fifo.MemContentxDP[k] == model.mem[k] &&
                      (dut_fifo.ClocksxC[k] -> clk && dut_fifo.WDataIntxD == model.mem[k]));
    end
  end
  always_comb if (was_read)
    l_address: assert (dut_scm.RAddrRegxDP == model.raddr[0] && dut_fifo.RAddrRegxDP == model.raddr[0]);
  a_same: assert property (@(posedge clk) was_read && valid[model.raddr[0]] |->
                           data_scm == data_ff && data_fifo == data_ff);
  c_read: cover property (@(posedge clk) was_read && valid[model.raddr[0]] && data_ff != 0);
endmodule

// Words that were written since the start. The others are arbitrary in both versions.
module fv_written_words #(parameter int ADDR_WIDTH = 1) (
    input logic clk, input logic rst_n, input logic WriteEnable, input logic [ADDR_WIDTH-1:0] WriteAddr
);
  logic [2**ADDR_WIDTH-1:0] valid;
  always_ff @(posedge clk or negedge rst_n)
    if (!rst_n) valid <= '0;
    else if (WriteEnable) valid[WriteAddr] <= 1;
endmodule
