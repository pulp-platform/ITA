# SPDX-License-Identifier: Apache-2.0
# Requantizer against the integer model of PyITA, for all inputs, multipliers, and addends.
source [file join [file dirname [info script]] common.tcl]
set f [list $rtl/ita_requantizer.sv $checks/requantizer_checks.sv]

# First the lemmas about the product and its rounding, then the result with these lemmas. All lanes
# of a pair, and the outer lanes of the full width.
foreach {n lanes} {2 {0 1} 16 {0 15}} {
    design fv_requantizer $f -defines ITA_N=$n
    proven {a_reset a_idle}
    foreach i $lanes { proven "lane\[$i\].lemma.l_product lane\[$i\].lemma.l_round" 1 }
    design fv_requantizer $f -defines ITA_N=$n -params {USE_LEMMAS=1'b1}
    foreach i $lanes { proven "lane\[$i\].a_math lane\[$i\].a_zero_mult" 3 }
}
design fv_requantizer $f -defines ITA_N=1
covered {c_saturate_high c_saturate_low c_negative_half} 4

# A shift of 36 or more reads its rounding bit from outside of the product.
design fv_requantizer $f -defines ITA_N=1 -params MAX_SHIFT=36
must_fail {{lane[0].lemma.l_round}} 1
# In the unsigned mode, which ITA never uses, large products are taken for negative numbers.
design fv_requantizer $f -defines ITA_N=1 -params {UNSIGNED=1'b1}
must_fail {{lane[0].lemma.l_product}} 1

finish_suite
