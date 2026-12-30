#!/usr/bin/env bash
# Copyright 2026 ITA contributors.
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
#
# Fetches the RTL dependencies that the proofs need, at the revisions pinned in Bender.lock.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
lock=$here/../../Bender.lock
deps=${ITA_FORMAL_DEPS:-$here/deps}
mkdir -p "$deps"

for name in common_cells tech_cells_generic hwpe-stream scm; do
  read -r rev url < <(awk -v pkg="  $name:" '
    $0 == pkg          { found = 1; next }
    found && /revision:/ { rev = $2 }
    found && /Git:/      { print rev, $2; exit }' "$lock")
  dir=$deps/$name
  if [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null)" = "$rev" ] &&
     [ "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" = "$dir" ]; then
    echo "$name: $rev"
    continue
  fi
  echo "$name: fetching $rev"
  [ -d "$dir/.git" ] || git init -q "$dir"
  git -C "$dir" fetch -q --depth 1 "$url" "$rev"
  git -C "$dir" checkout -q --detach FETCH_HEAD
done
