# Formal verification of ITA

These proofs check the RTL in `src/` with [FormalRNM](https://github.com/togulcan/FormalRNM). The RTL is not modified. Each `.tcl` file is a suite that states the verdict it expects for every property.

- `props/` has the properties of one RTL module in each file, for example `ita_controller_props.sv`. A `bind` statement at the end of the file attaches them to the module.
- `system/` has the tests that `bind` cannot express: several modules connected to each other, two versions of a memory next to each other, and modules whose ports are interfaces.
- `models/` has simpler versions of some modules, see "Models".

## Running

Build FormalRNM as its README describes, then:

```sh
$> export PATH=/path/to/formalrnm/build/src:$PATH   # or set FORMALRNM=/path/to/formalrnm
$> ./tests/formal/run.sh                            # all suites, one per core
$> ./tests/formal/run.sh -j 1 controller            # one suite
$> ./tests/formal/streaming/run.sh                  # needs Verilator, see "Models"
```

`run.sh` calls `setup.sh`, which fetches the dependencies into `deps/` at the revisions of `Bender.lock`. Logs go to `logs/`. The exit code is 0 if every verdict is the expected one. With 4 cores, all suites take about 20 minutes.

## Suites

| Suite | Checks |
| :--- | :--- |
| `leaf` | ReLU, maximum, multiplexers, input register, output handshake, choice of the requantization constants, adder tree |
| `requantizer` | Result for all inputs: rounding, addend, saturation |
| `activation` | GELU against the integer model in `PyITA/gelu.py`; way of the values through the activation unit |
| `serdiv` | Quotient and remainder with 8 bits; 65280 divided by every sum of the softmax with 20 bits; handshake |
| `memory` | Latch-based register files, partial sum buffer, accumulator, weight buffer control |
| `controller` | Order of the steps, tile counters, handshakes, flow control, `busy_o`, end of every layer |
| `softmax` | Sum and maximum of a row, 8-bit quotients, no overflow of the FIFO |
| `softmax_one_tile`, `softmax_two_tiles` | Way of the sums and maxima through dividers and buffers to the right row |
| `ita` | Complete accelerator: no result is lost, latency, stable outputs. The input rules of the modules, checked inside of the accelerator |
| `linear_layer` | First results of a linear layer, from weights to output |
| `hwpe` | Input, output, and bias buffers and the fence of the HWPE wrapper |
| `mutants` | Changes the RTL in 18 places. Each time, a property must fail |

## Reading the verdicts

The helpers are in `common.tcl`:

- `proven`: holds in every cycle, without a bound (k-induction).
- `bounded`: holds in the first cycles, up to the given depth. Later cycles are not covered.
- `covered`: the scenario can happen.
- `must_fail`: has a counterexample. These are the limitations below, and the mutants.

A pass counts as a mismatch if the trigger of the property cannot occur (`VACUOUS`). A few triggers are out of reach at full size; there, the suite says so or a small array reaches them.

The names start with `a_` (assertion), `l_` (lemma), `c_` (cover), `m_` (assumption), or `e_`. An `e_` property is what a module expects of its inputs. It is an assumption when the module is checked alone, and an assertion when the module is checked inside of the accelerator (`FV_INSIDE`, see `props/fv.svh`).

A property that needs an invariant is proven in two steps. The lemmas (`l_...`) are proven first, and `USE_LEMMAS` then turns them into assumptions.

## Limitations of the design

The `must_fail` checks document these. They fail as expected, so `run.sh` reports success. If you change the design, change the check to `proven` or `bounded`.

| Where | What happens | Check |
| :--- | :--- | :--- |
| `hwpe_stream_fence` (used by `ita_hwpe_input_bias_fence`) | An input beat is used twice if it waits while the accelerator is not ready, and the bias arrives only once it is ready. A bias beat that waits for the input has the same problem. Whether the memory traffic of the complete wrapper ever leads to this order is not checked. | `hwpe`: `a_inp_used_once`, ... |
| `ita_controller` | If the bias is not valid together with the input, input and weights are accepted but not used. During the last inner tile, each such beat also takes one of the 12 places for results forever. | `controller`: `a_input_used`, `l_credits` |
| `ita_softmax` | 19 bits are too few for S = 2048, which `ita_package.sv` names as the limit: 128 groups of equal values add up to 2^19. | `softmax`: `a_sum_fits` |
| `ita_gelu` | For the input -128, PyITA computes with -127. | `activation`: `a_golden` |
| `ita_serdiv` | In the signed modes, which ITA does not use, -1/1 is 0. | `serdiv`: `a_div`, `a_rem` |
| `ita_controller` | `busy_o` stays low after `start` until the first input is accepted: the assignment in the `Idle` branch overrides the one for `start`. | `controller`: `a_busy_after_start` |
| `ita_max_finder` | Ignores half of the inputs for `ITA_N=32`. | `leaf`: `a_upper_bound` |
| `ita_weight_controller` | Counts to `S`, but a set of weights serves `M` columns. | `memory`: `a_uses_per_bank` |
| `ita_requantizer` | Shifts from 36 on read the rounding bit from outside of the product. Unsigned mode, which ITA does not use, misreads large products. | `requantizer`: `l_round`, `l_product` |

## What the proofs assume

- The configuration is stable while a layer runs, and each dimension has 1 to 15 tiles, as in the HWPE registers.
- Input and bias are valid together, as in the testbenches.
- Requantization shifts are at most 35. The GELU constants are those that PyITA can compute (`constants_ok` in `props/fv_gelu_pkg.sv`).

## What is not covered

- `e_old_sum` of `ita_softmax`, the range of the sum that the buffer returns, is not checked inside of the accelerator.
- `ita_hwpe_ctrl`, `ita_hwpe_streamer`, `ita_hwpe_engine`, and `ita_hwpe_top`.
- Results of a complete layer. The `linear_layer` suite follows the first result of a linear layer with one tile from weights to output; everything else is proven block by block.
- The softmax as a whole at full size. Its arithmetic and its flow control are proven at full size, but the way of the sums and maxima to the right row only for N = M = 4, a bounded number of cycles, and inputs without stalls. With two tiles, only one value of each group is arbitrary.
- Timing, power, and unknown values (`x`): FormalRNM works with two values.

## Models

FormalRNM cannot use some parts directly, or they make the proofs too hard. `models/` replaces them:

| Model | Replaces | Why it is valid |
| :--- | :--- | :--- |
| `fv_regfile_ff`, `regfiles_as_ff` | `ita_register_file_1w_multi_port_read` and `..._we` (clock gates and latches) | `memory` proves that they behave the same |
| `hwpe_memories_as_ff` | `register_file_1r_1w`, `hwpe_stream_fifo_scm` | `memory` proves that they behave the same |
| `streaming` | `ita_inp1_mux`, `ita_fifo_controller` (streaming operators) | `streaming/run.sh` compares them in Verilator, for every wire |
| `max_finder_any_width` | `ita_max_finder` in arrays with N = 4 | `leaf` proves the same function for N = 16 |
| `serdiv_any_latency` | `ita_serdiv` | Any latency; the softmax only passes the result on |
| `sumdotp_any_result`, `dotp_any_result` | The adder tree | Any result, so the proofs hold for the real one |
| `hci_package` | Two types of the HCI project | Not used by the checked modules |

The simulation-only code of `ita.sv` between `pragma translate_off` and `translate_on` is left out.
