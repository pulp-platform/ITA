# SPDX-License-Identifier: Apache-2.0
# Softmax: the arithmetic of one group of values at full size, and the way of the sums and maxima
# through the buffers and dividers in a small array.
source [file join [file dirname [info script]] common.tcl]

set f [list $cc/fifo_v3.sv $rtl/ita_softmax.sv $checks/softmax_checks.sv]
design fv_softmax_step $f
proven {a_control a_max_in a_shifts a_old_shift a_first_group a_write_max a_sum a_max_counts a_sum_min
        a_sum_max a_sum_fits a_dividers a_store a_stored_sum}
# The first sum for the divider comes after 32 tiles.
proven a_divided_sum 4 0
covered c_smallest_sum 8
# The sum has 19 bits, which ita_package.sv calls enough for S = 2048. But 128 groups of 16 equal
# values add up to 2**19.
design fv_softmax_step $f -params MAX_GROUPS=128
must_fail a_sum_fits 8

set f [list $models/fv_regfile_ff.sv $models/regfiles_as_ff.sv $models/max_finder_any_width.sv \
            $models/serdiv_any_latency.sv $cc/fifo_v3.sv $rtl/ita_softmax.sv $rtl/ita_softmax_top.sv \
            $rtl/ita_controller.sv $checks/softmax_checks.sv]
# At full size, with stalls, and without a bound: the counters of the controller and of the softmax
# agree, so the FIFO in front of the dividers cannot overflow. That it can fill up shows
# c_softmax_full in controller.tcl, which is too far away here.
foreach tiles {1 2 15} {
    design fv_softmax $f -params TILES_S=$tiles
    proven {lemma.l_positions lemma.l_rows a_dividers}
    design fv_softmax $f -params "TILES_S=$tiles USE_LEMMAS=1'b1"
    proven {i_softmax_top.i_softmax.i_fifo.full_write i_softmax_top.i_softmax.i_fifo.empty_read} 2 0
}
# One attention tile.
design fv_softmax $f -defines $small -params {STALLS=1'b0}
covered {c_done c_hit} 25
bounded {a_first_group a_to_divider a_row_complete a_done_all_rows a_write_port a_quiet a_sum_not_zero
         a_max a_row_result} 24
bounded [each 4 {column[#].a_output}] 24
# Two tiles, so that a row consists of two groups.
design fv_softmax $f -defines $small -params {STALLS=1'b0 TILES_S=2 ONE_VALUE=1'b1}
covered c_hit 28
bounded {a_old_max a_old_sum a_to_divider a_row_complete a_write_port a_max a_row_result} 28

finish_suite
