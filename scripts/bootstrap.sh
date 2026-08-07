#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command curl
require_command jq
require_command sha256sum
require_command tar

zig_dir=$(zig_root)
zig_bin=$(zig_exe)
if [[ -x ${zig_bin} ]] && [[ $(${zig_bin} version) == "${ZIG_VERSION}" ]]; then
    note "using cached Zig ${ZIG_VERSION}: ${zig_bin}"
    printf '%s\n' "${zig_bin}"
    exit 0
fi

host_key=$(host_zig_key)
download_dir=${CACHE_DIR}/downloads/zig
archive=${download_dir}/zig-${host_key}-${ZIG_VERSION}.tar.xz
index_tmp=$(mktemp)
staging=
cleanup() {
    rm -f -- "${index_tmp}"
    if [[ -n ${staging} && -d ${staging} ]]; then
        ensure_safe_managed_path "${staging}" "${CACHE_DIR}"
        rm -rf -- "${staging}"
    fi
}
trap cleanup EXIT

mkdir -p -- "${download_dir}" "${CACHE_DIR}/tmp" "$(dirname -- "${zig_dir}")"
note "reading Zig ${ZIG_VERSION} metadata from ziglang.org"
curl --fail --location --retry 5 --retry-all-errors \
    --output "${index_tmp}" https://ziglang.org/download/index.json

url=$(jq -er --arg version "${ZIG_VERSION}" --arg host "${host_key}" \
    '.[$version][$host].tarball' "${index_tmp}") ||
    die "Zig ${ZIG_VERSION} has no official ${host_key} archive"
sha256=$(jq -er --arg version "${ZIG_VERSION}" --arg host "${host_key}" \
    '.[$version][$host].shasum' "${index_tmp}") ||
    die "Zig ${ZIG_VERSION} metadata has no SHA-256 for ${host_key}"

if [[ ! -f ${archive} ]] || ! printf '%s  %s\n' "${sha256}" "${archive}" | sha256sum --check --status; then
    note "downloading ${url}"
    archive_tmp=${archive}.partial
    curl --fail --location --retry 5 --retry-all-errors \
        --output "${archive_tmp}" "${url}"
    printf '%s  %s\n' "${sha256}" "${archive_tmp}" | sha256sum --check --status ||
        die "Zig archive checksum mismatch"
    mv -- "${archive_tmp}" "${archive}"
fi

staging=$(mktemp -d "${CACHE_DIR}/tmp/zig.XXXXXX")
tar -xJf "${archive}" --strip-components=1 -C "${staging}"
[[ $(${staging}/zig version) == "${ZIG_VERSION}" ]] ||
    die "downloaded Zig executable reports an unexpected version"

if [[ -e ${zig_dir} ]]; then
    ensure_safe_managed_path "${zig_dir}" "${CACHE_DIR}"
    rm -rf -- "${zig_dir}"
fi
mv -- "${staging}" "${zig_dir}"
staging=
note "installed Zig ${ZIG_VERSION}: ${zig_bin}"
printf '%s\n' "${zig_bin}"

