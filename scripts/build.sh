#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <target>"
package_target=$1
read -r _ zig_target target_os target_arch target_libc <<<"$(target_row "${package_target}")"

zig_bin=$(${SCRIPT_DIR}/bootstrap.sh)
source_dir=$(${SCRIPT_DIR}/fetch-ghostty.sh)
target_root=$(build_root "${package_target}")
prefix=${target_root}/install

mkdir -p -- "${target_root}" "${CACHE_DIR}/zig-global" "${CACHE_DIR}/zig-local/${package_target}"
note "building ${package_target} (${zig_target})"
(
    cd "${source_dir}"
    "${zig_bin}" build \
        --prefix "${prefix}" \
        --global-cache-dir "${CACHE_DIR}/zig-global" \
        --cache-dir "${CACHE_DIR}/zig-local/${package_target}" \
        -Dtarget="${zig_target}" \
        -Dcpu=baseline \
        -Doptimize=ReleaseFast \
        -Dapp-runtime=none \
        -Demit-lib-vt=true \
        -Demit-xcframework=false \
        -Dsentry=false \
        -Di18n=false \
        -Dsimd=true \
        -Dlib-version-string="$(build_version)"
)

[[ -d ${prefix}/include/ghostty ]] || die "Ghostty headers were not installed"
[[ -f ${prefix}/lib/libghostty-vt.a ]] || die "Ghostty static library was not installed"
find "${prefix}/lib" -maxdepth 1 -type f \( \
    -name 'libghostty-vt*.so*' -o -name 'libghostty-vt*.dylib' \
\) | grep -q . ||
    die "Ghostty shared library was not installed"

note "built ${package_target}: ${prefix}"
printf '%s\n' "${prefix}"
