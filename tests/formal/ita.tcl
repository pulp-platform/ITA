# SPDX-License-Identifier: Apache-2.0
# The complete accelerator with a small array.
source [file join [file dirname [info script]] common.tcl]

proc ita_files {adder_tree} {
    set files [list $::tc/rtl/tc_sram.sv $::cc/fifo_v3.sv]
    foreach m {fv_regfile_ff regfiles_as_ff max_finder_any_width serdiv_any_latency streaming} {
        lappend files $::models/$m.sv
    }
    foreach m {accumulator controller inp2_mux input_sampler output_controller requantizer softmax softmax_top
               weight_controller gelu relu activation requantization_controller} {
        lappend files $::rtl/ita_$m.sv
    }
    return [concat $files $adder_tree [list [synthesized $::rtl/ita.sv] $::checks/ita_checks.sv]]
}

# Flow control, whatever the adder tree computes.
set f [ita_files $models/sumdotp_any_result.sv]
design fv_ita $f -defines $small
proven lemma.l_credits
design fv_ita $f -defines $small -params {USE_LEMMAS=1'b1}
proven {a_reset a_used a_weight_ready_independent a_only_last_tile a_output_quiet dut.i_fifo.empty_read}
proven {a_no_drop a_valid_stays} 4 20
proven a_output_stays 4 0; # same trigger as a_valid_stays
proven dut.i_fifo.full_write 4 0; # c_fifo_full below shows that the FIFO can be full
proven {a_activation a_identity a_latency} 13 20
covered {c_output c_idle_with_results} 20
design fv_ita $f -defines $small -params {DIRECTED=1'b1}
covered c_fifo_full 35
# As for the controller alone: input and bias must be valid together.
design fv_ita $f -defines $small -params {JOINT_BIAS=1'b0}
must_fail {a_used lemma.l_credits} 12

# From the weights to the first result. Every input position and every lane, in two combinations.
set f [ita_files [list $rtl/ita_dotp.sv $rtl/ita_sumdotp.sv]]
foreach j {0 1 2 3} {
    design fv_ita_linear $f -defines $small -params ONE=$j
    covered c_first_result 20
    foreach i [list $j [expr {($j + 1) % 4}]] { bounded "{lane\[$i\].a_first_result}" 20 }
}

finish_suite
