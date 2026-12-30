# SPDX-License-Identifier: Apache-2.0
# Main state machine at full size, for all layers with up to 15 tiles in each dimension.
source [file join [file dirname [info script]] common.tcl]
set f [list $rtl/ita_controller.sv $checks/controller_checks.sv]
set props {
    a_reset a_start a_wait_for_start a_step_in_layer a_step_holds a_start_ignored
    a_count a_count_hold a_inner_hold a_outer_hold a_first_tile a_last_tile a_only_tile
    a_idle_quiet a_calc_needs_all a_input_used a_weight_used a_bias_used
    a_output_credits a_softmax_credits a_progress a_busy_in_tile a_busy_holds a_idle_not_busy}
# What these need takes at least a tile, or 12 results. The small size below shows that it happens.
set late {a_step_order a_inner a_outer a_stop_output a_stop_softmax a_wait_quotient a_progress_av a_done_per_tile}

design fv_controller $f
proven {lemma.l_range lemma.l_credits}
design fv_controller $f -params {USE_LEMMAS=1'b1}
proven $props
proven $late 4 0
# busy_o stays low after a start until the first input, although the code tries to set it.
must_fail a_busy_after_start 4

# The counters of the small array have 6 bits, which is enough for 7 * 7 tiles.
design fv_controller $f -defines $small -params MAX_TILES=7
proven {lemma.l_range lemma.l_credits}
design fv_controller $f -defines $small -params {USE_LEMMAS=1'b1 MAX_TILES=7}
proven {a_step_order a_inner a_outer a_done_per_tile a_wait_quotient a_progress_av} 4 14

# Without the assumption that input and bias are valid together, data gets lost, and each lost input
# of a last tile takes one of the 12 places for results forever.
design fv_controller $f -params {JOINT_BIAS=1'b0}
must_fail {a_input_used a_weight_used a_bias_used lemma.l_credits} 4

# Every layer comes to its end.
foreach {layer cover depth} {0 c_attention 30  1 c_feedforward 12  2 c_linear 7  3 c_single_attention 12} {
    design fv_controller $f -defines $small -params "MAX_TILES=1 LAYER=$layer DIRECTED=1'b1"
    covered $cover $depth
}
design fv_controller $f -defines $small -params {MAX_TILES=2 LAYER=3 DIRECTED=1'b1}
covered c_two_rows 30
design fv_controller $f -params {MAX_TILES=1 LAYER=2}
covered c_output_full 20
design fv_controller $f -defines {ITA_M=16 ITA_S=16 ITA_P=16 ITA_E=16} -params {MAX_TILES=1 LAYER=3}
covered c_softmax_full 20

finish_suite
