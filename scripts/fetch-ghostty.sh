#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command git

mirror=${CACHE_DIR}/git/ghostty.git
source_dir=$(ghostty_source)

if [[ -d ${source_dir} ]] &&
    actual=$(git -C "${source_dir}" rev-parse HEAD 2>/dev/null) &&
    [[ ${actual} == "${GHOSTTY_COMMIT}" ]]; then
    "${SCRIPT_DIR}/apply-patches.sh" "${source_dir}"
    note "using cached Ghostty ${GHOSTTY_COMMIT}"
    printf '%s\n' "${source_dir}"
    exit 0
fi

mkdir -p -- "$(dirname -- "${mirror}")" "$(dirname -- "${source_dir}")"
if [[ ! -d ${mirror} ]]; then
    note "creating Ghostty source cache"
    git clone --quiet --bare --filter=blob:none "${GHOSTTY_REPOSITORY}" "${mirror}"
fi

actual_url=$(git -C "${mirror}" remote get-url origin)
[[ ${actual_url} == "${GHOSTTY_REPOSITORY}" ]] ||
    die "cached Ghostty remote is ${actual_url}, expected ${GHOSTTY_REPOSITORY}"

note "fetching Ghostty commit ${GHOSTTY_COMMIT}"
git -C "${mirror}" fetch --quiet --force --depth=1 origin "${GHOSTTY_COMMIT}"
fetched=$(git -C "${mirror}" rev-parse FETCH_HEAD)
[[ ${fetched} == "${GHOSTTY_COMMIT}" ]] ||
    die "Ghostty fetch resolved to ${fetched}, expected ${GHOSTTY_COMMIT}"

if [[ -e ${source_dir} ]]; then
    ensure_safe_managed_path "${source_dir}" "${CACHE_DIR}"
    git -C "${mirror}" worktree remove --force "${source_dir}" 2>/dev/null ||
        rm -rf -- "${source_dir}"
fi
git -C "${mirror}" worktree prune
git -C "${mirror}" worktree add --quiet --detach "${source_dir}" "${GHOSTTY_COMMIT}"

checked_out=$(git -C "${source_dir}" rev-parse HEAD)
[[ ${checked_out} == "${GHOSTTY_COMMIT}" ]] ||
    die "checked out Ghostty commit is ${checked_out}, expected ${GHOSTTY_COMMIT}"
"${SCRIPT_DIR}/apply-patches.sh" "${source_dir}"
note "checked out Ghostty ${GHOSTTY_COMMIT}: ${source_dir}"
printf '%s\n' "${source_dir}"
