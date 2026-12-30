// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Stream adapters of the HWPE wrapper. Every adapter must deliver all data in order, and obey the
// HWPE-Stream rules: valid and data stay until they are accepted.

// Rules for one stream, as assumptions about an input or as assertions about an output.
module fv_stream_rules #(parameter int WIDTH = 8, parameter bit ASSUME = 0) (
  input logic clk_i, input logic rst_ni, input logic valid, input logic ready, input logic [WIDTH-1:0] data
);
  if (ASSUME) begin : g
    m_stable: assume property (@(posedge clk_i) disable iff (!rst_ni)
        valid && !ready |=> valid && $stable(data));
  end else begin : g
    a_valid_stays: assert property (@(posedge clk_i) disable iff (!rst_ni) valid && !ready |=> valid);
    a_data_stays:  assert property (@(posedge clk_i) disable iff (!rst_ni) valid && !ready |=> $stable(data));
  end
endmodule

// ---------------------------------------------------------------------------------------------
// Input buffer: splits a word of the memory into RATIO parts, lowest first.
module fv_input_buffer #(parameter int OUT_W = 8, parameter int RATIO = 2) (
  input logic clk_i, input logic rst_ni, input logic in_valid, input logic [OUT_W*RATIO-1:0] in_data,
  input logic [OUT_W*RATIO/8-1:0] in_strb, input logic out_ready,
  input logic [4:0] watched // constant, any output part
);
  localparam int IN_W = OUT_W * RATIO;
  hwpe_stream_intf_stream #(.DATA_WIDTH(IN_W))  in  (.clk(clk_i));
  hwpe_stream_intf_stream #(.DATA_WIDTH(OUT_W)) out (.clk(clk_i));
  assign in.valid = in_valid; assign in.data = in_data; assign in.strb = in_strb;
  assign out.ready = out_ready;
  ita_hwpe_input_buffer #(.INPUT_DATA_WIDTH(IN_W), .OUTPUT_DATA_WIDTH(OUT_W)) dut (
      .clk_i, .rst_ni, .data_i(in.sink), .data_o(out.source));
  fv_stream_rules #(.WIDTH(IN_W + IN_W/8), .ASSUME(1)) in_rules (
      .clk_i, .rst_ni, .valid(in.valid), .ready(in.ready), .data({in.data, in.strb}));
  fv_stream_rules #(.WIDTH(OUT_W + OUT_W/8)) out_rules (
      .clk_i, .rst_ni, .valid(out.valid), .ready(out.ready), .data({out.data, out.strb}));

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_const: assume property (@(posedge clk_i) disable iff (0) $stable(watched));
  int pushed, popped; // in parts
  logic [OUT_W-1:0] data; logic [OUT_W/8-1:0] strb;
  localparam int LogRatio = $clog2(RATIO);
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin pushed <= 0; popped <= 0; data <= 0; strb <= 0; end
    else begin
      if (in.valid && in.ready) begin
        pushed <= pushed + RATIO;
        if (pushed / RATIO == int'(watched) / RATIO) begin
          data <= in.data[watched[LogRatio-1:0]*OUT_W +: OUT_W];
          strb <= in.strb[watched[LogRatio-1:0]*OUT_W/8 +: OUT_W/8];
        end
      end
      if (out.valid && out.ready) popped <= popped + 1;
    end
  a_order:    assert property (out.valid && popped == watched |-> out.data == data && out.strb == strb);
  a_no_extra: assert property (out.valid |-> popped < pushed);
  a_no_loss:  assert property (popped < pushed |-> out.valid);
  a_capacity: assert property (pushed - popped <= 8 * RATIO);
  c_order: cover property (out.valid && out.ready && popped == watched && watched == RATIO + 1);
endmodule

// ---------------------------------------------------------------------------------------------
// Output buffer: joins two results into a word of the memory, the first one in the lower half.
module fv_output_buffer #(parameter int IN_W = 8) (
  input logic clk_i, input logic rst_ni, input logic in_valid, input logic [IN_W-1:0] in_data,
  input logic [IN_W/8-1:0] in_strb, input logic out_ready,
  input logic [4:0] watched // constant, any input
);
  localparam int OUT_W = 2 * IN_W;
  hwpe_stream_intf_stream #(.DATA_WIDTH(IN_W))  in  (.clk(clk_i));
  hwpe_stream_intf_stream #(.DATA_WIDTH(OUT_W)) out (.clk(clk_i));
  assign in.valid = in_valid; assign in.data = in_data; assign in.strb = in_strb;
  assign out.ready = out_ready;
  ita_hwpe_output_buffer #(.INPUT_DATA_WIDTH(IN_W), .OUTPUT_DATA_WIDTH(OUT_W)) dut (
      .clk_i, .rst_ni, .data_i(in.sink), .data_o(out.source));
  fv_stream_rules #(.WIDTH(IN_W + IN_W/8), .ASSUME(1)) in_rules (
      .clk_i, .rst_ni, .valid(in.valid), .ready(in.ready), .data({in.data, in.strb}));
  fv_stream_rules #(.WIDTH(OUT_W + OUT_W/8)) out_rules (
      .clk_i, .rst_ni, .valid(out.valid), .ready(out.ready), .data({out.data, out.strb}));

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_const: assume property (@(posedge clk_i) disable iff (0) $stable(watched));
  int pushed, popped; // in inputs
  logic [IN_W-1:0] data; logic [IN_W/8-1:0] strb;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin pushed <= 0; popped <= 0; data <= 0; strb <= 0; end
    else begin
      if (in.valid && in.ready) begin
        pushed <= pushed + 1;
        if (pushed == int'(watched)) begin data <= in.data; strb <= in.strb; end
      end
      if (out.valid && out.ready) popped <= popped + 2;
    end
  a_order: assert property (out.valid && popped / 2 == int'(watched) / 2 |->
      out.data[watched[0]*IN_W +: IN_W] == data && out.strb[watched[0]*IN_W/8 +: IN_W/8] == strb);
  a_no_extra: assert property (out.valid |-> popped + 1 < pushed);
  a_no_loss:  assert property (popped + 1 < pushed |-> out.valid);
  c_order: cover property (out.valid && out.ready && popped / 2 == int'(watched) / 2 && watched == 3);
endmodule

// ---------------------------------------------------------------------------------------------
// Fence between the two streams of input and bias and the controller of the accelerator, which
// takes both or none. Every input and every bias must be used exactly once, in order.
module fv_input_bias_fence import ita_package::*; #(
  parameter int W = 8,
  parameter bit WEIGHTS_FIRST = 0 // the weights are there before the first input
) (
  input logic clk_i, input logic rst_ni, input logic bias_disable, input logic inp_valid, input logic [W-1:0] inp_data,
  input logic bias_valid, input logic [W-1:0] bias_data, input logic weight_valid
);
  hwpe_stream_intf_stream #(.DATA_WIDTH(W)) inp    (.clk(clk_i));
  hwpe_stream_intf_stream #(.DATA_WIDTH(W)) bias   (.clk(clk_i));
  hwpe_stream_intf_stream #(.DATA_WIDTH(W)) inp_f  (.clk(clk_i));
  hwpe_stream_intf_stream #(.DATA_WIDTH(W)) bias_f (.clk(clk_i));
  assign inp.valid = inp_valid;   assign inp.data = inp_data;   assign inp.strb = '1;
  assign bias.valid = bias_valid; assign bias.data = bias_data; assign bias.strb = '1;
  ita_hwpe_input_bias_fence #(.ITA_INPUT_DW(W), .ITA_BIAS_DW(W)) dut (
      .clk_i, .rst_ni, .clear_i(1'b0), .test_mode_i(1'b0), .bias_disable_i(bias_disable),
      .input_i(inp.sink), .bias_i(bias.sink), .input_o(inp_f.source), .bias_o(bias_f.source));
  fv_stream_rules #(.WIDTH(W), .ASSUME(1)) inp_rules (.clk_i, .rst_ni, .valid(inp.valid), .ready(inp.ready), .data(inp.data));
  fv_stream_rules #(.WIDTH(W), .ASSUME(1)) bias_rules (.clk_i, .rst_ni, .valid(bias.valid), .ready(bias.ready), .data(bias.data));
  fv_stream_rules #(.WIDTH(W)) inp_f_rules  (.clk_i, .rst_ni, .valid(inp_f.valid), .ready(inp_f.ready), .data(inp_f.data));
  fv_stream_rules #(.WIDTH(W)) bias_f_rules (.clk_i, .rst_ni, .valid(bias_f.valid), .ready(bias_f.ready), .data(bias_f.data));

  // The accelerator computes one linear layer after the other.
  ctrl_t ctrl;
  logic  weight_ready, delivered, result_valid;
  step_e step;
  always_comb begin
    ctrl = '0; ctrl.start = 1; ctrl.layer = Linear;
    ctrl.tile_s = 1; ctrl.tile_e = 1; ctrl.tile_p = 1; ctrl.tile_f = 1;
  end
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) result_valid <= 0; else result_valid <= delivered;
  ita_controller controller (
      .clk_i, .rst_ni, .ctrl_i(ctrl), .inp_valid_i(inp_f.valid), .inp_ready_o(inp_f.ready),
      .weight_valid_i(weight_valid), .weight_ready_o(weight_ready), .bias_valid_i(bias_f.valid),
      .bias_ready_o(bias_f.ready), .oup_valid_i(result_valid), .oup_ready_i(1'b1), .pop_softmax_fifo_i(1'b0),
      .step_o(step), .soft_addr_div_i('0), .softmax_done_i(1'b0), .calc_en_o(delivered), .first_inner_tile_o(),
      .last_inner_tile_o(), .busy_o());

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_mode:    assume property (@(posedge clk_i) disable iff (0) $stable(bias_disable));
  m_weights: assume property (weight_valid && !weight_ready |=> weight_valid);
  if (WEIGHTS_FIRST) begin : g_first
    m_first: assume property (@(posedge clk_i) disable iff (0) weight_valid && (step == Idle -> !inp_valid && !bias_valid));
  end

  // Beats that a stream has handed over and the accelerator has not used yet: 0 or 1.
  logic [2:0] inp_pending, bias_pending;
  logic [W-1:0] inp_held, bias_held;
  wire inp_taken  = inp.valid && inp.ready;
  wire bias_taken = bias.valid && bias.ready;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin inp_pending <= 0; bias_pending <= 0; inp_held <= 0; bias_held <= 0; end
    else begin
      inp_pending  <= inp_pending + inp_taken - delivered;
      bias_pending <= bias_pending + bias_taken - (delivered && !bias_disable);
      if (inp_taken) inp_held <= inp.data;
      if (bias_taken) bias_held <= bias.data;
    end
  a_together:        assert property (inp_f.valid == bias_f.valid);
  a_inp_data:        assert property (delivered |-> inp_f.data == (inp_pending != 0 ? inp_held : inp.data));
  a_bias_data:       assert property (delivered && !bias_disable |->
                                      bias_f.data == (bias_pending != 0 ? bias_held : bias.data));
  a_inp_used_once:   assert property (delivered |-> inp_pending + inp_taken == 1);
  a_bias_used_once:  assert property (delivered && !bias_disable |-> bias_pending + bias_taken == 1);
  a_inp_not_lost:    assert property (inp_pending <= 1);
  a_zero_bias:       assert property (delivered && bias_disable |-> bias_f.data == '0);
  a_bias_untouched:  assert property (bias_disable |-> !bias.ready);
  c_bias_late:       cover property (inp.valid && !bias.valid && !bias_disable ##2 delivered);
  c_no_bias:         cover property (bias_disable && delivered);
endmodule

// ---------------------------------------------------------------------------------------------
// Bias buffer: two words of the memory give 256 beats of N biases. Without bias_dir, each quarter
// repeats 64 times. With it, bias number k is sent to all lanes, for k = 0..15, in four turns.
module fv_input_bias_buffer import ita_package::*; #(parameter int BEATS = 256) (
  input logic clk_i, input logic rst_ni, input logic bias_dir, input logic in_valid,
  input logic [2*N*(WO-2)-1:0] in_data, input logic out_ready
);
  localparam int OUT_W = N * (WO - 2);
  hwpe_stream_intf_stream #(.DATA_WIDTH(2*OUT_W)) in  (.clk(clk_i));
  hwpe_stream_intf_stream #(.DATA_WIDTH(OUT_W))   out (.clk(clk_i));
  assign in.valid = in_valid; assign in.data = in_data; assign in.strb = '1;
  assign out.ready = out_ready;
  ita_hwpe_input_bias_buffer #(.INPUT_DATA_WIDTH(2*OUT_W), .OUTPUT_DATA_WIDTH(OUT_W)) dut (
      .clk_i, .rst_ni, .bias_dir_i(bias_dir), .data_i(in.sink), .data_o(out.source));
  fv_stream_rules #(.WIDTH(2*OUT_W), .ASSUME(1)) in_rules (.clk_i, .rst_ni, .valid(in.valid), .ready(in.ready), .data(in.data));
  fv_stream_rules #(.WIDTH(OUT_W)) out_rules (.clk_i, .rst_ni, .valid(out.valid), .ready(out.ready), .data(out.data));

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  m_dir: assume property (@(posedge clk_i) disable iff (0) $stable(bias_dir));

  logic [3:0][OUT_W-1:0] stored;
  logic [1:0] words; // accepted for the current set
  logic [7:0] beat;
  wire last = out.valid && out.ready && beat == BEATS - 1;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin words <= 0; beat <= 0; stored <= '0; end
    else begin
      if (in.valid && in.ready) begin words <= words + 1; stored[words[0]*2 +: 2] <= in.data; end
      if (out.valid && out.ready) beat <= beat + 1;
      if (last) words <= 0;
    end
  wire state_ok = words <= 2 && (dut.state_q == dut.Read) == (words == 2) && dut.read_cnt_q == beat &&
      (words != 2 -> beat == 0 && dut.write_cnt_q == words) && (words == 2 -> dut.write_cnt_q == 0);
  l_state: assert property (state_ok);
  bias_t repeated;
  bias_t [3:0] sets;
  assign sets = stored;
  assign repeated = {N{sets[beat[5:4]][beat[3:0]]}};
  a_no_early: assert property (out.valid |-> words == 2);
  a_rows:     assert property (out.valid && !bias_dir |-> out.data == stored[beat[7:6]]);
  a_columns:  assert property (out.valid && bias_dir |-> out.data == repeated);
  a_no_stall: assert property (words == 2 && beat != 0 |-> out.valid);
  a_no_overwrite: assert property (words == 2 |-> !in.ready);
  c_first: cover property (out.valid && out.ready);
endmodule
