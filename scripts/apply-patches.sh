#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <ghostty-source>"
source_dir=$1
require_command git

shopt -s nullglob
patches=("${PROJECT_ROOT}"/patches/*.patch)
shopt -u nullglob
for patch in "${patches[@]}"; do
    if git -C "${source_dir}" apply --check "${patch}" 2>/dev/null; then
        note "applying Ghostty patch: $(basename -- "${patch}")"
        git -C "${source_dir}" apply "${patch}"
    elif git -C "${source_dir}" apply --reverse --check "${patch}" 2>/dev/null; then
        note "Ghostty patch already applied: $(basename -- "${patch}")"
    else
        die "Ghostty patch does not apply cleanly: ${patch}"
    fi
done
