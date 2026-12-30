#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Checks models/streaming.sv against the two modules of ITA that FormalRNM cannot read.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
rtl=$here/../../../src
deps=${ITA_FORMAL_DEPS:-$here/../deps}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
verilator --binary --timing -Wno-fatal -Wno-lint -DSTREAMING_TB --Mdir "$work" --top-module streaming_tb \
  "$deps/common_cells/src/cf_math_pkg.sv" "$rtl/ita_package.sv" "$rtl/ita_inp1_mux.sv" \
  "$rtl/ita_fifo_controller.sv" "$here/../models/streaming.sv" "$here/streaming_tb.sv" > "$work/build.log" 2>&1 ||
  { cat "$work/build.log"; exit 1; }
"$work/Vstreaming_tb"
