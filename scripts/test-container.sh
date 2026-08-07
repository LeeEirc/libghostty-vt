#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

[[ $# -eq 1 ]] || die "usage: $0 <target>"
package_target=$1
read -r _ _ target_os target_arch target_libc <<<"$(target_row "${package_target}")"
[[ ${target_os} == linux ]] || die "container tests only support Linux packages"

require_command docker
package_root=$(build_root "${package_target}")/package/libghostty-vt
[[ -d ${package_root} ]] || die "package staging directory is missing; run make package TARGET=${package_target}"

case "${target_arch}" in
    amd64) platform=linux/amd64 ;;
    arm64) platform=linux/arm64 ;;
    *) die "unsupported container architecture: ${target_arch}" ;;
esac

if [[ ${target_libc} == glibc ]]; then
    case "${target_arch}" in
        amd64) image=quay.io/pypa/manylinux2014_x86_64 ;;
        arm64) image=quay.io/pypa/manylinux2014_aarch64 ;;
    esac
    shell=/bin/bash
    setup=:
else
    image=alpine:3.20
    shell=/bin/sh
    setup='apk add --no-cache build-base pkgconf'
fi

note "testing ${package_target} in ${image} (${platform})"
if ! docker run --rm --platform "${platform}" \
    -v "${package_root}:/opt/libghostty-vt:ro" \
    -v "${PROJECT_ROOT}/tests:/opt/tests:ro" \
    -e SETUP="${setup}" \
    "${image}" "${shell}" -ec '
        ${SETUP}
        export PKG_CONFIG_PATH=/opt/libghostty-vt/lib/pkgconfig
        cc /opt/tests/smoke.c -o /tmp/smoke-shared \
            $(pkg-config --cflags --libs libghostty-vt)
        LD_LIBRARY_PATH=/opt/libghostty-vt/lib /tmp/smoke-shared
        cc /opt/tests/smoke.c -o /tmp/smoke-static \
            $(pkg-config --cflags --libs libghostty-vt-static) -lm -lpthread -ldl -lrt
        /tmp/smoke-static
    '; then
    if [[ ${target_arch} == arm64 && $(uname -m) != aarch64 && $(uname -m) != arm64 ]]; then
        die "arm64 container failed; install/register QEMU binfmt and retry"
    fi
    die "container smoke test failed for ${package_target}"
fi

note "container smoke tests passed: ${package_target}"

