// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// GELU and the activation unit against the integer model of PyITA (PyITA/gelu.py).
package fv_gelu_pkg;
  import ita_package::*;
  // i_gelu() of PyITA, without its clipping of -128 to -127.
  function automatic int gelu(requant_t q, gelu_const_t b, gelu_const_t c);
    int abs_q, clipped, d, l;
    abs_q   = q < 0 ? -int'(q) : int'(q);
    clipped = abs_q > -int'(b) ? -int'(b) : abs_q;
    d       = clipped + int'(b);
    l       = d * d + int'(c);
    return int'(q) * ((q < 0 ? -l : l) + int'(c));
  endfunction
  // get_i_gelu_constants() rounds b = -1.769/S and c = -1/(0.2888*S*S). If c fits in 16 bits, then
  // b is at least -172.
  function automatic logic constants_ok(gelu_const_t b, gelu_const_t c);
    return b >= -172 && b <= 0 && c <= 0;
  endfunction
endpackage

module fv_gelu import ita_package::*; import fv_gelu_pkg::*; #(
  parameter bit USE_LEMMAS    = 0,
  parameter bit ANY_CONSTANTS = 0
) (
  input logic clk_i, input logic rst_ni, input gelu_const_t b_i, input gelu_const_t c_i,
  input logic calc_en_i, input requant_t data_i
);
  logic      calc_en_q_i;
  gelu_out_t data_o;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) calc_en_q_i <= 0; else calc_en_q_i <= calc_en_i;
  ita_gelu dut (.*);

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  if (!ANY_CONSTANTS) begin : g_constants
    m_constants: assume property (@(posedge clk_i) constants_ok(b_i, c_i));
  end

  // The model in two stages, like the design.
  int abs_q, d, d_square, d_square_q, c_q, l, s;
  logic negative_q;
  requant_t data_q;
  gelu_out_t erf, product;
  assign abs_q    = data_i < 0 ? -int'(data_i) : int'(data_i);
  assign d        = (abs_q > -int'(b_i) ? -int'(b_i) : abs_q) + int'(b_i);
  assign d_square = d * d;
  assign l        = d_square_q + c_q;
  assign s        = (negative_q ? -l : l) + c_q;
  always_ff @(posedge clk_i) begin
    d_square_q <= d_square; c_q <= int'(c_i); negative_q <= data_i < 0; data_q <= data_i;
  end
  // The product, written like in the design, so that the solver sees the same term. a_operands
  // compares its operands with those of the model. It cannot overflow: |data| <= 2**7 and
  // |s| <= 2**16, and the product has 26 bits.
  always_comb begin
    erf     = dut.erf_sgn_q1 ? -(dut.poly_sq_q1 + dut.c_q1) : dut.poly_sq_q1 + dut.c_q1;
    product = dut.data_q1 * (erf + dut.c_q1);
  end

  wire square_ok = calc_en_i -> int'(dut.poly_sq_d) == d_square;
  if (USE_LEMMAS) begin : lemma
    m_square: assume property (square_ok);
  end else begin : lemma
    l_square: assert property (square_ok);
  end
  l_square_max: assert property (d >= -172 && d <= 0 && d_square <= 29584);
  a_operands: assert property (calc_en_i |=> dut.data_q1 == data_q && int'(dut.gelu_sum_q1) == s &&
                                             s >= -65536 && s <= 65536);
  a_product: assert property (calc_en_q_i |-> dut.gelu_out_q1 == product);
  a_output:  assert property (data_o == $past(dut.gelu_out_q1));

  a_reset: assert property (@(posedge clk_i) disable iff (0) !rst_ni |-> data_o == 0);
  a_zero:  assert property (calc_en_i && data_i == 0 |=> ##1 data_o == 0);
  a_hold:  assert property (!calc_en_i |=> ##1 $stable(data_o));

  // PyITA computes with -127 instead of -128, so the results differ for this input.
  int golden_q, golden_q2;
  always_ff @(posedge clk_i) begin
    golden_q  <= gelu(data_i == -8'sd128 ? -8'sd127 : data_i, b_i, c_i);
    golden_q2 <= golden_q;
  end
  a_golden: assert property (calc_en_i |=> ##1 int'(data_o) == golden_q2);
endmodule

// The whole activation unit, connected as in ita.sv.
module fv_activation import ita_package::*; import fv_gelu_pkg::*; (
  input logic clk_i, input logic rst_ni, input gelu_const_t b_i, input gelu_const_t c_i,
  input requant_const_t requant_mult_i, input requant_const_t requant_shift_i,
  input requant_t requant_add_i, input activation_e act, input logic valid, input requant_oup_t data_i
);
  requant_oup_t data_o;
  requant_mode_e requant_mode_i;
  assign requant_mode_i = Signed;
  // Values that follow their input by one, two, ... cycles.
  activation_e [4:1] act_q;
  logic        [4:1] valid_q;
  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin act_q <= '0; valid_q <= '0; end
    else begin act_q <= {act_q[3:1], act}; valid_q <= {valid_q[3:1], valid}; end

  ita_activation dut (
    .activation_i(act), .activation_q2_i(act_q[2]), .calc_en_i(valid), .calc_en_q_i(valid_q[1]), .*);

  default clocking @(posedge clk_i); endclocking
  default disable iff (!rst_ni);
  // The unit has a synchronous reset.
  logic first = 1;
  always_ff @(posedge clk_i) first <= 0;
  m_reset:    assume property (@(posedge clk_i) disable iff (0) first |-> !rst_ni);
  m_legal:    assume property (act inside {Identity, Gelu, Relu});
  m_constants: assume property (constants_ok(b_i, c_i));
  m_stable:   assume property ($stable({b_i, c_i, requant_mult_i, requant_shift_i, requant_add_i}));

  // The arithmetic is proven in fv_requantizer and fv_gelu; here, that each value takes its way.
  a_enables: assert property (valid |-> ##2 dut.i_requantizer.calc_en_i ##1 dut.i_requantizer.calc_en_q_i);
  a_constants: assert property (dut.i_requantizer.eps_mult_i == requant_mult_i &&
      dut.i_requantizer.right_shift_i == requant_shift_i && dut.i_requantizer.mode_i == Signed &&
      dut.i_requantizer.add_i == {N{requant_add_i}});
  for (genvar i = 0; i < N; i++) begin : lane
    requant_t x, x_q2;
    assign x    = data_i[i];
    assign x_q2 = $past(x, 2);
    a_identity: assert property (valid && act == Identity |-> ##4 signed'(data_o[i]) == $past(x, 4));
    a_requantized: assert property (valid && act != Identity |-> ##4 data_o[i] == dut.i_requantizer.requant_oup_o[i]);
    a_relu: assert property (valid && act == Relu |-> ##2
        signed'(dut.i_requantizer.result_i[i]) == (x_q2 > 0 ? int'(x_q2) : 0));
    a_gelu_input: assert property (valid && act == Gelu |-> dut.gelu_instances[i].i_gelu.data_i == x &&
        dut.gelu_instances[i].i_gelu.calc_en_i ##1 dut.gelu_instances[i].i_gelu.calc_en_q_i);
    a_gelu_output: assert property (valid && act == Gelu |-> ##2
        dut.i_requantizer.result_i[i] == dut.gelu_instances[i].i_gelu.data_o);
    a_unused_quiet: assert property (valid && act != Gelu |-> dut.gelu_instances[i].i_gelu.data_i == 0);
  end
  c_switch: cover property (valid && act == Gelu ##1 valid && act == Relu ##1 valid && act == Identity ##4 1);
endmodule
