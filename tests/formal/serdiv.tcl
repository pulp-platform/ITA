# SPDX-License-Identifier: Apache-2.0
# Serial divider. A division loads every register when it starts, so checking the divisions that
# start within the first cycles is enough for the results.
source [file join [file dirname [info script]] common.tcl]
set f [list $cc/lzc.sv $rtl/ita_serdiv.sv $checks/serdiv_checks.sv]

design fv_serdiv $f -params WIDTH=8
proven {a_out_busy a_idle_ready a_exclusive a_flush a_flushed a_out_stable}
proven a_latency 12 12
bounded {g_all.a_udiv g_all.a_urem} 11
covered {c_result c_slow} 12
# The signed operations, which ITA never uses, with fewer bits: right except for -1/1, which is 0.
design fv_serdiv $f -params WIDTH=6
bounded {g_all.a_div_other g_all.a_rem_other g_all.a_signed_by_zero} 9
must_fail {g_all.a_div g_all.a_rem} 9

# As in the softmax: 65280 divided by any sum from 256 on.
design fv_serdiv $f -params {WIDTH=20 SOFTMAX=1'b1}
for {set m 8} {$m < 19} {incr m} { bounded "{g_all.msb\[$m\].a_quotient}" [expr {max(4, 20 - $m)}] }
bounded g_all.a_fits 12

finish_suite
