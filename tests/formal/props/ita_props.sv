// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Flow control with arbitrary results of the adder tree (models/sumdotp_any_result.sv).
module ita_props import ita_package::*; #(
  parameter bit USE_LEMMAS = 0,
  parameter bit JOINT_BIAS = 1,
  parameter int MAX_TILES  = 2,
  parameter bit DIRECTED   = 0 // no idle inputs, a consumer that stops, for the covers
) (
  input logic clk_i, input logic rst_ni, input ctrl_t ctrl_i, input logic inp_valid_i, input logic inp_weight_valid_i,
  input logic inp_bias_valid_i, input logic ready_i, input inp_t inp_i, input inp_weight_t inp_weight_i,
  input bias_t inp_bias_i, input logic inp_ready_o, inp_weight_ready_o, inp_bias_ready_o, valid_o, busy_o,
  input requant_oup_t oup_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  logic first = 1;
  always_ff @(posedge clk_i) first <= 0;
  m_reset: assume property (@(posedge clk_i) disable iff (0) first |-> !rst_ni);
  // One configuration at a time, as in the testbenches.
  typedef struct packed { layer_e layer; tile_t s, e, p, f; } shape_t;
  shape_t shape;
  assign shape = {ctrl_i.layer, ctrl_i.tile_s, ctrl_i.tile_e, ctrl_i.tile_p, ctrl_i.tile_f};
  m_tiles: assume property (shape.s inside {[1:MAX_TILES]} && shape.e inside {[1:MAX_TILES]} &&
                            shape.p inside {[1:MAX_TILES]} && shape.f inside {[1:MAX_TILES]});
  m_stable: assume property (ita.step != Idle |-> $stable(shape));
  m_legal: assume property (ctrl_i.activation inside {Identity, Gelu, Relu});
  m_shifts: assume property (@(posedge clk_i) disable iff (0) ctrl_i.activation_requant_shift <= 35 &&
                             fv_gelu_pkg::constants_ok(ctrl_i.gelu_b, ctrl_i.gelu_c));
  for (genvar i = 0; i < N_REQUANT_CONSTS; i++) begin : consts
    m_shift: assume property (@(posedge clk_i) disable iff (0) ctrl_i.right_shift[i] <= 35);
  end
  if (JOINT_BIAS) begin : g_joint
    m_bias: assume property (inp_bias_valid_i == inp_valid_i);
  end
  if (DIRECTED) begin : g_directed
    m_inputs: assume property (inp_valid_i && inp_weight_valid_i && ctrl_i.start && shape.layer == Linear &&
                               shape.e == 1);
  end

  // Results in the pipeline and in the output FIFO.
  logic [10:1] calc, last;
  assign calc = {ita.calc_en_q10, ita.calc_en_q9, ita.calc_en_q8, ita.calc_en_q7, ita.calc_en_q6,
                 ita.calc_en_q5, ita.calc_en_q4, ita.calc_en_q3, ita.calc_en_q2, ita.calc_en_q1};
  assign last = {ita.last_inner_tile_q10, ita.last_inner_tile_q9, ita.last_inner_tile_q8,
                 ita.last_inner_tile_q7, ita.last_inner_tile_q6, ita.last_inner_tile_q5,
                 ita.last_inner_tile_q4, ita.last_inner_tile_q3, ita.last_inner_tile_q2, ita.last_inner_tile_q1};
  wire [5:0] in_flight = 6'($countones(calc & last)) + 6'(ita.i_fifo.status_cnt_q);
  wire credits_ok = 6'(ita.i_controller.ongoing_q) == in_flight && in_flight <= FifoDepth &&
      ita.i_fifo.read_pointer_q < FifoDepth && ita.i_fifo.write_pointer_q < FifoDepth &&
      (32'(ita.i_fifo.read_pointer_q) + 32'(ita.i_fifo.status_cnt_q)) % FifoDepth == ita.i_fifo.write_pointer_q;
  if (USE_LEMMAS) begin : lemma
    m_credits: assume property (@(posedge clk_i) credits_ok);
  end else begin : lemma
    l_credits: assert property (credits_ok);
  end
  // The FIFO also has assertions of its own: ita.i_fifo.full_write and ita.i_fifo.empty_read.
  a_no_drop:        assert property (ita.push_to_fifo |-> !ita.fifo_full);
  a_valid_stays:    assert property (valid_o && !ready_i |=> valid_o);
  a_output_stays:   assert property (valid_o && !ready_i |=> $stable(oup_o));
  a_output_quiet:   assert property (!valid_o |-> oup_o == '0);
  a_latency:        assert property (calc[1] && last[1] |-> ##10 valid_o);
  a_only_last_tile: assert property (ita.push_to_fifo == (calc[10] && last[10]));
  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> !valid_o && !busy_o && !inp_ready_o);
  a_weight_ready_independent: assert property (inp_weight_ready_o && !inp_weight_valid_i |=> inp_weight_ready_o);
  a_used: assert property (inp_valid_i && inp_ready_o |-> ita.calc_en);

  // The activation that counts for a result is the one just before its input was accepted.
  a_activation: assert property (1 |-> ##11 ita.i_activation.activation_q4 == $past(ctrl_i.activation, 11));
  // Without an activation, results reach the output FIFO unchanged.
  a_identity: assert property (ita.push_to_fifo && ita.i_activation.activation_q4 == Identity |->
      ita.data_to_fifo == $past(ita.requant_oup, 4));

  c_output:     cover property (valid_o && ready_i);
  c_fifo_full:  cover property (ita.fifo_full);
  // The last results are still in the pipeline when the accelerator stops being busy.
  c_idle_with_results: cover property (ita.step == Idle && !busy_o && !valid_o && calc[5] && last[5]);
endmodule

`ifndef PARAMS_ita
  `define PARAMS_ita
`endif
bind ita ita_props #(`PARAMS_ita) props (.*);
