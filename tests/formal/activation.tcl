# SPDX-License-Identifier: Apache-2.0
# GELU against the integer model of PyITA, and the way of the values through the activation unit.
source [file join [file dirname [info script]] common.tcl]

set f [list $rtl/ita_gelu.sv $checks/activation_checks.sv]
design fv_gelu $f
proven {a_reset a_zero a_hold a_product a_output lemma.l_square l_square_max}
design fv_gelu $f -params {USE_LEMMAS=1'b1}
proven a_operands
# PyITA clips -128 to -127, the design does not.
must_fail a_golden 4
# For other constants than those of PyITA, the square does not fit in 26 bits.
design fv_gelu $f -params {ANY_CONSTANTS=1'b1}
must_fail lemma.l_square 4

set f [list $rtl/ita_gelu.sv $rtl/ita_relu.sv $rtl/ita_requantizer.sv $rtl/ita_activation.sv \
            $checks/activation_checks.sv]
design fv_activation $f -defines ITA_N=2
proven {a_enables a_constants} 6
proven [each 2 {lane[#].a_identity} {lane[#].a_requantized} {lane[#].a_relu} {lane[#].a_gelu_input} \
               {lane[#].a_gelu_output} {lane[#].a_unused_quiet}] 6
covered c_switch 9

finish_suite
