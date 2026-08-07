#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <destination>"
destination=$1
source_dir=$(ghostty_source)
zig_dir=$(zig_root)
package_cache=${CACHE_DIR}/zig-global/p

require_command curl
require_command sha256sum

[[ -f ${source_dir}/LICENSE ]] || die "Ghostty LICENSE is missing; run make fetch/build first"
[[ -f ${zig_dir}/LICENSE ]] || die "Zig LICENSE is missing; run make bootstrap/build first"

mkdir -p \
    "${destination}/ghostty" \
    "${destination}/third-party/zig" \
    "${destination}/third-party/llvm" \
    "${destination}/third-party/uucode" \
    "${destination}/third-party/highway" \
    "${CACHE_DIR}/downloads/licenses"

cp -- "${source_dir}/LICENSE" "${destination}/ghostty/LICENSE"
cp -- "${zig_dir}/LICENSE" "${destination}/third-party/zig/LICENSE"

for llvm_license in libcxx libcxxabi libunwind; do
    path=${zig_dir}/lib/${llvm_license}/LICENSE.TXT
    [[ -f ${path} ]] || die "LLVM license missing from Zig distribution: ${path}"
    cp -- "${path}" "${destination}/third-party/llvm/${llvm_license}-LICENSE.TXT"
done

uucode_hash=$(awk '
    /\/\/ jacobsandlund\/uucode/ { found=1; next }
    found && /\.hash =/ { gsub(/[",]/, "", $3); print $3; exit }
' "${source_dir}/build.zig.zon")
[[ -n ${uucode_hash} ]] || die "could not resolve uucode package hash"
uucode_dir=${package_cache}/${uucode_hash}
[[ -f ${uucode_dir}/LICENSE.md ]] || die "uucode license missing from Zig package cache"
cp -- "${uucode_dir}/LICENSE.md" "${destination}/third-party/uucode/LICENSE.md"

highway_hash=$(awk '
    /\/\/ google\/highway/ { found=1; next }
    found && /\.hash =/ { gsub(/[",]/, "", $3); print $3; exit }
' "${source_dir}/pkg/highway/build.zig.zon")
[[ -n ${highway_hash} ]] || die "could not resolve highway package hash"
highway_dir=${package_cache}/${highway_hash}
[[ -f ${highway_dir}/LICENSE ]] || die "highway license missing from Zig package cache"
cp -- "${highway_dir}/LICENSE" "${destination}/third-party/highway/LICENSE"
if [[ -f ${highway_dir}/LICENSE-BSD3 ]]; then
    cp -- "${highway_dir}/LICENSE-BSD3" "${destination}/third-party/highway/LICENSE-BSD3"
fi

while read -r component filename expected_sha url; do
    [[ -n ${component} && ${component:0:1} != '#' ]] || continue
    cached=${CACHE_DIR}/downloads/licenses/${expected_sha}
    if [[ ! -f ${cached} ]] ||
        ! printf '%s  %s\n' "${expected_sha}" "${cached}" | sha256sum --check --status; then
        note "downloading ${component}/${filename} license"
        partial=${cached}.partial
        curl --fail --location --retry 5 --retry-all-errors --output "${partial}" "${url}"
        printf '%s  %s\n' "${expected_sha}" "${partial}" | sha256sum --check --status ||
            die "license checksum mismatch: ${component}/${filename}"
        mv -- "${partial}" "${cached}"
    fi
    mkdir -p -- "${destination}/third-party/${component}"
    cp -- "${cached}" "${destination}/third-party/${component}/${filename}"
done < "${PROJECT_ROOT}/config/remote-licenses.tsv"

