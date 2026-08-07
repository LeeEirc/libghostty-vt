#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <target>"
package_target=$1
read -r _ zig_target target_os target_arch target_libc <<<"$(target_row "${package_target}")"
package_root=$(build_root "${package_target}")/package/libghostty-vt

require_command file

[[ -d ${package_root}/include/ghostty ]] || die "packaged headers are missing"
[[ -f ${package_root}/lib/libghostty-vt.a ]] || die "packaged static library is missing"
[[ -f ${package_root}/lib/pkgconfig/libghostty-vt.pc ]] || die "shared pkg-config module is missing"
[[ -f ${package_root}/lib/pkgconfig/libghostty-vt-static.pc ]] || die "static pkg-config module is missing"
[[ -f ${package_root}/BUILDINFO.json ]] || die "BUILDINFO.json is missing"
[[ -f ${package_root}/licenses/ghostty/LICENSE ]] || die "Ghostty license is missing"
[[ -f ${package_root}/licenses/third-party/simdutf/LICENSE-APACHE ]] || die "simdutf license is missing"

grep -Fxq 'prefix=${pcfiledir}/../..' "${package_root}/lib/pkgconfig/libghostty-vt.pc" ||
    die "pkg-config prefix is not relocatable"
if grep -R -F "${PROJECT_ROOT}" "${package_root}/lib/pkgconfig"; then
    die "pkg-config metadata leaks the build path"
fi

shared_real=$(shared_library "${package_root}/lib" "${target_os}") ||
    die "packaged shared library is missing"
file_output=$(file "${shared_real}")
case "${target_arch}" in
    amd64) [[ ${file_output} == *x86-64* ]] || die "shared library is not x86-64: ${file_output}" ;;
    arm64) [[ ${file_output} == *aarch64* || ${file_output} == *arm64* ]] || die "shared library is not arm64: ${file_output}" ;;
esac

if [[ ${target_os} == linux ]]; then
    require_command readelf
    dynamic_section=$(readelf -d "${shared_real}")
    grep -q '(SONAME)' <<<"${dynamic_section}" || die "ELF shared library has no SONAME"
    dynamic_symbols=$(readelf --dyn-syms --wide "${shared_real}")
    grep -q ' ghostty_build_info$' <<<"${dynamic_symbols}" ||
        die "ghostty_build_info is not exported"
    if [[ ${target_libc} == glibc ]]; then
        max_glibc=$(readelf --version-info "${shared_real}" |
            grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sed 's/GLIBC_//' | sort -Vu | tail -n 1)
        if [[ -n ${max_glibc} && $(printf '%s\n%s\n' "2.17" "${max_glibc}" | sort -V | tail -n 1) != 2.17 ]]; then
            die "${package_target} requires GLIBC_${max_glibc}, newer than GLIBC_2.17"
        fi
    fi
fi

if [[ ${target_os} == darwin && $(uname -s) == Darwin ]]; then
    require_command otool
    require_command nm
    load_commands=$(otool -l "${shared_real}")
    min_os=$(awk '
        $1 == "cmd" && $2 == "LC_BUILD_VERSION" { in_build=1; next }
        in_build && $1 == "minos" { print $2; exit }
    ' <<<"${load_commands}")
    [[ ${min_os} == 12.0 || ${min_os} == 12.0.0 ]] ||
        die "Darwin deployment target is ${min_os:-unknown}, expected macOS 12.0"
    install_name=$(otool -D "${shared_real}" | tail -n 1 | sed 's/^[[:space:]]*//')
    [[ ${install_name} != /* ]] ||
        die "Darwin install name is not relocatable: ${install_name}"
    darwin_symbols=$(nm -gU "${shared_real}")
    grep -q ' _ghostty_build_info$' <<<"${darwin_symbols}" ||
        die "ghostty_build_info is not exported"
fi

host_os=$(uname -s)
host_arch=$(uname -m)
if [[ ${target_os}:${target_arch}:${target_libc}:${host_os}:${host_arch} == linux:amd64:glibc:Linux:x86_64 ]]; then
    require_command cc
    require_command pkg-config
    smoke_dir=$(mktemp -d)
    trap 'rm -rf -- "${smoke_dir}"' EXIT
    export PKG_CONFIG_PATH=${package_root}/lib/pkgconfig

    cc "${PROJECT_ROOT}/tests/smoke.c" -o "${smoke_dir}/smoke-shared" \
        $(pkg-config --cflags --libs libghostty-vt)
    LD_LIBRARY_PATH=${package_root}/lib "${smoke_dir}/smoke-shared"

    cc "${PROJECT_ROOT}/tests/smoke.c" -o "${smoke_dir}/smoke-static" \
        $(pkg-config --cflags --libs libghostty-vt-static) -lm -lpthread -ldl -lrt
    "${smoke_dir}/smoke-static"

    if command -v go >/dev/null 2>&1; then
        (
            cd "${PROJECT_ROOT}/tests/cgo"
            CGO_CFLAGS=$(pkg-config --cflags libghostty-vt) \
            CGO_LDFLAGS=$(pkg-config --libs libghostty-vt) \
            LD_LIBRARY_PATH=${package_root}/lib \
            go run .
            CGO_CFLAGS=$(pkg-config --cflags libghostty-vt-static) \
            CGO_LDFLAGS="$(pkg-config --libs libghostty-vt-static) -lm -lpthread -ldl -lrt" \
            go run .
        )
    else
        note "Go is unavailable; skipping CGO smoke tests"
    fi
fi


if [[ ${target_os}:${target_arch}:${host_os}:${host_arch} == darwin:arm64:Darwin:arm64 ]]; then
    require_command cc
    require_command pkg-config
    smoke_dir=$(mktemp -d)
    trap 'rm -rf -- "${smoke_dir}"' EXIT
    export PKG_CONFIG_PATH=${package_root}/lib/pkgconfig

    cc "${PROJECT_ROOT}/tests/smoke.c" -o "${smoke_dir}/smoke-shared" \
        $(pkg-config --cflags --libs libghostty-vt)
    DYLD_LIBRARY_PATH=${package_root}/lib "${smoke_dir}/smoke-shared"

    cc "${PROJECT_ROOT}/tests/smoke.c" -o "${smoke_dir}/smoke-static" \
        $(pkg-config --cflags --libs libghostty-vt-static)
    "${smoke_dir}/smoke-static"

    if command -v go >/dev/null 2>&1; then
        (
            cd "${PROJECT_ROOT}/tests/cgo"
            CGO_CFLAGS=$(pkg-config --cflags libghostty-vt) \
            CGO_LDFLAGS=$(pkg-config --libs libghostty-vt) \
            DYLD_LIBRARY_PATH=${package_root}/lib \
            go run .
            CGO_CFLAGS=$(pkg-config --cflags libghostty-vt-static) \
            CGO_LDFLAGS=$(pkg-config --libs libghostty-vt-static) \
            go run .
        )
    else
        note "Go is unavailable; skipping CGO smoke tests"
    fi
fi

note "package checks passed: ${package_target}"
