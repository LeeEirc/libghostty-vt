#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <target>"
package_target=$1
read -r _ zig_target target_os target_arch target_libc <<<"$(target_row "${package_target}")"

require_command jq
require_command tar

strip_static_archive() {
    local archive=$1
    local output=$2
    local objcopy_tool=$3
    local zig_bin=$4
    local work_dir member member_name existing
    local -a members=()

    work_dir=$(mktemp -d "${target_root}/strip-static.XXXXXX")
    if ! (
        while IFS= read -r member; do
            [[ -n ${member} ]] || continue
            member_name=${member##*/}
            for existing in "${members[@]}"; do
                [[ ${existing} != "${member_name}" ]] ||
                    die "duplicate static archive member name: ${member_name}"
            done
            members+=("${member_name}")
        done < <("${zig_bin}" ar t "${archive}")

        ((${#members[@]} > 0)) || die "static archive is empty: ${archive}"
        "${zig_bin}" ar x "${archive}" --output "${work_dir}"
        for member_name in "${members[@]}"; do
            [[ -f ${work_dir}/${member_name} ]] ||
                die "failed to extract static archive member: ${member_name}"
            "${objcopy_tool}" --strip-debug "${work_dir}/${member_name}"
        done
        rm -f -- "${output}"
        (
            cd "${work_dir}"
            "${zig_bin}" ar rcs "${output}" "${members[@]}"
        )
    ); then
        rm -rf -- "${work_dir}"
        return 1
    fi
    rm -rf -- "${work_dir}"
}

target_root=$(build_root "${package_target}")
prefix=${target_root}/install
[[ -d ${prefix} ]] || prefix=$(${SCRIPT_DIR}/build.sh "${package_target}")

package_stage=${target_root}/package
symbols_stage=${target_root}/symbols
package_root=${package_stage}/libghostty-vt
symbols_root=${symbols_stage}/libghostty-vt-symbols
ensure_safe_managed_path "${package_stage}" "${BUILD_DIR}"
ensure_safe_managed_path "${symbols_stage}" "${BUILD_DIR}"
rm -rf -- "${package_stage}" "${symbols_stage}"
mkdir -p -- "${package_root}/lib/pkgconfig" "${symbols_root}/lib" "${DIST_DIR}"

cp -a -- "${prefix}/include" "${package_root}/include"
cp -a -- "${prefix}/lib/." "${package_root}/lib/"
for pc in "${prefix}"/share/pkgconfig/*.pc; do
    [[ -f ${pc} ]] || die "pkg-config metadata is missing from ${prefix}"
    awk 'NR == 1 { print "prefix=${pcfiledir}/../.."; next } { print }' "${pc}" > \
        "${package_root}/lib/pkgconfig/$(basename -- "${pc}")"
done

${SCRIPT_DIR}/collect-licenses.sh "${package_root}/licenses"

stripped=false
strip_mode=${STRIP_MODE:-auto}
if [[ ${target_os} == linux ]]; then
    objcopy_tool=
    case "${target_arch}:$(uname -m)" in
        amd64:x86_64|arm64:aarch64|arm64:arm64) command -v objcopy >/dev/null 2>&1 && objcopy_tool=objcopy ;;
        arm64:x86_64) command -v aarch64-linux-gnu-objcopy >/dev/null 2>&1 && objcopy_tool=aarch64-linux-gnu-objcopy ;;
    esac
    if [[ -n ${objcopy_tool} ]]; then
        zig_bin=$(zig_exe)
        shared_real=$(shared_library "${package_root}/lib" "${target_os}") ||
            die "versioned Linux shared library is missing"
        shared_name=$(basename -- "${shared_real}")
        "${objcopy_tool}" --only-keep-debug "${shared_real}" "${symbols_root}/lib/${shared_name}.debug"
        "${objcopy_tool}" --strip-debug --strip-unneeded "${shared_real}"
        (
            cd "$(dirname -- "${shared_real}")"
            "${objcopy_tool}" --add-gnu-debuglink="${symbols_root}/lib/${shared_name}.debug" "${shared_name}"
        )
        cp -- "${package_root}/lib/libghostty-vt.a" "${symbols_root}/lib/libghostty-vt.a"
        strip_static_archive \
            "${symbols_root}/lib/libghostty-vt.a" \
            "${package_root}/lib/libghostty-vt.a" \
            "${objcopy_tool}" \
            "${zig_bin}"
        stripped=true
    fi
elif [[ ${target_os} == darwin && $(uname -s) == Darwin ]]; then
    require_command dsymutil
    shared_real=$(shared_library "${package_root}/lib" "${target_os}") ||
        die "versioned Darwin shared library is missing"
    shared_name=$(basename -- "${shared_real}")
    dsymutil "${shared_real}" -o "${symbols_root}/lib/${shared_name}.dSYM"
    strip -S "${shared_real}"
    cp -- "${package_root}/lib/libghostty-vt.a" "${symbols_root}/lib/libghostty-vt.a"
    strip -S "${package_root}/lib/libghostty-vt.a"
    stripped=true
fi

if [[ ${stripped} != true ]]; then
    if [[ ${strip_mode} == require ]]; then
        die "no native/cross symbol tool is available for ${package_target}"
    fi
    note "no symbol tool for ${package_target}; keeping libraries unstripped"
    cp -- "${package_root}/lib/libghostty-vt.a" "${symbols_root}/lib/libghostty-vt.a"
    shared_real=$(shared_library "${package_root}/lib" "${target_os}") ||
        die "shared library is missing"
    cp -- "${shared_real}" "${symbols_root}/lib/$(basename -- "${shared_real}")"
fi

built_at=$(date -u '+%Y-%m-%dT%H:%M:%SZ')
jq -n \
    --arg schema_version "1" \
    --arg package "libghostty-vt" \
    --arg release_tag "$(release_tag)" \
    --arg ghostty_repository "${GHOSTTY_REPOSITORY}" \
    --arg ghostty_commit "${GHOSTTY_COMMIT}" \
    --arg zig_version "${ZIG_VERSION}" \
    --arg target "${package_target}" \
    --arg zig_target "${zig_target}" \
    --arg os "${target_os}" \
    --arg arch "${target_arch}" \
    --arg libc "${target_libc}" \
    --arg optimize "ReleaseFast" \
    --arg cpu "baseline" \
    --arg built_at "${built_at}" \
    --argjson stripped "${stripped}" \
    '{
        schema_version: ($schema_version | tonumber),
        package: $package,
        release_tag: $release_tag,
        ghostty: { repository: $ghostty_repository, commit: $ghostty_commit },
        zig_version: $zig_version,
        target: $target,
        zig_target: $zig_target,
        os: $os,
        arch: $arch,
        libc: $libc,
        optimize: $optimize,
        cpu: $cpu,
        stripped: $stripped,
        built_at: $built_at
    }' > "${package_root}/BUILDINFO.json"
cp -- "${package_root}/BUILDINFO.json" "${symbols_root}/BUILDINFO.json"

asset_base=libghostty-vt-$(short_commit)-zig-${ZIG_VERSION}-${package_target}
asset=${DIST_DIR}/${asset_base}.tar.gz
symbols_asset=${DIST_DIR}/${asset_base}.symbols.tar.gz
rm -f -- "${asset}" "${symbols_asset}"
tar -C "${package_stage}" -czf "${asset}" libghostty-vt
tar -C "${symbols_stage}" -czf "${symbols_asset}" libghostty-vt-symbols

note "packaged ${package_target}: ${asset}"
printf '%s\n%s\n' "${asset}" "${symbols_asset}"
