# SPDX-License-Identifier: Apache-2.0
# Do the properties find mistakes? Each entry changes one place of the design, and one property has
# to fail.
source [file join [file dirname [info script]] common.tcl]

proc mutant {file from to top checks prop depth args} {
    puts "\n$file: '$from' -> '$to'"
    set files {}
    foreach f [concat $file $checks] {
        lappend files [expr {$f eq $file ? [mutated $f $from $to] : $f}]
    }
    design $top $files {*}$args
    must_fail [list $prop] $depth
}

set c [list $rtl/ita_controller.sv]
set cc_ [list $checks/controller_checks.sv]
mutant $c {ongoing_q>=FifoDepth} {ongoing_q>FifoDepth} fv_controller $cc_ lemma.l_credits 18 -params {MAX_TILES=1 LAYER=2}
mutant $c {count_d == M*M/N)} {count_d == M*M/N-1)} fv_controller $cc_ a_count 8 -defines $small
mutant $c {step_d = K;} {step_d = V;} fv_controller $cc_ a_step_order 10 -defines $small
mutant $c {ongoing_d = ongoing_q - 1;} {ongoing_d = ongoing_q;} fv_controller $cc_ lemma.l_credits 8
mutant $c {count_q >= soft_addr_div_i)} {count_q > soft_addr_div_i)} fv_controller $cc_ a_wait_quotient 12 \
    -defines $small -params {LAYER=3 MAX_TILES=1}

set w [list $checks/weight_controller_checks.sv]
mutant $rtl/ita_weight_controller.sv {weight_cnt_d==S} {weight_cnt_d==S-1} fv_weight_controller $w lemma.l_state 12 -defines $small
mutant $rtl/ita_weight_controller.sv {!status_q[write_addr_q]} {!status_q[read_addr_q]} fv_weight_controller $w a_ready 12 -defines $small

mutant $rtl/ita_requantizer.sv {right_shift_i > 0} {right_shift_i > 1} fv_requantizer $checks/requantizer_checks.sv \
    {lane[0].lemma.l_round} 1 -defines ITA_N=1
mutant $rtl/ita_requantizer.sv {(|(shifted_added[EMS+WO-2:WI-1]))} {(|(shifted_added[EMS+WO-2:WI]))} fv_requantizer \
    $checks/requantizer_checks.sv {lane[0].a_math} 4 -defines ITA_N=1
mutant $rtl/ita_gelu.sv {erf_abs > -b_i} {erf_abs >= b_i} fv_gelu $checks/activation_checks.sv lemma.l_square 3
mutant $rtl/ita_activation.sv {data_q4 <= data_q3} {data_q4 <= data_q2} fv_activation \
    [list $rtl/ita_gelu.sv $rtl/ita_relu.sv $rtl/ita_requantizer.sv $checks/activation_checks.sv] {lane[0].a_identity} 8 -defines ITA_N=1
mutant $rtl/ita_max_finder.sv {max_tmp3[0]>max_tmp3[1]} {max_tmp3[0]<max_tmp3[1]} fv_max_finder $checks/leaf_checks.sv {lane[0].a_upper_bound} 1

set a [list $tc/rtl/tc_sram.sv $checks/accumulator_checks.sv]
mutant $rtl/ita_accumulator.sv {result_d[i] = oup_i[i] + read_data[i]} {result_d[i] = oup_i[i]} fv_accumulator $a {lane[0].a_total} 14 -defines $small
mutant $rtl/ita_accumulator.sv {calc_en_i && !first_tile_i} {calc_en_i} fv_accumulator $a lemma.l_pointers 8 -defines $small

set s [list $cc/fifo_v3.sv $checks/softmax_checks.sv]
mutant $rtl/ita_softmax.sv {tile_q3 != '0 || count_q3>=M} {tile_q3 != '0} fv_softmax_step $s a_sum 24
mutant $rtl/ita_softmax.sv {>> shift_sum_q)} {>> (shift_sum_q + 1))} fv_softmax_step $s a_sum 24
set s [list $models/fv_regfile_ff.sv $models/regfiles_as_ff.sv $models/max_finder_any_width.sv \
            $models/serdiv_any_latency.sv $cc/fifo_v3.sv $rtl/ita_softmax_top.sv $rtl/ita_controller.sv $checks/softmax_checks.sv]
mutant $rtl/ita_softmax.sv {write_acc_data_o = div_oup_i[div_write_q]} {write_acc_data_o = div_oup_i[0]} fv_softmax $s a_row_result 24 \
    -defines $small -params {STALLS=1'b0}
mutant $rtl/ita_serdiv.sv {state_d   = FINISH;
        end
      end} {state_d   = IDLE;
        end
      end} fv_serdiv [list $cc/lzc.sv $checks/serdiv_checks.sv] a_out_busy 12

finish_suite
