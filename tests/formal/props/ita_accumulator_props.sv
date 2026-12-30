// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Accumulator with its partial sum buffer: the result of an entry is the sum over all inner tiles
// plus the bias, for any number of inner tiles.
module ita_accumulator_props import ita_package::*; #(
  parameter bit USE_LEMMAS = 0
) (
  input logic clk_i, rst_ni, calc_en_i, calc_en_q_i, first_tile_i, first_tile_q_i, last_tile_i, last_tile_q_i,
  input oup_t oup_i, input bias_t inp_bias_i, input oup_t result_o
);
  localparam int Entries = M * M / N;
  typedef logic [$clog2(Entries)-1:0] entry_t;

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  // Any entry. It has no driver, so the solver chooses it.
  entry_t watched;
  m_watched: assume property (@(posedge clk_i) disable iff (0) $stable(watched));

  // Position of the next value, and what is known about its tile. The first tile of a sum follows
  // the last tile of the sum before.
  entry_t entry, entry_q;
  logic is_first, was_last;   // for entries after the first one, those of the tile
  logic calc_q, first_q, last_q;
  wire start_tile = entry == 0;
  wire end_tile   = entry == Entries - 1;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin
      entry <= 0; entry_q <= 0; is_first <= 1; was_last <= 1; calc_q <= 0; first_q <= 0; last_q <= 0;
    end else begin
      calc_q <= calc_en_i; first_q <= first_tile_i; last_q <= last_tile_i; entry_q <= entry;
      if (calc_en_i) begin
        entry    <= entry + 1;
        is_first <= end_tile ? last_tile_i : first_tile_i; // of the next value
        was_last <= last_tile_i;
      end
    end
  `EXPECT(e_first, calc_en_i |-> first_tile_i == is_first)
  `EXPECT(e_last, calc_en_i && !start_tile |-> last_tile_i == was_last)
  `EXPECT(e_stages, calc_en_q_i == calc_q && (calc_q -> first_tile_q_i == first_q && last_tile_q_i == last_q))

  // The sum of the watched entry over the tiles so far, while it is incomplete.
  wire hit = calc_q && entry_q == watched;
  oup_t sum;
  logic partial;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin sum <= '0; partial <= 0; end
    else if (hit) begin
      partial <= !last_q;
      for (int i = 0; i < N; i++) sum[i] <= (first_q ? WO'(0) : sum[i]) + oup_i[i];
    end

  // Pointers of the buffer, and the sum that it holds for the watched entry. `next` is the position
  // of the value after those that have been written.
  entry_t next;
  logic next_first, next_last;
  assign next       = calc_q ? entry_q : entry;
  assign next_first = calc_q ? first_q : is_first;
  assign next_last  = calc_q ? last_q : was_last;
  wire pointers_ok = (start_tile -> is_first == was_last) &&
      (calc_q -> entry == entry_t'(entry_q + 1) && was_last == last_q && is_first == (start_tile ? last_q : first_q)) &&
      ita_accumulator.read_addr_q == (is_first ? 0 : entry) &&
      ita_accumulator.write_addr_q == (next == 0 || next_last ? 0 : next) &&
      partial == (next > watched ? !next_last : !next_first);
  wire memory_ok = partial ->
      ita_accumulator.partialsum_buffer_sram.i_partialsum_buffer.sram[watched] == sum;
  wire read_ok = hit && !first_q -> ita_accumulator.read_data == sum;
  if (USE_LEMMAS) begin : lemma
    m_pointers: assume property (@(posedge clk_i) disable iff (0) pointers_ok);
  end else begin : lemma
    l_pointers: assert property (@(posedge clk_i) disable iff (0) pointers_ok);
  end
  l_memory: assert property (memory_ok && read_ok);

  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> result_o == '0);
  for (genvar i = 0; i < N; i++) begin : lane
    logic signed [WO-1:0] total;
    assign total = (first_q ? WO'(0) : sum[i]) + oup_i[i] + WO'(signed'(inp_bias_i[i]));
    a_total: assert property (memory_ok && read_ok && hit && last_q |=> result_o[i] == $past(total));
    // The bias counts once per output, not once per tile.
    a_partial_is_silent: assert property (!(calc_q && last_q) |=> result_o[i] == 0);
  end
  a_write_partial: assert property (ita_accumulator.write_en == (calc_q && !last_q));
  a_read_partial:  assert property (ita_accumulator.read_en == (calc_en_i && !first_tile_i));
  a_no_collision:  assert property (ita_accumulator.write_en && ita_accumulator.read_en |->
                                    ita_accumulator.write_addr != ita_accumulator.read_addr);
  c_two_tiles: cover property (hit && last_q && !first_q);
endmodule

`ifndef PARAMS_ita_accumulator
  `define PARAMS_ita_accumulator
`endif
bind ita_accumulator ita_accumulator_props #(`PARAMS_ita_accumulator) props (.*);
