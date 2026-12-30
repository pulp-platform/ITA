# SPDX-License-Identifier: Apache-2.0
# Combinational and single-register modules of the datapath.
source [file join [file dirname [info script]] common.tcl]

bound ita_relu [list $rtl/ita_relu.sv]
proven {a_positive a_not_positive a_never_negative}

bound ita_max_finder [list $rtl/ita_max_finder.sv]
proven [each 16 {lane[#].a_upper_bound}]
proven {a_not_below_prev a_is_an_input a_diff}
covered {c_new_max c_keep_max} 1
# The tree is wired for N = 16. With N = 32, which ITA_N allows, it ignores half of the inputs.
bound ita_max_finder [list $rtl/ita_max_finder.sv] -defines ITA_N=32
must_fail {{lane[16].a_upper_bound} {lane[31].a_upper_bound}} 1

bound ita_inp2_mux [list $rtl/ita_inp2_mux.sv]
proven {a_pass a_quiet}

bound ita_input_sampler [list $rtl/ita_input_sampler.sv]
proven {a_reset a_sample_inp a_sample_bias a_hold_inp a_hold_bias}

bound ita_output_controller [list $rtl/ita_output_controller.sv]
proven {a_valid a_pop a_no_underrun}

bound ita_requatization_controller [list $rtl/ita_requantization_controller.sv]
for {set s 1} {$s <= 8} {incr s} { proven "step\[$s\].a_mult step\[$s\].a_shift step\[$s\].a_add" }
proven {a_matmul a_activation a_signed}

# The adder tree: every stage of a lane, the width of the sum, and the wiring of the lanes.
bound ita_dotp [list $rtl/ita_dotp.sv]
proven a_first
for {set i 1} {$i < 64} {incr i} { proven "stage\[$i\].a_adds" }
proven a_output
design fv_dotp_step [list $rtl/ita_dotp.sv $system/dotp_step.sv]
proven {a_product_bound a_fits}
foreach size {{ITA_N=16 ITA_M=4} {ITA_N=2 ITA_M=16}} {
    bound ita_sumdotp [list $models/dotp_any_result.sv $rtl/ita_sumdotp.sv] -defines $size
    regexp {ITA_N=(\d+)} $size -> n
    proven [each $n {lane[#].a_input} {lane[#].a_weight} {lane[#].a_output}]
}

finish_suite
