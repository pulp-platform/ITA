// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Softmax against the integer model of PyITA (streamingPartialSoftmax in PyITA/softmax.py).
// ---------------------------------------------------------------------------------------------
// One pass through the pipeline of ita_softmax with arbitrary contents of its two buffers.
module fv_softmax_step import ita_package::*; #(
  parameter int MAX_GROUPS = 127 // groups of N values in a row
) (
  input logic clk_i, input logic rst_ni, input logic calc_en_i, input requant_oup_t requant_oup_i,
  input requant_t old_max, input logic [SoftmaxAccDataWidth-1:0] old_sum, input logic [7:0] group,
  input requant_t max_i // arbitrary, see m_max
);
  ctrl_t ctrl_i;
  always_comb begin ctrl_i = '0; ctrl_i.tile_s = 32; end
  counter_t soft_addr_div_o;
  logic softmax_done_o, pop_softmax_fifo_o;
  inp_t inp_stream_soft_o;
  logic [SoftmaxAccDataWidth-1:0] div_inp_o, write_acc_data_o;
  logic [NumDiv-1:0] div_valid_o, div_ready_o;
  logic [1:0] read_acc_en_o, read_max_en_o;
  logic [1:0][InputAddrWidth-1:0] read_acc_addr_o, read_max_addr_o;
  logic write_acc_en_o, write_max_en_o;
  logic [InputAddrWidth-1:0] write_acc_addr_o, write_max_addr_o;
  requant_t prev_max_o, write_max_data_o;
  requant_oup_t max_o;
  requant_t [1:0] read_max_data_i;
  logic [1:0][SoftmaxAccDataWidth-1:0] read_acc_data_i;

  ita_softmax dut (
    .step_i(QK), .calc_stream_soft_en_i(1'b0), .inp_i('0), .div_ready_i('0), .div_valid_i('0),
    .div_oup_i('0), .*);

  // The buffers answer one cycle after a read.
  requant_t old_max_q;
  logic [SoftmaxAccDataWidth-1:0] old_sum_q, old_sum_q2;
  logic [7:0] group_q, group_q2, group_q3;
  logic [3:1] calc_q;
  requant_oup_t x_q;
  assign read_max_data_i = {8'sd0, old_max_q};
  assign read_acc_data_i = {SoftmaxAccDataWidth'(0), old_sum_q2};
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) calc_q <= '0; else calc_q <= {calc_q[2:1], calc_en_i};
  always_ff @(posedge clk_i) begin
    old_max_q <= old_max; old_sum_q <= old_sum; old_sum_q2 <= old_sum_q;
    group_q <= group; group_q2 <= group_q; group_q3 <= group_q2;
    x_q <= requant_oup_i;
  end

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_group: assume property (group < MAX_GROUPS && 32'(old_sum) <= 256 * N * 32'(group) &&
                            (group == 0) == (dut.tile_q1 == 0 && dut.count_q1 < M));
  m_sum:   assume property (group != 0 |-> old_sum >= 256);
  // Proven in fv_max_finder.
  logic [N-1:0] is_max;
  for (genvar i = 0; i < N; i++) begin : finder
    assign is_max[i] = signed'(max_i) == signed'(max_o[i]);
    m_upper: assume property (signed'(max_i) >= signed'(max_o[i]));
  end
  m_max: assume property (max_i >= prev_max_o && (max_i == prev_max_o || |is_max));

  // Stage 1: the maximum so far, and the distance of each value from it.
  wire first_q = group_q == 0;
  int distance [N];
  logic [N-1:0] shift_ok;
  int old_distance;
  assign old_distance = int'(max_i) - int'(old_max_q);
  for (genvar i = 0; i < N; i++) begin : lane
    assign distance[i] = int'(max_i) - int'(signed'(x_q[i]));
    assign shift_ok[i] = 32'(dut.shift_d[i]) == distance[i];
  end
  a_control: assert property (dut.calc_en_q1 == calc_q[1] && dut.calc_en_q2 == calc_q[2] && dut.calc_en_q3 == calc_q[3]);
  a_max_in:  assert property (calc_q[1] |-> max_o == x_q && prev_max_o == (first_q ? -8'sd128 : old_max_q));
  a_shifts:  assert property (calc_q[1] |-> shift_ok == '1);
  a_old_shift: assert property (calc_q[1] |-> 32'(dut.shift_sum_d) == (first_q ? 0 : old_distance));
  // Stage 2: the maximum is stored, and 2**-distance is added for each value.
  logic [31:0] sum;
  logic [SoftmaxAccDataWidth-1:0] short_sum; // the same with the width of the design
  logic [N-1:0] no_shift;
  always_comb begin
    sum       = 0;
    short_sum = 0;
    for (int i = 0; i < N; i++) begin
      sum         += 32'(9'h100 >> dut.shift_q[i]);
      short_sum   += 9'h100 >> dut.shift_q[i];
      no_shift[i]  = dut.shift_q[i] == 0;
    end
    if (group_q2 != 0) begin
      sum       += 32'(old_sum_q2 >> dut.shift_sum_q);
      short_sum += old_sum_q2 >> dut.shift_sum_q;
    end
  end
  a_first_group: assert property (calc_q[2] |-> (group_q2 == 0) == (dut.tile_q3 == 0 && dut.count_q3 < M));
  a_write_max: assert property (calc_q[2] |-> write_max_en_o && write_max_data_o == $past(max_i));
  a_sum:       assert property (dut.calc_en_q2 && (group_q2 == 0) == (dut.tile_q3 == 0 && dut.count_q3 < M) |->
                                dut.exp_sum_d == short_sum);
  // The largest value counts in full, so the sum is at least 256 and the quotient has 8 bits.
  a_max_counts: assert property (calc_q[1] |=> |no_shift || (group_q2 != 0 && dut.shift_sum_q == 0));
  a_sum_min:   assert property (calc_q[2] && (|no_shift || (group_q2 != 0 && dut.shift_sum_q == 0)) |-> dut.exp_sum_d >= 256);
  a_sum_max:   assert property (calc_q[2] |-> sum <= 256 * N * (32'(group_q2) + 1));
  a_sum_fits:  assert property (calc_q[2] |-> sum < 2**SoftmaxAccDataWidth);
  // Stage 3: the sum goes to its buffer, or for the last group of a row to the divider.
  wire dividers_ok = dut.div_write_q < NumDiv; // the index of the next divider
  a_dividers: assert property (dividers_ok);
  a_store: assert property (dut.calc_en_q3 && dividers_ok |-> dut.exp_sum_q == $past(dut.exp_sum_d) && dut.push_to_fifo != write_acc_en_o);
  a_stored_sum: assert property (write_acc_en_o && dividers_ok |-> write_acc_data_o == dut.exp_sum_q);
  a_divided_sum: assert property (dut.push_to_fifo |-> dut.data_to_fifo == dut.exp_sum_q);
  c_smallest_sum: cover property (calc_q[2] && dut.exp_sum_d == 256);
endmodule

// ---------------------------------------------------------------------------------------------
// The controller and the complete softmax, connected as in ita.sv, for one attention head.
module fv_softmax import ita_package::*; #(
  parameter bit USE_LEMMAS = 0,
  parameter int TILES_S = 1,
  parameter bit STALLS  = 1,
  parameter bit ONE_VALUE = 0 // only the first value of each group is arbitrary, which is easier
) (
  input logic clk_i, input logic rst_ni, input logic start, input logic valid,
  input requant_oup_t requant_oup, input inp_t inp_raw,
  input logic [$clog2(M)-1:0] watched // constant, any row of the attention matrix
);
  ctrl_t ctrl_i;
  always_comb begin
    ctrl_i = '0;
    ctrl_i.start = start; ctrl_i.layer = SingleAttention;
    ctrl_i.tile_s = TILES_S; ctrl_i.tile_p = 1; ctrl_i.tile_e = 1; ctrl_i.tile_f = 1;
  end
  step_e step;
  step_e [6:1] step_q;
  logic calc_en, last_inner_tile, softmax_done, pop_softmax_fifo;
  logic [6:1] calc_q, last_q;
  counter_t soft_addr_div;
  inp_t inp, inp_stream_soft;
  ita_controller i_controller (
    .clk_i, .rst_ni, .ctrl_i, .inp_valid_i(valid), .inp_ready_o(), .weight_valid_i(valid), .weight_ready_o(),
    .bias_valid_i(valid), .bias_ready_o(), .oup_valid_i(calc_q[6] && last_q[6]), .oup_ready_i(1'b1),
    .pop_softmax_fifo_i(pop_softmax_fifo), .step_o(step), .soft_addr_div_i(soft_addr_div),
    .softmax_done_i(softmax_done), .calc_en_o(calc_en), .first_inner_tile_o(),
    .last_inner_tile_o(last_inner_tile), .busy_o());
  ita_softmax_top i_softmax_top (
    .clk_i, .rst_ni, .ctrl_i, .requant_oup_i(requant_oup), .step_i(step_q[6]), .calc_en_i(calc_q[6] && last_q[6]),
    .inp_i(inp), .calc_stream_soft_en_i(step == AV && calc_en), .soft_addr_div_o(soft_addr_div),
    .softmax_done_o(softmax_done), .pop_softmax_fifo_o(pop_softmax_fifo), .inp_stream_soft_o(inp_stream_soft));
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin calc_q <= '0; last_q <= '0; step_q <= '0; inp <= '0; end
    else begin
      calc_q <= {calc_q[5:1], calc_en}; last_q <= {last_q[5:1], last_inner_tile};
      step_q <= {step_q[5:1], step};
      if (calc_en) inp <= inp_raw;
    end

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_const: assume property (@(posedge clk_i) disable iff (0) $stable(watched));
  if (!STALLS) begin : g_no_stalls
    m_valid: assume property (@(posedge clk_i) valid && start);
  end

  if (ONE_VALUE) begin : g_one_value
    for (genvar i = 1; i < N; i++) begin : lane
      m_value: assume property (@(posedge clk_i) signed'(requant_oup[i]) == -128);
    end
  end

  // Position of the values in the pipeline: which row, and which group of the row.
  localparam int Entries = M * M / N;
  typedef struct packed { logic [$clog2(TILES_S*Entries)-1:0] entry; } pos_t;
  pos_t qk_pos, pos_q1, pos_q2, pos_q3;
  logic [$clog2(Entries)-1:0] av_entry;
  wire qk_calc = calc_q[6] && last_q[6] && step_q[6] == QK;
  wire av_calc = step == AV && calc_en;
  function automatic logic is_watched(pos_t p); return p.entry[$clog2(M)-1:0] == watched; endfunction
  function automatic logic is_first(pos_t p); return p.entry < M; endfunction
  function automatic logic is_last(pos_t p); return p.entry >= TILES_S * Entries - M; endfunction

  // What the pipeline computed for the watched row. fv_softmax_step proves that each group adds the
  // right numbers, if the old maximum and sum are those of the same row.
  requant_t row_max;
  logic [SoftmaxAccDataWidth-1:0] row_sum;
  logic complete, av_calc_q;
  logic [$clog2(M)-1:0] av_row_q;
  wire s1 = i_softmax_top.i_softmax.calc_en_q1, s2 = i_softmax_top.i_softmax.calc_en_q2,
       s3 = i_softmax_top.i_softmax.calc_en_q3;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin
      qk_pos <= '0; pos_q1 <= '0; pos_q2 <= '0; pos_q3 <= '0; av_entry <= '0; row_max <= '0; row_sum <= '0;
      complete <= 0; av_calc_q <= 0; av_row_q <= '0;
    end else begin
      if (qk_calc) qk_pos <= qk_pos == TILES_S * Entries - 1 ? '0 : qk_pos + 1;
      pos_q1 <= qk_pos; pos_q2 <= pos_q1; pos_q3 <= pos_q2;
      if (s2 && is_watched(pos_q2)) row_max <= i_softmax_top.i_softmax.max_q;
      if (s3 && is_watched(pos_q3)) begin
        row_sum  <= i_softmax_top.i_softmax.exp_sum_q;
        complete <= is_last(pos_q3);
      end
      if (av_calc) av_entry <= av_entry + 1;
      av_calc_q <= av_calc;
      av_row_q  <= av_entry[$clog2(M)-1:0];
    end

  a_first_group: assert property (s1 |-> is_first(pos_q1) ==
      (i_softmax_top.i_softmax.tile_q2 == 0 && i_softmax_top.i_softmax.count_q2 < M));
  a_old_max: assert property (s1 && is_watched(pos_q1) && !is_first(pos_q1) |->
      i_softmax_top.read_max_data[0] == row_max);
  a_old_sum: assert property (s2 && is_watched(pos_q2) && !is_first(pos_q2) |->
      i_softmax_top.read_acc_data[0] == row_sum);
  a_to_divider: assert property (s3 |-> i_softmax_top.i_softmax.push_to_fifo == is_last(pos_q3));

  // The model of the divider returns its divisor, the sum of the row (models/serdiv_any_latency.sv).
  wire [SoftmaxAccDataWidth-1:0] quotient = i_softmax_top.read_acc_data[1];
  wire hit = av_calc_q && av_row_q == watched;
  a_row_complete: assert property (hit |-> complete);
  a_row_result:   assert property (hit |-> quotient == row_sum);
  a_max:          assert property (hit |-> i_softmax_top.read_max_data[1] == row_max);
  // The outputs are quotient >> (max - x), of which 8 bits remain.
  for (genvar i = 0; i < M; i++) begin : column
    logic [WI-1:0] distance, expected;
    assign distance = i_softmax_top.read_max_data[1] - inp[i];
    assign expected = quotient >> distance;
    a_output: assert property (hit |-> unsigned'(inp_stream_soft[i]) == expected);
  end
  // The counters of the controller and of the softmax agree on every value in between, so that both
  // know the same values as the last group of a row. `next` is the position that the softmax or
  // the stage before it expects.
  typedef struct packed { counter_t tile, count; } counters_t;
  function automatic counters_t after(counters_t c);
    return c.count == Entries - 1 ? '{tile: c.tile + 1, count: 0} : '{tile: c.tile, count: c.count + 1};
  endfunction
  function automatic logic ends_row(counters_t c);
    return c.tile == TILES_S - 1 && c.count >= Entries - M;
  endfunction
  counters_t now, next;
  counters_t [6:1] on_way;
  logic positions_ok;
  logic [9:1] row_ends; // on their way to the FIFO
  assign now = '{tile: i_controller.tile_q, count: i_controller.count_q};
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) on_way <= '0; else on_way <= {on_way[5:1], now};
  always_comb begin
    positions_ok = 1;
    next = '{tile: i_softmax_top.i_softmax.tile_q1, count: i_softmax_top.i_softmax.count_q1};
    for (int k = 6; k >= 1; k--) begin
      if (step_q[k] != QK) next = '0;
      else if (calc_q[k]) begin
        positions_ok &= last_q[k] && on_way[k] == next;
        next = after(next);
      end
      row_ends[k] = step_q[k] == QK && calc_q[k] && ends_row(on_way[k]);
    end
    case (step)
      Idle: positions_ok &= now.count == 0;
      QK:   positions_ok &= now == next && i_controller.inner_tile_q == 0 && now.count < Entries && now.tile < TILES_S;
      AV:   positions_ok &= now.tile == 0 && i_controller.inner_tile_q < TILES_S && now.count < Entries;
      default: positions_ok = 0;
    endcase
    row_ends[7] = s1 && ends_row({i_softmax_top.i_softmax.tile_q2, i_softmax_top.i_softmax.count_q2});
    row_ends[8] = s2 && ends_row({i_softmax_top.i_softmax.tile_q3, i_softmax_top.i_softmax.count_q3});
    row_ends[9] = s3 && ends_row({i_softmax_top.i_softmax.tile_q4, i_softmax_top.i_softmax.count_q4});
  end
  wire [5:0] rows_waiting = 6'($countones(row_ends)) + 6'(i_softmax_top.i_softmax.i_fifo.status_cnt_q);
  wire rows_ok = 6'(i_controller.ongoing_soft_q) == rows_waiting && rows_waiting <= SoftFifoDepth &&
                 i_softmax_top.i_softmax.div_read_q < NumDiv;
  if (USE_LEMMAS) begin : lemma
    m_positions: assume property (positions_ok);
    m_rows:      assume property (rows_ok);
  end else begin : lemma
    l_positions: assert property (positions_ok);
    l_rows:      assert property (positions_ok && rows_ok);
  end
  a_sum_not_zero: assert property (i_softmax_top.i_softmax.push_to_fifo |-> i_softmax_top.i_softmax.data_to_fifo >= 256);
  a_dividers: assert property (i_softmax_top.i_softmax.div_read_q < NumDiv && i_softmax_top.i_softmax.div_write_q < NumDiv);
  // The accumulation and the division share one write port.
  a_write_port: assert property (!(i_softmax_top.i_softmax.calc_en_q3 && !i_softmax_top.i_softmax.push_to_fifo &&
      |(i_softmax_top.div_valid_oup & i_softmax_top.div_ready_oup)));
  a_done_all_rows: assert property (softmax_done |-> soft_addr_div == M - 1);
  a_quiet: assert property (!av_calc_q |-> inp_stream_soft == '0);
  c_hit:  cover property (hit && row_sum > 300);
  c_done: cover property (softmax_done);
endmodule
