// Copyright 2026 ITA contributors.
// Solderpad Hardware License, Version 0.51, see LICENSE for details.
// SPDX-License-Identifier: SHL-0.51

// Compares the two modules with streaming operators with models/streaming.sv. Both modules only
// connect wires, so one input bit at a time shows every connection.
module streaming_tb;
  import ita_package::*;

  logic calc_en, done, push, push_model;
  inp_t inp;
  weight_t inp1, inp1_model;
  requant_oup_t oup;
  fifo_data_t data, data_model;
  int errors = 0;

  ita_inp1_mux mux (.clk_i(1'b0), .rst_ni(1'b1), .calc_en_i(calc_en), .inp_i(inp), .inp1_o(inp1));
  ita_inp1_mux_model mux_model (.clk_i(1'b0), .rst_ni(1'b1), .calc_en_i(calc_en), .inp_i(inp), .inp1_o(inp1_model));
  ita_fifo_controller fifo (.clk_i(1'b0), .rst_ni(1'b1), .requant_oup_i(oup), .activation_done_i(done),
                            .fifo_full_i(1'b0), .push_to_fifo_o(push), .data_to_fifo_o(data));
  ita_fifo_controller_model fifo_model (.clk_i(1'b0), .rst_ni(1'b1), .requant_oup_i(oup), .activation_done_i(done),
                                        .fifo_full_i(1'b0), .push_to_fifo_o(push_model), .data_to_fifo_o(data_model));

  task automatic compare();
    #1;
    if (inp1 !== inp1_model || data !== data_model || push !== push_model) errors++;
  endtask

  initial begin
    for (int en = 0; en < 2; en++) begin
      calc_en = en[0]; done = en[0];
      for (int b = -1; b < M*WI; b++) begin
        inp = '0; oup = '0;
        if (b >= 0) inp[b/WI][b%WI] = 1;
        if (b >= 0 && b < N*WI) oup[b/WI][b%WI] = 1;
        compare();
        inp = ~inp; oup = ~oup;
        compare();
      end
    end
    if (errors != 0) $fatal(1, "%0d differences", errors);
    $display("streaming: both versions are equal");
    $finish;
  end
endmodule
