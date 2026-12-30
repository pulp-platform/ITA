// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Accumulator with its partial sum buffer: the result of an entry is the sum over all inner tiles
// plus the bias.
module fv_accumulator import ita_package::*; #(
  parameter bit USE_LEMMAS = 0,
  parameter int MAX_INNER  = 3
) (
  input logic clk_i, input logic rst_ni, input logic calc_en_i, input oup_t oup_i, input bias_t inp_bias_i,
  input logic [2:0] inner_tiles, // constant
  input logic [$clog2(M*M/N)-1:0] watched // constant, any entry
);
  localparam int Entries = M * M / N;
  typedef logic [$clog2(Entries)-1:0] entry_t;
  logic calc_en_q_i, first_tile_i, first_tile_q_i, last_tile_i, last_tile_q_i;
  oup_t result_o;
  ita_accumulator dut (.*);

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_inner:  assume property (@(posedge clk_i) disable iff (0) inner_tiles >= 1 && inner_tiles <= MAX_INNER);
  m_const:  assume property (@(posedge clk_i) disable iff (0) $stable({inner_tiles, watched}));

  // Position of the values at the two stages of the pipeline.
  entry_t entry, entry_q;
  logic [2:0] tile, tile_q;
  assign first_tile_i   = tile == 0;
  assign last_tile_i    = tile == inner_tiles - 1;
  assign first_tile_q_i = tile_q == 0;
  assign last_tile_q_i  = tile_q == inner_tiles - 1;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin entry <= 0; tile <= 0; entry_q <= 0; tile_q <= 0; calc_en_q_i <= 0; end
    else begin
      calc_en_q_i <= calc_en_i; entry_q <= entry; tile_q <= tile;
      if (calc_en_i) begin
        entry <= entry + 1;
        if (entry == Entries - 1) tile <= last_tile_i ? 0 : tile + 1;
      end
    end

  wire hit = calc_en_q_i && entry_q == watched;
  oup_t sum;                 // of the watched entry over the tiles so far
  logic [2:0] tiles_done;    // of the watched entry
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin sum <= '0; tiles_done <= 0; end
    else if (hit) begin
      tiles_done <= last_tile_q_i ? 0 : tiles_done + 1;
      for (int i = 0; i < N; i++) sum[i] <= (first_tile_q_i ? WO'(0) : sum[i]) + oup_i[i];
    end

  // Pointers of the buffer, and the sum that it holds for the watched entry.
  entry_t next_write;
  logic [2:0] next_write_tile;
  assign next_write      = calc_en_q_i ? entry_q : entry;
  assign next_write_tile = calc_en_q_i ? tile_q : tile;
  wire pointers_ok = tile < inner_tiles && tile_q < inner_tiles &&
      dut.read_addr_q == (first_tile_i ? 0 : entry) &&
      dut.write_addr_q == (next_write_tile == inner_tiles - 1 ? 0 : next_write) &&
      (calc_en_q_i -> {tile, entry} == (entry_q != entry_t'(Entries - 1) ? {tile_q, entry_t'(entry_q + 1)} :
                                        last_tile_q_i ? '0 : {3'(tile_q + 1), entry_t'(0)})) &&
      tiles_done == (next_write > watched ? (next_write_tile == inner_tiles - 1 ? 0 : next_write_tile + 1)
                                          : next_write_tile);
  wire memory_ok = tiles_done != 0 ->
      dut.partialsum_buffer_sram.i_partialsum_buffer.sram[watched] == sum;
  wire read_ok = hit && !first_tile_q_i -> dut.read_data == sum;
  if (USE_LEMMAS) begin : lemma
    m_pointers: assume property (@(posedge clk_i) disable iff (0) pointers_ok);
  end else begin : lemma
    l_pointers: assert property (@(posedge clk_i) disable iff (0) pointers_ok);
  end
  l_memory: assert property (memory_ok && read_ok);

  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> result_o == '0);
  for (genvar i = 0; i < N; i++) begin : lane
    logic signed [WO-1:0] total;
    assign total = (first_tile_q_i ? WO'(0) : sum[i]) + oup_i[i] + WO'(signed'(inp_bias_i[i]));
    a_total: assert property (memory_ok && read_ok && hit && last_tile_q_i |=> result_o[i] == $past(total));
    // The bias counts once per output, not once per tile.
    a_partial_is_silent: assert property (!(calc_en_q_i && last_tile_q_i) |=> result_o[i] == 0);
  end
  a_write_partial: assert property (dut.write_en == (calc_en_q_i && !last_tile_q_i));
  a_read_partial:  assert property (dut.read_en == (calc_en_i && !first_tile_i));
  a_no_collision:  assert property (dut.write_en && dut.read_en |-> dut.write_addr != dut.read_addr);
  c_three_tiles: cover property (hit && last_tile_q_i && inner_tiles == 3);
endmodule
