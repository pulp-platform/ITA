# SPDX-License-Identifier: Apache-2.0
# Register files, partial sum buffer, and the control of the weight buffer.
source [file join [file dirname [info script]] common.tcl]

# The latch-based register files behave like the flip-flop models of the other suites. In
# multi-clock mode the clock is a signal, and a depth counts its changes.
set clk [list $tc/rtl/tc_clk.sv $tc/deprecated/cluster_clk_cells.sv]
design fv_regfile [concat $clk [list $rtl/ita_register_file_1w_multi_port_read.sv $models/fv_regfile_ff.sv \
    $checks/regfile_checks.sv]] -multiclock 1
proven [each 4 {word[#].l_word}]
proven [each 2 {port[#].l_address}]
bounded [each 2 {port[#].a_same}] 10
covered [each 2 {port[#].c_read}] 10
design fv_regfile_we [concat $clk [list $rtl/ita_register_file_1w_multi_port_read_we.sv $models/fv_regfile_ff.sv \
    $checks/regfile_checks.sv]] -multiclock 1
foreach l {0 1 2 3} { proven [each 2 "part\[$l\].word\[#\].l_word"] }
bounded [each 4 {part[#].a_same}] 10
covered [each 4 {part[#].c_read}] 10

design fv_hwpe_memories [concat $clk [list $hwpe/hwpe_stream_package.sv $scm/register_file_1r_1w.sv \
    $hwpe/fifo/hwpe_stream_fifo_scm.sv $models/fv_regfile_ff.sv $checks/regfile_checks.sv]] -multiclock 1
proven [each 4 {word[#].l_scm} {word[#].l_fifo}]
proven l_address
bounded a_same 10
covered c_read 10

# Accumulator: the sum over the inner tiles plus the bias.
set f [list $tc/rtl/tc_sram.sv $rtl/ita_accumulator.sv $checks/accumulator_checks.sv]
design fv_accumulator $f -defines $small
proven lemma.l_pointers
design fv_accumulator $f -defines $small -params {USE_LEMMAS=1'b1}
proven l_memory 4 14
proven [each 4 {lane[#].a_total} {lane[#].a_partial_is_silent}]
proven {a_reset a_write_partial a_read_partial}
proven a_no_collision 4 14
covered c_three_tiles 20
design fv_accumulator $f -defines {ITA_N=16 ITA_M=16 ITA_S=16 ITA_P=16 ITA_E=16}
proven lemma.l_pointers

# Weight buffer. The large size has 64 beats per bank, so its triggers are far away; the small one
# reaches them.
set f [list $rtl/ita_weight_controller.sv $checks/weight_controller_checks.sv]
set rest {a_ready a_valid a_no_deadlock a_write_bank a_read_bank a_write a_read a_select a_select_quiet
          a_no_overwrite a_valid_stable a_ready_stable a_full_after_last_beat a_uses_per_bank}
foreach {size reach parts} [list $small 12 {0 1 2 3} {} 0 {0 63}] {
    design fv_weight_controller $f -defines $size
    proven lemma.l_state
    design fv_weight_controller $f -defines $size -params {USE_LEMMAS=1'b1}
    proven $rest 2 $reach
    foreach k $parts { proven "{part\[$k\].a_data}" 1 }
}
design fv_weight_controller $f -defines $small
covered {c_both_full c_released} 20
# weight_cnt_q counts to S, but a set of weights serves the M columns of a tile.
design fv_weight_controller $f -defines {ITA_N=4 ITA_M=4 ITA_S=8 ITA_P=4 ITA_E=4}
must_fail a_uses_per_bank 16

finish_suite
