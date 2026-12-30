#!/usr/bin/env bash
# Copyright 2026 ITA contributors.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Runs the formal suites of ITA with FormalRNM.
#   run.sh [-j N] [suite...]       e.g. run.sh -j 4, or run.sh controller
# FORMALRNM names the binary if it is not in the PATH.
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
export FORMALRNM=${FORMALRNM:-formalrnm}
jobs=$(nproc)
if [ "${1:-}" = -j ]; then jobs=$2; shift 2; fi
suites=("$@")
[ ${#suites[@]} -gt 0 ] || suites=(softmax_two_tiles softmax_one_tile linear_layer ita
  hwpe requantizer serdiv leaf controller softmax memory mutants activation)

command -v "$FORMALRNM" > /dev/null || { echo "formalrnm not found: add it to PATH or set FORMALRNM" >&2; exit 2; }
"$here/setup.sh" > /dev/null || exit 2
export logs=$here/logs here
mkdir -p "$logs"

run_suite() {
  local start=$SECONDS state=ok
  "$FORMALRNM" "$here/$1.tcl" > "$logs/$1.log" 2>&1 || state=FAILED
  grep -q '^SUITE' "$logs/$1.log" || state=FAILED
  printf '%-17s %-6s %5ds  %s\n' "$1" "$state" $((SECONDS - start)) "$(grep '^SUITE' "$logs/$1.log" | cut -c7-)"
  grep -a 'RESULT MISMATCH' "$logs/$1.log" | sed 's/^RESULT /    /'
  [ $state = ok ]
}
export -f run_suite
printf '%s\n' "${suites[@]}" | xargs -P "$jobs" -I{} bash -c 'run_suite {}'
status=$?
[ $status -eq 0 ] && echo "All suites as expected." || echo "Some suites differ; see $logs." >&2
exit $((status != 0))
