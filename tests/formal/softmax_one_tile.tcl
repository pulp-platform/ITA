# SPDX-License-Identifier: Apache-2.0
# Softmax: the way of the sums and maxima through the buffers and dividers, in a small array with
# one attention tile.
source [file join [file dirname [info script]] common.tcl]

set f [list $models/fv_regfile_ff.sv $models/regfiles_as_ff.sv $models/max_finder_any_width.sv \
            $models/serdiv_any_latency.sv $cc/fifo_v3.sv $rtl/ita_softmax.sv $rtl/ita_softmax_top.sv \
            $rtl/ita_controller.sv $system/softmax_rows.sv]
design fv_softmax $f -defines $small -params {STALLS=1'b0}
covered {c_done c_hit} 25
bounded {a_first_group a_to_divider a_row_complete a_done_all_rows a_write_port a_quiet a_sum_not_zero
         a_max a_row_result} 24
bounded [each 4 {column[#].a_output}] 24

finish_suite
