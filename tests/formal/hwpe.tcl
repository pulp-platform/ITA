# SPDX-License-Identifier: Apache-2.0
# Stream adapters of the HWPE wrapper.
source [file join [file dirname [info script]] common.tcl]
set f [list $hwpe/hwpe_stream_package.sv $hwpe/hwpe_stream_interfaces.sv $hwpe/basic/hwpe_stream_fence.sv \
    $hwpe/basic/hwpe_stream_assign.sv $hwpe/fifo/hwpe_stream_fifo.sv $models/hci_package.sv \
    $models/fv_regfile_ff.sv $models/hwpe_memories_as_ff.sv $rtl/ita_register_file_1w_1r_double_width_write.sv \
    $rtl/hwpe/ita_hwpe_package.sv $rtl/hwpe/ita_hwpe_input_buffer.sv $rtl/hwpe/ita_hwpe_output_buffer.sv \
    $rtl/hwpe/ita_hwpe_input_bias_buffer.sv $rtl/hwpe/ita_hwpe_input_bias_fence.sv $rtl/ita_controller.sv \
    $system/hwpe_streams.sv]
set rules {out_rules.g.a_valid_stays out_rules.g.a_data_stays}

design fv_input_buffer $f
bounded [concat {a_order a_no_extra a_no_loss a_capacity} $rules] 12
covered c_order 12

design fv_output_buffer $f
bounded [concat {a_order a_no_extra a_no_loss} $rules] 12
covered c_order 12

design fv_input_bias_buffer $f
proven l_state
bounded [concat {a_no_early a_rows a_columns a_no_stall a_no_overwrite} $rules] 7
covered c_first 6

# The fence uses an input twice if it waits for the accelerator, and the bias comes only when the
# accelerator is ready. Everything holds if the weights are there first, because then the
# accelerator is ready before the first input.
set used {a_inp_data a_bias_data a_inp_used_once a_bias_used_once a_inp_not_lost}
set rest {a_together a_zero_bias a_bias_untouched inp_f_rules.g.a_valid_stays inp_f_rules.g.a_data_stays
          bias_f_rules.g.a_valid_stays bias_f_rules.g.a_data_stays}
set size {ITA_M=16 ITA_S=16 ITA_P=16 ITA_E=16}
design fv_input_bias_fence $f -defines $size
bounded $rest 12
covered {c_bias_late c_no_bias} 8
must_fail $used 8
design fv_input_bias_fence $f -defines $size -params {WEIGHTS_FIRST=1'b1}
# The accelerator never lets a pair wait here, so the stream rules have nothing to say.
bounded [concat $used {a_together a_zero_bias a_bias_untouched}] 12

finish_suite
