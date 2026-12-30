// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// One group of values on its way through the pipeline of the softmax, against the integer model of
// PyITA (streamingPartialSoftmax in PyITA/softmax.py).
module ita_softmax_props import ita_package::*; #(
  parameter int MAX_GROUPS = 127 // groups of N values in a row
) (
  input logic clk_i, rst_ni, input ctrl_t ctrl_i, input step_e step_i, input logic calc_en_i,
  input requant_oup_t requant_oup_i, input logic calc_stream_soft_en_i, input counter_t soft_addr_div_o,
  input logic softmax_done_o, pop_softmax_fifo_o, input inp_t inp_i, inp_stream_soft_o,
  input logic [SoftmaxAccDataWidth-1:0] div_inp_o, input logic [NumDiv-1:0] div_valid_o, div_ready_i, div_valid_i, div_ready_o,
  input logic [NumDiv-1:0][DividerWidth-1:0] div_oup_i,
  input logic [1:0] read_acc_en_o, input logic [1:0][InputAddrWidth-1:0] read_acc_addr_o,
  input logic [1:0][SoftmaxAccDataWidth-1:0] read_acc_data_i, input logic write_acc_en_o,
  input logic [InputAddrWidth-1:0] write_acc_addr_o, input logic [SoftmaxAccDataWidth-1:0] write_acc_data_o,
  input requant_t prev_max_o, max_i, input requant_oup_t max_o, input logic [1:0] read_max_en_o,
  input logic [1:0][InputAddrWidth-1:0] read_max_addr_o, input requant_t [1:0] read_max_data_i,
  input logic write_max_en_o, input logic [InputAddrWidth-1:0] write_max_addr_o, input requant_t write_max_data_o
);
  localparam int Entries = M * M / N;
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  wire calc = calc_en_i && step_i == QK;
  logic [3:1] calc_q;
  requant_oup_t x_q;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) calc_q <= '0; else calc_q <= {calc_q[2:1], calc};
  always_ff @(posedge clk_i) x_q <= requant_oup_i;

  // The group within its row, at the second and third stage.
  int group_q, group_q2;
  assign group_q  = int'(ita_softmax.tile_q2) * (M / N) + int'(ita_softmax.count_q2) / M;
  assign group_q2 = int'(ita_softmax.tile_q3) * (M / N) + int'(ita_softmax.count_q3) / M;
  wire dividers_ok = ita_softmax.div_write_q < NumDiv; // the index of the next divider
  wire quotient    = dividers_ok && div_valid_i[ita_softmax.div_write_q];

  // The counters start in another step.
  `EXPECT(e_counters, calc |-> ita_softmax.count_q1 < Entries)
  `EXPECT(e_groups, calc_q[2] |-> group_q2 < MAX_GROUPS && ita_softmax.count_q3 < Entries)
  // The buffer returns the sum of the groups before.
  `EXPECT(e_old_sum, calc_q[2] && group_q2 != 0 |-> read_acc_data_i[0] >= 256 && 32'(read_acc_data_i[0]) <= 256 * N * group_q2)
  // Both write to the same buffer.
  `EXPECT(e_write_port, !(calc_q[3] && !ita_softmax.push_to_fifo && quotient))
  // Proven for ita_max_finder.
  logic [N-1:0] is_max, not_above;
  for (genvar i = 0; i < N; i++) begin : finder
    assign is_max[i]    = signed'(max_i) == signed'(max_o[i]);
    assign not_above[i] = signed'(max_i) >= signed'(max_o[i]);
  end
  `EXPECT(e_max, &not_above && max_i >= prev_max_o && (max_i == prev_max_o || |is_max))

  // Stage 1: the maximum so far, and the distance of each value from it.
  int old_distance;
  assign old_distance = int'(max_i) - int'(signed'(read_max_data_i[0]));
  logic [N-1:0] shift_ok;
  for (genvar i = 0; i < N; i++) begin : lane
    int distance;
    assign distance    = int'(max_i) - int'(signed'(x_q[i]));
    assign shift_ok[i] = 32'(ita_softmax.shift_d[i]) == distance;
  end
  a_control: assert property (ita_softmax.calc_en_q1 == calc_q[1] && ita_softmax.calc_en_q2 == calc_q[2] &&
                              ita_softmax.calc_en_q3 == calc_q[3]);
  a_max_in:  assert property (calc_q[1] |-> max_o == x_q && prev_max_o == (group_q == 0 ? -8'sd128 : read_max_data_i[0]));
  a_shifts:  assert property (calc_q[1] |-> shift_ok == '1);
  a_old_shift: assert property (calc_q[1] |-> 32'(ita_softmax.shift_sum_d) == (group_q == 0 ? 0 : old_distance));
  // Stage 2: the maximum is stored, and 2**-distance is added for each value.
  logic [31:0] sum;
  logic [SoftmaxAccDataWidth-1:0] short_sum; // the same with the width of the design
  logic [N-1:0] no_shift;
  always_comb begin
    sum       = 0;
    short_sum = 0;
    for (int i = 0; i < N; i++) begin
      sum         += 32'(9'h100 >> ita_softmax.shift_q[i]);
      short_sum   += 9'h100 >> ita_softmax.shift_q[i];
      no_shift[i]  = ita_softmax.shift_q[i] == 0;
    end
    if (group_q2 != 0) begin
      sum       += 32'(read_acc_data_i[0] >> ita_softmax.shift_sum_q);
      short_sum += read_acc_data_i[0] >> ita_softmax.shift_sum_q;
    end
  end
  wire largest_counts = |no_shift || (group_q2 != 0 && ita_softmax.shift_sum_q == 0);
  a_write_max: assert property (calc_q[2] |-> write_max_en_o && write_max_data_o == $past(max_i));
  a_sum:       assert property (ita_softmax.calc_en_q2 && ita_softmax.count_q3 < Entries |-> ita_softmax.exp_sum_d == short_sum);
  // The largest value counts in full, so the sum is at least 256 and the quotient has 8 bits.
  a_max_counts: assert property (calc_q[1] |=> largest_counts);
  a_sum_min:   assert property (calc_q[2] && largest_counts |-> ita_softmax.exp_sum_d >= 256);
  a_sum_max:   assert property (calc_q[2] |-> sum <= 256 * N * (group_q2 + 1));
  a_sum_fits:  assert property (calc_q[2] |-> sum < 2**SoftmaxAccDataWidth);
  // Stage 3: the sum goes to its buffer, or for the last group of a row to the divider.
  a_store: assert property (ita_softmax.calc_en_q3 |-> ita_softmax.exp_sum_q == $past(ita_softmax.exp_sum_d));
  a_stored_sum: assert property (calc_q[3] && dividers_ok && !ita_softmax.push_to_fifo |->
      write_acc_en_o && write_acc_addr_o == InputAddrWidth'(ita_softmax.count_q4) && write_acc_data_o == ita_softmax.exp_sum_q);
  a_divided_sum: assert property (ita_softmax.push_to_fifo |-> ita_softmax.data_to_fifo == ita_softmax.exp_sum_q);
  // Quotients come back in the order of the rows.
  a_dividers: assert property (ita_softmax.div_read_q < NumDiv && dividers_ok);
  a_quotient: assert property (quotient |-> write_acc_en_o && write_acc_addr_o == InputAddrWidth'(soft_addr_div_o) &&
      write_acc_data_o == SoftmaxAccDataWidth'(div_oup_i[ita_softmax.div_write_q]));
  c_smallest_sum: cover property (calc_q[2] && ita_softmax.exp_sum_d == 256);
endmodule

`ifndef PARAMS_ita_softmax
  `define PARAMS_ita_softmax
`endif
bind ita_softmax ita_softmax_props #(`PARAMS_ita_softmax) props (.*);
