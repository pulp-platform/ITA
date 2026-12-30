# SPDX-License-Identifier: Apache-2.0
# The complete accelerator with a small array.
source [file join [file dirname [info script]] common.tcl]

source $here/ita_files.tcl

# Flow control, whatever the adder tree computes.
set f [ita_files $models/sumdotp_any_result.sv]
bound ita $f -defines $small
proven lemma.l_credits
bound ita $f -defines $small -params {USE_LEMMAS=1}
proven {a_reset a_used a_weight_ready_independent a_only_last_tile a_output_quiet /i_fifo.empty_read}
proven {a_no_drop a_valid_stays} 4 20
proven a_output_stays 4 0; # same trigger as a_valid_stays
proven /i_fifo.full_write 4 0; # c_fifo_full below shows that the FIFO can be full
proven {a_activation a_identity a_latency} 13 20
covered {c_output c_idle_with_results} 20
bound ita $f -defines $small -params {DIRECTED=1}
covered c_fifo_full 35
# As for the controller alone: input and bias must be valid together.
bound ita $f -defines $small -params {JOINT_BIAS=0}
must_fail {a_used lemma.l_credits} 12

# The properties of the modules once more, now inside of the accelerator. What they assumed about
# their inputs (e_...) is an assertion here: the accelerator has to keep to it.
set inside {}
foreach m {accumulator controller inp2_mux input_sampler output_controller requantizer softmax weight_controller
           gelu relu activation requatization_controller max_finder} { lappend inside [props ita_$m] }
bound ita [concat $f $inside] -defines [concat $small FV_INSIDE] -params {USE_LEMMAS=1}
proven {/i_controller.props.e_tiles /i_controller.props.e_shape_stable /i_controller.props.g_joint.e_bias
        /i_accumulator.props.e_stages /i_requantizer.props.e_calc /i_requantizer.props.e_mode
        /i_requantizer.props.e_shift /i_activation.props.e_reset /i_activation.props.e_mode
        /i_activation.i_requantizer.props.e_shift /i_softmax_top.i_softmax.props.e_max} 4 0
proven [each 4 {/i_activation.gelu_instances[#].i_gelu.props.e_calc}] 4 0
bounded {/i_accumulator.props.e_first /i_accumulator.props.e_last
         /i_activation.props.e_stages /i_activation.props.e_legal /i_activation.i_requantizer.props.e_calc} 16
# Results leave, and the softmax gets its first values, only after the weights have arrived.
bounded {/i_controller.props.e_output /i_controller.props.e_rows /i_softmax_top.i_softmax.props.e_counters
         /i_softmax_top.i_softmax.props.e_groups /i_softmax_top.i_softmax.props.e_write_port} 20

finish_suite
