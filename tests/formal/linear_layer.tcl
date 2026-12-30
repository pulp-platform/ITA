# SPDX-License-Identifier: Apache-2.0
# A linear layer in the complete accelerator with a small array.
source [file join [file dirname [info script]] common.tcl]

source $here/ita_files.tcl

# From the weights to the first result. Every input position and every lane, in two combinations.
set f [ita_files [list $rtl/ita_dotp.sv $rtl/ita_sumdotp.sv]]
foreach j {0 1 2 3} {
    design fv_ita_linear [concat $f [list $system/linear_layer.sv]] -defines $small -params ONE=$j
    covered c_first_result 20
    foreach i [list $j [expr {($j + 1) % 4}]] { bounded "{lane\[$i\].a_first_result}" 20 }
}

finish_suite
