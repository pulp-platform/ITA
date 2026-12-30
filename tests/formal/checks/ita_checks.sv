// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// The complete accelerator.

// ---------------------------------------------------------------------------------------------
// Flow control with arbitrary results of the adder tree (models/sumdotp_any_result.sv).
module fv_ita import ita_package::*; #(
  parameter bit USE_LEMMAS = 0,
  parameter bit JOINT_BIAS = 1,
  parameter int MAX_TILES  = 2,
  parameter bit DIRECTED   = 0 // no idle inputs, a consumer that stops, for the covers
) (
  input logic clk_i, input logic rst_ni, input ctrl_t ctrl_i, input logic inp_valid_i, input logic inp_weight_valid_i,
  input logic inp_bias_valid_i, input logic ready_i, input inp_t inp_i, input inp_weight_t inp_weight_i,
  input bias_t inp_bias_i
);
  logic inp_ready_o, inp_weight_ready_o, inp_bias_ready_o, valid_o, busy_o;
  requant_oup_t oup_o;
  ita dut (.*);

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  // One configuration at a time, as in the testbenches.
  typedef struct packed { layer_e layer; tile_t s, e, p, f; } shape_t;
  shape_t shape;
  assign shape = {ctrl_i.layer, ctrl_i.tile_s, ctrl_i.tile_e, ctrl_i.tile_p, ctrl_i.tile_f};
  m_tiles: assume property (shape.s inside {[1:MAX_TILES]} && shape.e inside {[1:MAX_TILES]} &&
                            shape.p inside {[1:MAX_TILES]} && shape.f inside {[1:MAX_TILES]});
  m_stable: assume property (dut.step != Idle |-> $stable(shape));
  if (JOINT_BIAS) begin : g_joint
    m_bias: assume property (inp_bias_valid_i == inp_valid_i);
  end
  if (DIRECTED) begin : g_directed
    m_inputs: assume property (inp_valid_i && inp_weight_valid_i && ctrl_i.start && shape.layer == Linear &&
                               shape.e == 1);
  end

  // Results in the pipeline and in the output FIFO.
  logic [10:1] calc, last;
  assign calc = {dut.calc_en_q10, dut.calc_en_q9, dut.calc_en_q8, dut.calc_en_q7, dut.calc_en_q6,
                 dut.calc_en_q5, dut.calc_en_q4, dut.calc_en_q3, dut.calc_en_q2, dut.calc_en_q1};
  assign last = {dut.last_inner_tile_q10, dut.last_inner_tile_q9, dut.last_inner_tile_q8,
                 dut.last_inner_tile_q7, dut.last_inner_tile_q6, dut.last_inner_tile_q5,
                 dut.last_inner_tile_q4, dut.last_inner_tile_q3, dut.last_inner_tile_q2, dut.last_inner_tile_q1};
  wire [5:0] in_flight = 6'($countones(calc & last)) + 6'(dut.i_fifo.status_cnt_q);
  wire credits_ok = 6'(dut.i_controller.ongoing_q) == in_flight && in_flight <= FifoDepth &&
      dut.i_fifo.read_pointer_q < FifoDepth && dut.i_fifo.write_pointer_q < FifoDepth &&
      (32'(dut.i_fifo.read_pointer_q) + 32'(dut.i_fifo.status_cnt_q)) % FifoDepth == dut.i_fifo.write_pointer_q;
  if (USE_LEMMAS) begin : lemma
    m_credits: assume property (@(posedge clk_i) credits_ok);
  end else begin : lemma
    l_credits: assert property (credits_ok);
  end
  // The FIFO also has assertions of its own: dut.i_fifo.full_write and dut.i_fifo.empty_read.
  a_no_drop:        assert property (dut.push_to_fifo |-> !dut.fifo_full);
  a_valid_stays:    assert property (valid_o && !ready_i |=> valid_o);
  a_output_stays:   assert property (valid_o && !ready_i |=> $stable(oup_o));
  a_output_quiet:   assert property (!valid_o |-> oup_o == '0);
  a_latency:        assert property (calc[1] && last[1] |-> ##10 valid_o);
  a_only_last_tile: assert property (dut.push_to_fifo == (calc[10] && last[10]));
  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> !valid_o && !busy_o && !inp_ready_o);
  a_weight_ready_independent: assert property (inp_weight_ready_o && !inp_weight_valid_i |=> inp_weight_ready_o);
  a_used: assert property (inp_valid_i && inp_ready_o |-> dut.calc_en);

  // The activation that counts for a result is the one just before its input was accepted.
  a_activation: assert property (1 |-> ##11 dut.i_activation.activation_q4 == $past(ctrl_i.activation, 11));
  // Without an activation, results reach the output FIFO unchanged.
  a_identity: assert property (dut.push_to_fifo && dut.i_activation.activation_q4 == Identity |->
      dut.data_to_fifo == $past(dut.requant_oup, 4));

  c_output:     cover property (valid_o && ready_i);
  c_fifo_full:  cover property (dut.fifo_full);
  // The last results are still in the pipeline when the accelerator stops being busy.
  c_idle_with_results: cover property (dut.step == Idle && !busy_o && !valid_o && calc[5] && last[5]);
endmodule

// ---------------------------------------------------------------------------------------------
// The first result of a linear layer with one tile, from the weights to the output:
//   requantize(sum_j input[j] * weight[lane][j] + bias[lane])
// One input is 1, the others are 0, and the multiplier of the requantizer is 1. This checks the way
// of every weight and bias to its lane; the arithmetic is proven in fv_dotp and fv_requantizer.
module fv_ita_linear import ita_package::*; #(
  parameter int ONE = 0 // position of the input that is 1
) (
  input logic clk_i, input ctrl_t ctrl, input inp_weight_t inp_weight_i, input bias_t inp_bias_i
);
  logic rst_ni = 0;
  always_ff @(posedge clk_i) rst_ni <= 1;
  ctrl_t ctrl_i;
  always_comb begin
    ctrl_i = ctrl;
    ctrl_i.start = 1; ctrl_i.layer = Linear; ctrl_i.activation = Identity;
    ctrl_i.tile_s = 1; ctrl_i.tile_e = 1; ctrl_i.tile_p = 1; ctrl_i.tile_f = 1;
    ctrl_i.eps_mult = {N_REQUANT_CONSTS{8'd1}};
  end
  inp_t inp_i;
  for (genvar j = 0; j < M; j++) begin : element
    assign inp_i[j] = j == ONE ? 8'd1 : 8'd0;
  end
  logic inp_ready_o, inp_weight_ready_o, inp_bias_ready_o, valid_o, busy_o, ready_i;
  requant_oup_t oup_o;
  ita dut (.inp_valid_i(1'b1), .inp_weight_valid_i(1'b1), .inp_bias_valid_i(1'b1), .*);
  assign ready_i = 1;

  default clocking @(posedge clk_i); endclocking
  m_const: assume property ($stable(ctrl));
  m_shift: assume property (ctrl.right_shift[0] <= 35);

  logic [$clog2(N_WRITE_EN)-1:0] beat = 0;
  logic loaded = 0, taken = 0, seen = 0;
  logic signed [N-1:0][M-1:0][WI-1:0] weight;
  bias_t bias;
  always_ff @(posedge clk_i) if (rst_ni) begin
    if (inp_weight_ready_o && !loaded) begin
      for (int b = 0; b < N*M/N_WRITE_EN; b++)
        weight[(int'(beat) * N*M/N_WRITE_EN + b) / M][(int'(beat) * N*M/N_WRITE_EN + b) % M] <= inp_weight_i[b];
      beat <= beat + 1;
      if (beat == N_WRITE_EN - 1) loaded <= 1;
    end
    if (inp_ready_o && !taken) begin taken <= 1; bias <= inp_bias_i; end
    if (valid_o) seen <= 1;
  end
  for (genvar i = 0; i < N; i++) begin : lane
    logic signed [27:0] sum;
    logic signed [35:0] r;
    requant_t expected;
    always_comb begin
      sum = 28'(signed'(bias[i])) + 28'(signed'(weight[i][ONE]));
      r = sum;
      if (ctrl.right_shift[0] != 0) r = (r + (36'sd1 <<< (ctrl.right_shift[0] - 1))) >>> ctrl.right_shift[0];
      r += 36'(signed'(ctrl.add[0]));
      expected = r > 127 ? 8'sd127 : r < -128 ? -8'sd128 : r[7:0];
    end
    a_first_result: assert property (valid_o && !seen |-> signed'(oup_o[i]) == expected);
  end
  c_first_result: cover property (valid_o && !seen);
endmodule
