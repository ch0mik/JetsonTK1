#!/usr/bin/env bash
set -euo pipefail
config=${1:?expected kernel configuration}
shift
for fragment in "$@"; do
  while IFS='=' read -r option mode; do
    [[ $option == CONFIG_* ]] || continue
    # Preserve a built-in driver when the profile only requires a module.
    if grep -Fxq "$option=y" "$config"; then continue; fi
    if [[ $mode == m ]] && grep -Fxq "$option=m" "$config"; then continue; fi
    echo "Missing kernel option $option=$mode from $fragment" >&2
    exit 1
  done < "$fragment"
done
