# SPDX-License-Identifier: Apache-2.0
# Softmax: the way of the sums and maxima through the buffers and dividers, in a small array with
# two attention tiles, so that a row consists of two groups.
source [file join [file dirname [info script]] common.tcl]

set f [list $models/fv_regfile_ff.sv $models/regfiles_as_ff.sv $models/max_finder_any_width.sv \
            $models/serdiv_any_latency.sv $cc/fifo_v3.sv $rtl/ita_softmax.sv $rtl/ita_softmax_top.sv \
            $rtl/ita_controller.sv $system/softmax_rows.sv]
design fv_softmax $f -defines $small -params {STALLS=1'b0 TILES_S=2 ONE_VALUE=1'b1}
covered c_hit 28
bounded {a_old_max a_old_sum a_to_divider a_row_complete a_write_port a_max a_row_result} 28

finish_suite
