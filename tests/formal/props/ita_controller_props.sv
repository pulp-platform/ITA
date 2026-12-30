// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

`include "fv.svh"

// Main state machine: order of the steps, tile counters, flow control.
module ita_controller_props import ita_package::*; #(
  parameter bit USE_LEMMAS = 0,
  // The testbench and the HWPE wrapper offer input and bias together. The ports allow otherwise.
  parameter bit JOINT_BIAS = 1,
  // Largest number of tiles per dimension. The HWPE registers have 4 bits for each.
  parameter int MAX_TILES  = 15,
  parameter int LAYER      = -1, // only this layer
  parameter bit DIRECTED   = 0   // no stalls, to reach the end of a layer in few cycles
) (
  input logic clk_i, input logic rst_ni, input ctrl_t ctrl_i, input logic inp_valid_i,
  input logic weight_valid_i, input logic bias_valid_i, input logic oup_valid_i, input logic oup_ready_i,
  input logic pop_softmax_fifo_i, input counter_t soft_addr_div_i, input logic softmax_done_i,
  input logic inp_ready_o, weight_ready_o, bias_ready_o, calc_en_o, first_inner_tile_o, last_inner_tile_o, busy_o,
  input step_e step_o
);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  localparam int Entries = M * M / N; // handshakes per tile

  // -------------------------------------------------------------------------------------------
  // Environment
  // -------------------------------------------------------------------------------------------
  typedef struct packed { layer_e layer; tile_t s, e, p, f; } shape_t;
  shape_t shape;
  int results, rows;
  assign shape = {ctrl_i.layer, ctrl_i.tile_s, ctrl_i.tile_e, ctrl_i.tile_p, ctrl_i.tile_f};
  `EXPECT(e_tiles, shape.s inside {[1:MAX_TILES]} && shape.e inside {[1:MAX_TILES]} &&
                   shape.p inside {[1:MAX_TILES]} && shape.f inside {[1:MAX_TILES]})
  `EXPECT(e_shape_stable, step_o != Idle |-> $stable(shape))
  if (JOINT_BIAS) begin : g_joint
    `EXPECT(e_bias, bias_valid_i == inp_valid_i)
  end
  if (LAYER >= 0) begin : g_layer
    m_layer: assume property (shape.layer == layer_e'(LAYER));
  end

  if (DIRECTED) begin : g_directed
    m_inputs:   assume property (ctrl_i.start && inp_valid_i && weight_valid_i && bias_valid_i);
    m_quotient: assume property (soft_addr_div_i == '1 && softmax_done_i);
    m_consumer: assume property (oup_ready_i && oup_valid_i == (results > 0) && pop_softmax_fifo_i == (rows > 0));
  end

  // Results on their way to the output, and rows on their way to the dividers. The environment
  // gives back only what it has received.
  logic calc_row;
  assign calc_row = calc_en_o && step_o == QK && last_inner_tile_o &&
                    ita_controller.tile_q == shape.s - 1 && ita_controller.count_q >= Entries - M;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin results <= 0; rows <= 0; end
    else begin
      results <= results + (calc_en_o && last_inner_tile_o) - (oup_valid_i && oup_ready_i);
      rows    <= rows + calc_row - pop_softmax_fifo_i;
    end
  `EXPECT(e_output, oup_valid_i |-> results > 0)
  `EXPECT(e_rows, pop_softmax_fifo_i |-> rows > 0)

  // -------------------------------------------------------------------------------------------
  // Specification of the loops
  // -------------------------------------------------------------------------------------------
  function automatic tile_t inner_tiles(step_e step);
    case (step)
      Q, K, V, F1, MatMul: return shape.e;
      QK, OW:              return shape.p;
      AV:                  return shape.s;
      F2:                  return shape.f;
      default:             return 0;
    endcase
  endfunction
  function automatic logic [7:0] outer_tiles(step_e step);
    case (step)
      Q, K, V, MatMul: return 8'(shape.s) * 8'(shape.p);
      QK:              return 8'(shape.s);
      AV:              return 8'(shape.p);
      OW, F2:          return 8'(shape.s) * 8'(shape.e);
      F1:              return 8'(shape.s) * 8'(shape.f);
      default:         return 0;
    endcase
  endfunction
  // Rows of attention tiles: QK and AV alternate.
  wire last_row = ita_controller.softmax_tile_q == shape.s - 1;
  function automatic step_e next_step(step_e step);
    case (step)
      Q:  return K;
      K:  return V;
      V:  return QK;
      QK: return AV;
      AV: return !last_row ? QK : shape.layer == Attention ? OW : Idle;
      F1: return F2;
      default: return Idle;
    endcase
  endfunction
  function automatic logic step_in_layer(step_e step);
    case (shape.layer)
      Attention:       return step inside {Q, K, V, QK, AV, OW};
      Feedforward:     return step inside {F1, F2};
      Linear:          return step == MatMul;
      SingleAttention: return step inside {QK, AV};
    endcase
  endfunction

  wire tile_end  = calc_en_o && ita_controller.count_q == Entries - 1;
  wire inner_end = tile_end && ita_controller.inner_tile_q == inner_tiles(step_o) - 1;
  wire step_end  = inner_end && ita_controller.tile_q == outer_tiles(step_o) - 1;

  // -------------------------------------------------------------------------------------------
  // Lemmas about the registers
  // -------------------------------------------------------------------------------------------
  wire range_ok = ita_controller.step_q inside {Idle, Q, K, V, QK, AV, OW, F1, F2, MatMul} &&
      (step_o == Idle ? ita_controller.count_q == 0
                      : ita_controller.count_q < Entries && ita_controller.inner_tile_q < inner_tiles(step_o) &&
                        ita_controller.tile_q < outer_tiles(step_o) && ita_controller.softmax_tile_q < shape.s &&
                        step_in_layer(step_o) &&
                        (step_o inside {QK, AV} || ita_controller.softmax_tile_q == 0));
  wire credits_ok = ita_controller.ongoing_q == results && ita_controller.ongoing_soft_q == rows &&
      results >= 0 && results <= FifoDepth && rows >= 0 && rows <= SoftFifoDepth;
  if (USE_LEMMAS) begin : lemma
    m_range:   assume property (@(posedge clk_i) range_ok);
    m_credits: assume property (@(posedge clk_i) credits_ok);
  end else begin : lemma
    l_range:   assert property (range_ok);
    l_credits: assert property (credits_ok);
  end

  // -------------------------------------------------------------------------------------------
  // Steps
  // -------------------------------------------------------------------------------------------
  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> step_o == Idle && !busy_o && !calc_en_o);
  a_start: assert property (step_o == Idle && ctrl_i.start |=> step_o ==
      ($past(shape.layer) == Attention ? Q : $past(shape.layer) == Feedforward ? F1 :
       $past(shape.layer) == Linear ? MatMul : QK));
  a_wait_for_start: assert property (step_o == Idle && !ctrl_i.start |=> step_o == Idle);
  a_step_in_layer:  assert property (step_o != Idle |-> step_in_layer(step_o));
  a_step_order:     assert property (step_end |=> step_o == $past(next_step(step_o)));
  a_step_holds:     assert property (step_o != Idle && !step_end |=> $stable(step_o));
  a_start_ignored:  assert property (step_o != Idle && ctrl_i.start && !step_end |=> $stable(step_o));

  // -------------------------------------------------------------------------------------------
  // Counters
  // -------------------------------------------------------------------------------------------
  a_count:      assert property (calc_en_o |=> ita_controller.count_q == ($past(tile_end) ? 0 : $past(ita_controller.count_q) + 1));
  a_count_hold: assert property (!calc_en_o |=> $stable(ita_controller.count_q));
  a_inner:      assert property (tile_end |=>
      ita_controller.inner_tile_q == ($past(inner_end) ? 0 : $past(ita_controller.inner_tile_q) + 1));
  a_inner_hold: assert property (step_o != Idle && !tile_end |=> $stable(ita_controller.inner_tile_q));
  a_outer:      assert property (inner_end |=> ita_controller.tile_q == ($past(step_end) ? 0 : $past(ita_controller.tile_q) + 1));
  a_outer_hold: assert property (step_o != Idle && !inner_end |=> $stable(ita_controller.tile_q));

  a_first_tile: assert property (first_inner_tile_o == (ita_controller.inner_tile_q == 0));
  a_last_tile:  assert property (last_inner_tile_o ==
                                 (step_o != Idle && ita_controller.inner_tile_q == inner_tiles(step_o) - 1));
  a_only_tile:  assert property (step_o != Idle && inner_tiles(step_o) == 1 |->
                                 first_inner_tile_o && last_inner_tile_o);

  // -------------------------------------------------------------------------------------------
  // Handshakes
  // -------------------------------------------------------------------------------------------
  a_idle_quiet: assert property (step_o == Idle |-> !inp_ready_o && !weight_ready_o && !bias_ready_o && !calc_en_o);
  a_calc_needs_all: assert property (calc_en_o |-> inp_valid_i && weight_valid_i && bias_valid_i &&
                                     inp_ready_o && weight_ready_o && bias_ready_o);
  // Whatever is accepted is used. Otherwise data gets lost.
  a_input_used:  assert property (inp_valid_i && inp_ready_o |-> calc_en_o);
  a_weight_used: assert property (weight_valid_i && weight_ready_o |-> calc_en_o);
  a_bias_used:   assert property (bias_valid_i && bias_ready_o |-> calc_en_o);

  // -------------------------------------------------------------------------------------------
  // Flow control
  // -------------------------------------------------------------------------------------------
  a_output_credits:  assert property (results <= FifoDepth);
  a_softmax_credits: assert property (rows <= SoftFifoDepth);
  a_stop_output:     assert property (results == FifoDepth |-> !calc_en_o);
  a_stop_softmax:    assert property (rows == SoftFifoDepth |-> !calc_row);
  // The first pass over the attention rows waits for the quotient of each row.
  a_wait_quotient: assert property (step_o == AV && calc_en_o && ita_controller.tile_q == 0 && ita_controller.inner_tile_q == 0 &&
      ita_controller.count_q < M && !ita_controller.softmax_div_done_q |-> ita_controller.count_q < soft_addr_div_i);
  // Nothing else stops the accelerator.
  a_progress: assert property (step_o != Idle && inp_valid_i && weight_valid_i && bias_valid_i &&
      results < FifoDepth && rows < SoftFifoDepth && step_o != AV |-> calc_en_o);
  a_progress_av: assert property (step_o == AV && inp_valid_i && weight_valid_i && bias_valid_i &&
      results < FifoDepth && ita_controller.softmax_div_done_q |-> calc_en_o);

  // -------------------------------------------------------------------------------------------
  // Busy
  // -------------------------------------------------------------------------------------------
  a_busy_in_tile:  assert property (calc_en_o && !tile_end |=> busy_o);
  a_done_per_tile: assert property (tile_end |=> !busy_o);
  a_busy_holds:    assert property (busy_o && step_o != Idle && !tile_end |=> busy_o);
  a_idle_not_busy: assert property (step_o == Idle |=> !busy_o);
  // The code sets busy_d at a start, but the Idle branch below clears it again.
  a_busy_after_start: assert property (step_o == Idle && ctrl_i.start |=> busy_o);

  // -------------------------------------------------------------------------------------------
  // Reachability
  // -------------------------------------------------------------------------------------------
  c_attention:        cover property (step_o == OW && step_end);
  c_feedforward:      cover property (step_o == F2 && step_end);
  c_linear:           cover property (step_o == MatMul && step_end);
  c_single_attention: cover property (step_o == AV && step_end && shape.layer == SingleAttention);
  c_two_rows:         cover property (step_o == AV && step_end && !last_row);
  c_output_full:      cover property (results == FifoDepth);
  c_softmax_full:     cover property (rows == SoftFifoDepth);
endmodule

`ifndef PARAMS_ita_controller
  `define PARAMS_ita_controller
`endif
bind ita_controller ita_controller_props #(`PARAMS_ita_controller) props (.*);
