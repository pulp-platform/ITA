// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Weight buffer control: two banks, one is filled while the other one is read.
module ita_weight_controller_props import ita_package::*; #(parameter bit USE_LEMMAS = 0) (
  input logic clk_i, input logic rst_ni, input logic inp_weight_valid_i, input inp_weight_t inp_weight_i,
  input logic weight_ready_i, inp_weight_ready_o, weight_valid_o, read_en_o, read_addr_o, write_en_o, write_addr_o,
  input write_data_t write_data_o, input write_select_t write_select_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  // What a user of the buffer counts: accepted beats of weights, and used weight sets.
  logic written, used;
  assign written = inp_weight_valid_i && inp_weight_ready_o;
  assign used    = weight_valid_o && weight_ready_i;
  logic [1:0] full; // how many banks are full
  logic [$clog2(N_WRITE_EN)-1:0] beats;
  logic [$clog2(S+1)-1:0] uses;
  logic fill_bank, use_bank;
  wire filled   = written && beats == N_WRITE_EN - 1;
  wire released = used && uses == S - 1;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin
      full <= 0; beats <= 0; uses <= 0; fill_bank <= 0; use_bank <= 0;
    end else begin
      full <= full + filled - released;
      if (written) beats <= beats + 1;
      if (used) uses <= released ? 0 : uses + 1;
      fill_bank <= fill_bank ^ filled;
      use_bank  <= use_bank ^ released;
    end

  wire state_ok = full <= 2 && uses < S && (fill_bank == use_bank) == (full != 1) &&
      ita_weight_controller.next_q == beats && ita_weight_controller.weight_cnt_q == uses && ita_weight_controller.write_addr_q == fill_bank &&
      ita_weight_controller.read_addr_q == use_bank && $countones(ita_weight_controller.status_q) == full &&
      (full == 1 -> ita_weight_controller.status_q[use_bank]);
  if (USE_LEMMAS) begin : lemma
    m_state: assume property (@(posedge clk_i) state_ok);
  end else begin : lemma
    l_state: assert property (@(posedge clk_i) disable iff (0) state_ok);
  end

  a_ready:        assert property (inp_weight_ready_o == (full != 2));
  a_valid:        assert property (weight_valid_o == (full != 0));
  a_no_deadlock:  assert property (inp_weight_ready_o || weight_valid_o);
  a_write_bank:   assert property (write_en_o |-> write_addr_o == fill_bank);
  a_read_bank:    assert property (read_en_o |-> read_addr_o == use_bank);
  a_write:        assert property (write_en_o == written);
  a_read:         assert property (read_en_o == used);
  a_select:       assert property (write_en_o |-> write_select_o == write_select_t'(1) << beats);
  a_select_quiet: assert property (!write_en_o |-> write_select_o == '0);
  for (genvar k = 0; k < N_WRITE_EN; k++) begin : part
    a_data: assert property (write_data_o[k] == (written && beats == k ? inp_weight_i : '0));
  end
  // A bank in use is never written.
  a_no_overwrite: assert property (write_en_o && weight_valid_o |-> write_addr_o != read_addr_o);
  a_valid_stable: assert property (weight_valid_o && !weight_ready_i |=> weight_valid_o && $stable(read_addr_o));
  a_ready_stable: assert property (inp_weight_ready_o && !inp_weight_valid_i |=> inp_weight_ready_o);
  a_full_after_last_beat: assert property (filled |=> weight_valid_o);
  // weight_cnt_q counts to S, but a weight set serves the M columns of a tile.
  a_uses_per_bank: assert property (released |-> uses == M - 1);

  c_both_full: cover property (full == 2);
  c_released:  cover property (released);
endmodule

`ifndef PARAMS_ita_weight_controller
  `define PARAMS_ita_weight_controller
`endif
bind ita_weight_controller ita_weight_controller_props #(`PARAMS_ita_weight_controller) props (.*);
