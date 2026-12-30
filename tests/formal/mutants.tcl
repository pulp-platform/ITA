# SPDX-License-Identifier: Apache-2.0
# Do the properties find mistakes? Each entry changes one place of the design, and one property has
# to fail.
source [file join [file dirname [info script]] common.tcl]

# `top` is the module whose properties are checked, `others` are the files that it needs besides `file`.
proc mutant {top file from to others prop depth args} {
    puts "\n$file: '$from' -> '$to'"
    set how [expr {[string match ita_* $top] ? "bound" : "design"}]
    $how $top [concat $others [list [mutated $file $from $to]]] {*}$args
    must_fail [list $prop] $depth
}

set c $rtl/ita_controller.sv
mutant ita_controller $c {ongoing_q>=FifoDepth} {ongoing_q>FifoDepth} {} lemma.l_credits 18 -params {MAX_TILES=1 LAYER=2}
mutant ita_controller $c {count_d == M*M/N)} {count_d == M*M/N-1)} {} a_count 8 -defines $small
mutant ita_controller $c {step_d = K;} {step_d = V;} {} a_step_order 10 -defines $small
mutant ita_controller $c {ongoing_d = ongoing_q - 1;} {ongoing_d = ongoing_q;} {} lemma.l_credits 8
mutant ita_controller $c {count_q >= soft_addr_div_i)} {count_q > soft_addr_div_i)} {} a_wait_quotient 12 \
    -defines $small -params {LAYER=3 MAX_TILES=1}

set w $rtl/ita_weight_controller.sv
mutant ita_weight_controller $w {weight_cnt_d==S} {weight_cnt_d==S-1} {} lemma.l_state 12 -defines $small
mutant ita_weight_controller $w {!status_q[write_addr_q]} {!status_q[read_addr_q]} {} a_ready 12 -defines $small

set r $rtl/ita_requantizer.sv
mutant ita_requantizer $r {right_shift_i > 0} {right_shift_i > 1} {} {lane[0].lemma.l_round} 1 -defines ITA_N=1
mutant ita_requantizer $r {(|(shifted_added[EMS+WO-2:WI-1]))} {(|(shifted_added[EMS+WO-2:WI]))} {} \
    {lane[0].a_math} 4 -defines ITA_N=1
mutant ita_gelu $rtl/ita_gelu.sv {erf_abs > -b_i} {erf_abs >= b_i} $props/fv_gelu_pkg.sv lemma.l_square 3
mutant ita_activation $rtl/ita_activation.sv {data_q4 <= data_q3} {data_q4 <= data_q2} \
    [list $props/fv_gelu_pkg.sv $rtl/ita_gelu.sv $rtl/ita_relu.sv $r] {lane[0].a_identity} 8 -defines ITA_N=1
mutant ita_max_finder $rtl/ita_max_finder.sv {max_tmp3[0]>max_tmp3[1]} {max_tmp3[0]<max_tmp3[1]} {} \
    {lane[0].a_upper_bound} 1

set a $rtl/ita_accumulator.sv
mutant ita_accumulator $a {result_d[i] = oup_i[i] + read_data[i]} {result_d[i] = oup_i[i]} $tc/rtl/tc_sram.sv \
    {lane[0].a_total} 14 -defines $small
mutant ita_accumulator $a {calc_en_i && !first_tile_i} {calc_en_i} $tc/rtl/tc_sram.sv lemma.l_pointers 8 -defines $small

set s $rtl/ita_softmax.sv
mutant ita_softmax $s {tile_q3 != '0 || count_q3>=M} {tile_q3 != '0} $cc/fifo_v3.sv a_sum 3 -any_start 1
mutant ita_softmax $s {>> shift_sum_q)} {>> (shift_sum_q + 1))} $cc/fifo_v3.sv a_sum 3 -any_start 1
mutant fv_softmax $s {write_acc_data_o = div_oup_i[div_write_q]} {write_acc_data_o = div_oup_i[0]} \
    [list $models/fv_regfile_ff.sv $models/regfiles_as_ff.sv $models/max_finder_any_width.sv \
          $models/serdiv_any_latency.sv $cc/fifo_v3.sv $rtl/ita_softmax_top.sv $c $system/softmax_rows.sv] \
    a_row_result 24 -defines $small -params {STALLS=1'b0}
mutant ita_serdiv $rtl/ita_serdiv.sv {state_d   = FINISH;
        end
      end} {state_d   = IDLE;
        end
      end} $cc/lzc.sv a_out_busy 12 -top_params WIDTH=8

finish_suite
