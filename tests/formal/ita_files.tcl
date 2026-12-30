# SPDX-License-Identifier: Apache-2.0
# The files of the complete accelerator, for ita.tcl and linear_layer.tcl.
set modules {accumulator controller inp2_mux input_sampler output_controller requantizer softmax softmax_top
             weight_controller gelu relu activation requantization_controller}
proc ita_files {adder_tree} {
    set files [list $::tc/rtl/tc_sram.sv $::cc/fifo_v3.sv $::props/fv_gelu_pkg.sv]
    foreach m {fv_regfile_ff regfiles_as_ff max_finder_any_width serdiv_any_latency streaming} {
        lappend files $::models/$m.sv
    }
    foreach m $::modules { lappend files $::rtl/ita_$m.sv }
    return [concat $files $adder_tree [list [synthesized $::rtl/ita.sv]]]
}
