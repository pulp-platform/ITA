// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Combinational and single-register leaf modules of the datapath.

// ---------------------------------------------------------------------------------------------
module fv_relu import ita_package::*; (input logic clk_i, input requant_t data_i);
  requant_t data_o;
  ita_relu dut (.*);
  default clocking @(posedge clk_i); endclocking

  a_positive:     assert property (data_i > 0  |-> data_o == data_i);
  a_not_positive: assert property (data_i <= 0 |-> data_o == 0);
  a_never_negative: assert property (data_o >= 0);
endmodule

// ---------------------------------------------------------------------------------------------
module fv_max_finder import ita_package::*; (
  input logic clk_i, input logic rst_ni, input requant_oup_t x_i, input requant_t prev_max_i
);
  requant_t max_o, max_diff_o;
  ita_max_finder dut (.*);
  default clocking @(posedge clk_i); endclocking

  logic [N-1:0] is_max;
  for (genvar i = 0; i < N; i++) begin : lane
    assign is_max[i] = max_o == x_i[i];
    a_upper_bound: assert property (max_o >= x_i[i]);
  end
  a_not_below_prev: assert property (max_o >= prev_max_i);
  a_is_an_input:    assert property (max_o == prev_max_i || |is_max);
  // The difference needs 8 bits without a sign.
  a_diff: assert property (int'(unsigned'(max_diff_o)) == int'(max_o) - int'(prev_max_i));
  c_new_max:  cover property (max_o != prev_max_i);
  c_keep_max: cover property (max_o == prev_max_i && !(|is_max));
endmodule

// ---------------------------------------------------------------------------------------------
module fv_inp2_mux import ita_package::*; (
  input logic clk_i, input logic rst_ni, input logic calc_en_i, input weight_t weight_i
);
  weight_t inp2_o;
  ita_inp2_mux dut (.*);
  default clocking @(posedge clk_i); endclocking
  a_pass:  assert property (calc_en_i  |-> inp2_o == weight_i);
  a_quiet: assert property (!calc_en_i |-> inp2_o == '0);
endmodule

// ---------------------------------------------------------------------------------------------
module fv_input_sampler import ita_package::*; (
  input logic clk_i, input logic rst_ni, input logic valid_i, input logic ready_i,
  input inp_t inp_i, input bias_t inp_bias_i
);
  inp_t  inp_o;
  bias_t inp_bias_o;
  ita_input_sampler dut (.*);
  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);

  a_reset: assert property (@(posedge clk_i) disable iff (0)
      !rst_ni |-> inp_o == '0 && inp_bias_o == '0);
  a_sample_inp:  assert property (valid_i && ready_i |=> inp_o == $past(inp_i));
  a_sample_bias: assert property (valid_i && ready_i |=> inp_bias_o == $past(inp_bias_i));
  a_hold_inp:    assert property (!(valid_i && ready_i) |=> $stable(inp_o));
  a_hold_bias:   assert property (!(valid_i && ready_i) |=> $stable(inp_bias_o));
endmodule

// ---------------------------------------------------------------------------------------------
module fv_output_controller import ita_package::*; (
  input logic clk_i, input logic rst_ni, input logic fifo_empty_i, input fifo_data_t data_from_fifo_i,
  input logic ready_i
);
  logic pop_from_fifo_o, valid_o;
  ita_output_controller dut (.*);
  default clocking @(posedge clk_i); endclocking
  a_valid:       assert property (valid_o == !fifo_empty_i);
  a_pop:         assert property (pop_from_fifo_o == (valid_o && ready_i));
  a_no_underrun: assert property (fifo_empty_i |-> !pop_from_fifo_o);
endmodule

