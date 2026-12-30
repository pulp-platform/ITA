# SPDX-License-Identifier: Apache-2.0
# Softmax at full size: the arithmetic of one group of values, and the flow control.
source [file join [file dirname [info script]] common.tcl]

set f [list $cc/fifo_v3.sv $rtl/ita_softmax.sv]
bound ita_softmax $f
proven {a_control a_max_in a_shifts a_old_shift a_write_max a_sum a_max_counts a_sum_min
        a_sum_max a_sum_fits a_dividers a_store a_stored_sum a_quotient}
# The first sum for the divider comes after 32 tiles.
proven a_divided_sum 4 0
covered c_smallest_sum 8
# The sum has 19 bits, which ita_package.sv calls enough for S = 2048. But 128 groups of 16 equal
# values add up to 2**19. The last group comes about 8000 cycles after the start, so the search starts
# from any state of the registers instead.
bound ita_softmax $f -params MAX_GROUPS=128 -any_start 1
must_fail a_sum_fits 3

set f [list $models/fv_regfile_ff.sv $models/regfiles_as_ff.sv $models/max_finder_any_width.sv \
            $models/serdiv_any_latency.sv $cc/fifo_v3.sv $rtl/ita_softmax.sv $rtl/ita_softmax_top.sv \
            $rtl/ita_controller.sv $system/softmax_rows.sv]
# At full size, with stalls, and without a bound: the counters of the controller and of the softmax
# agree, so the FIFO in front of the dividers cannot overflow. That it can fill up shows
# c_softmax_full in controller.tcl, which is too far away here.
foreach tiles {1 2 15} {
    design fv_softmax $f -params TILES_S=$tiles
    proven {lemma.l_positions lemma.l_rows a_dividers}
    design fv_softmax $f -params "TILES_S=$tiles USE_LEMMAS=1"
    proven {i_softmax_top.i_softmax.i_fifo.full_write i_softmax_top.i_softmax.i_fifo.empty_read} 2 0
}

finish_suite
