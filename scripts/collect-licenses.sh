#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <destination>"
destination=$1
source_dir=$(ghostty_source)
zig_dir=$(zig_root)
package_cache=${CACHE_DIR}/zig-pkg

require_command curl
require_command jq

[[ -f ${source_dir}/LICENSE ]] || die "Ghostty LICENSE is missing; run make fetch/build first"
[[ -f ${zig_dir}/LICENSE ]] || die "Zig LICENSE is missing; run make bootstrap/build first"

mkdir -p \
    "${destination}/ghostty" \
    "${destination}/third-party/zig" \
    "${destination}/third-party/llvm" \
    "${CACHE_DIR}/downloads/licenses"

cp -- "${source_dir}/LICENSE" "${destination}/ghostty/LICENSE"
cp -- "${zig_dir}/LICENSE" "${destination}/third-party/zig/LICENSE"

for llvm_license in libcxx libcxxabi libunwind; do
    path=${zig_dir}/lib/${llvm_license}/LICENSE.TXT
    [[ -f ${path} ]] || die "LLVM license missing from Zig distribution: ${path}"
    cp -- "${path}" "${destination}/third-party/llvm/${llvm_license}-LICENSE.TXT"
done

# Use the same linked dependencies as the pinned libghostty-vt source.
linked=$(jq -er '.third_party[] | select(.use == "linked") |
    [.name, .kind, (.hash // .path)] | @tsv' "${source_dir}/deps/libghostty-vt-third-party.json")
while read -r component kind location; do
    case "${kind}" in
        zig-package) directory=${package_cache}/${location} ;;
        vendored) directory=${source_dir}/${location} ;;
        *) die "unknown dependency kind for ${component}: ${kind}" ;;
    esac
    mkdir -p -- "${destination}/third-party/${component}"
    cp -- "${directory}"/LICENSE* "${destination}/third-party/${component}/"
done <<<"${linked}"

while read -r component filename expected_sha url; do
    [[ -n ${component} && ${component:0:1} != '#' ]] || continue
    cached=${CACHE_DIR}/downloads/licenses/${expected_sha}
    if [[ ! -f ${cached} ]] || ! verify_sha256 "${expected_sha}" "${cached}"; then
        note "downloading ${component}/${filename} license"
        partial=${cached}.partial
        curl --fail --location --retry 5 --retry-all-errors --output "${partial}" "${url}"
        verify_sha256 "${expected_sha}" "${partial}" ||
            die "license checksum mismatch: ${component}/${filename}"
        mv -- "${partial}" "${cached}"
    fi
    mkdir -p -- "${destination}/third-party/${component}"
    cp -- "${cached}" "${destination}/third-party/${component}/${filename}"
done < "${PROJECT_ROOT}/config/remote-licenses.tsv"