// ---------------------------------------------------------------------------------------------
module fv_requantization_controller import ita_package::*; (
  input logic clk_i, input step_e requantizer_step_i, input ctrl_t ctrl_i
);
  requant_const_t requant_mult_o, requant_shift_o, activation_requant_mult_o, activation_requant_shift_o;
  requant_t       requant_add_o, activation_requant_add_o;
  requant_mode_e  requant_mode_o, activation_requant_mode_o;
  ita_requatization_controller dut (.*);
  default clocking @(posedge clk_i); endclocking

  // Each of the eight steps with weights has constants of its own.
  for (genvar s = Q; s <= F2; s++) begin : step
    a_mult:  assert property (requantizer_step_i == step_e'(s) |-> requant_mult_o  == ctrl_i.eps_mult[s-1]);
    a_shift: assert property (requantizer_step_i == step_e'(s) |-> requant_shift_o == ctrl_i.right_shift[s-1]);
    a_add:   assert property (requantizer_step_i == step_e'(s) |-> requant_add_o   == ctrl_i.add[s-1]);
  end
  // A linear layer uses the first set.
  a_matmul: assert property (requantizer_step_i == MatMul |->
      requant_mult_o == ctrl_i.eps_mult[0] && requant_shift_o == ctrl_i.right_shift[0] &&
      requant_add_o == ctrl_i.add[0]);
  a_activation: assert property (activation_requant_mult_o == ctrl_i.activation_requant_mult &&
      activation_requant_shift_o == ctrl_i.activation_requant_shift &&
      activation_requant_add_o == ctrl_i.activation_requant_add);
  a_signed: assert property (requant_mode_o == Signed && activation_requant_mode_o == Signed);
endmodule

// ---------------------------------------------------------------------------------------------
// Dot product at full length. Each stage adds the product of its own two operands, exactly and
// without an overflow. By induction over the stages, the output is the exact sum of all products.
module fv_dotp import ita_package::*; (
  input logic clk_i, input logic signed [(WI+1)*M-1:0] inp1_i, input logic signed [WI*M-1:0] inp2_i
);
  localparam int WS = WI + 1;
  logic signed [WO-1:0] oup_o;
  ita_dotp #(.M(M), .WI(WI), .WO(WO)) dut (.*);
  default clocking @(posedge clk_i); endclocking

  a_first: assert property (dut.int_dotp[0] == signed'(dut.inp1_i[0 +: WS]) * signed'(dut.inp2_i[0 +: WI]));
  for (genvar i = 1; i < M; i++) begin : stage
    a_adds: assert property (dut.int_dotp[i] ==
        dut.int_dotp[i-1] + signed'(dut.inp1_i[WS*i +: WS]) * signed'(dut.inp2_i[WI*i +: WI]));
  end
  a_output: assert property (oup_o == dut.int_dotp[M-1]);
endmodule

// One stage at an arbitrary position: if the sum so far is within its bound, the new one is within
// the next bound, which 26 bits can hold.
module fv_dotp_step import ita_package::*; (
  input logic clk_i, input logic signed [WO-1:0] prev_i, input logic signed [WI:0] a_i,
  input logic signed [WI-1:0] b_i, input logic [$clog2(M)-1:0] pos_i
);
  localparam int MaxProduct = 255 * 128;
  logic signed [WO-1:0] product;
  ita_dotp #(.M(1), .WI(WI), .WO(WO)) dut (.inp1_i(a_i), .inp2_i(b_i), .oup_o(product));
  default clocking @(posedge clk_i); endclocking
  m_operand: assume property (a_i >= -128 && a_i <= 255); // what ita_sumdotp can produce

  int prev, bound;
  assign prev  = int'(prev_i);
  assign bound = int'(pos_i) * MaxProduct;
  a_product_bound: assert property (int'(product) <= MaxProduct && int'(product) >= -MaxProduct);
  a_fits: assert property (prev <= bound && prev >= -bound |->
      prev + int'(product) < 2**(WO-1) && prev + int'(product) >= -(2**(WO-1)));
endmodule

// Lanes of the adder tree, with arbitrary dot products (models/dotp_any_result.sv).
module fv_sumdotp import ita_package::*; (
  input logic clk_i, input logic sign_mode_i,
  input logic signed [N-1:0][M-1:0][WI-1:0] inp1_i, input logic signed [N-1:0][M-1:0][WI-1:0] inp2_i
);
  logic signed [N-1:0][WO-1:0] oup_o;
  ita_sumdotp dut (.*);
  default clocking @(posedge clk_i); endclocking

  for (genvar i = 0; i < N; i++) begin : lane
    logic [M-1:0][WI:0] operand;
    for (genvar j = 0; j < M; j++) begin : element
      // Softmax outputs have no sign, all other inputs do.
      assign operand[j] = {sign_mode_i & inp1_i[i][j][WI-1], inp1_i[i][j]};
    end
    a_input:  assert property (dut.calculate_dotp[i].i_dotp.inp1_i == operand);
    a_weight: assert property (dut.calculate_dotp[i].i_dotp.inp2_i == inp2_i[i]);
    a_output: assert property (oup_o[i] == dut.calculate_dotp[i].i_dotp.oup_o);
  end
endmodule
