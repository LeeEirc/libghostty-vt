#!/usr/bin/env bash

set -euo pipefail

COMMON_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
PROJECT_ROOT=$(CDPATH= cd -- "${COMMON_DIR}/../.." && pwd)

# shellcheck source=../../config/versions.env
source "${PROJECT_ROOT}/config/versions.env"

GHOSTTY_REPOSITORY=${GHOSTTY_REPOSITORY:-https://github.com/ghostty-org/ghostty.git}
CACHE_DIR=${CACHE_DIR:-${PROJECT_ROOT}/.cache}
BUILD_DIR=${BUILD_DIR:-${PROJECT_ROOT}/build}
DIST_DIR=${DIST_DIR:-${PROJECT_ROOT}/dist}
TARGETS_FILE=${TARGETS_FILE:-${PROJECT_ROOT}/config/targets.tsv}

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

note() {
    printf '==> %s\n' "$*" >&2
}

require_command() {
    command -v "$1" >/dev/null 2>&1 || die "required command not found: $1"
}

sha256_file() {
    local path=$1
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "${path}" | awk '{ print $1 }'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "${path}" | awk '{ print $1 }'
    else
        die "neither sha256sum nor shasum is available"
    fi
}

verify_sha256() {
    local expected=$1 path=$2 actual
    actual=$(sha256_file "${path}")
    if [[ ${actual} != "${expected}" ]]; then
        printf 'SHA-256 mismatch for %s: got %s, expected %s\n' \
            "${path}" "${actual}" "${expected}" >&2
        return 1
    fi
}

validate_versions() {
    [[ ${ZIG_VERSION} =~ ^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$ ]] ||
        die "ZIG_VERSION must be a release version, got: ${ZIG_VERSION}"
    [[ ${GHOSTTY_COMMIT} =~ ^[0-9a-f]{40}$ ]] ||
        die "GHOSTTY_COMMIT must be a full lowercase 40-character SHA, got: ${GHOSTTY_COMMIT}"
}

target_row() {
    local requested=$1
    awk -v target="${requested}" '
        $1 !~ /^#/ && $1 == target { print $1, $2, $3, $4, $5; found=1; exit }
        END { if (!found) exit 1 }
    ' "${TARGETS_FILE}" || die "unknown target: ${requested}"
}

list_targets() {
    awk '$1 !~ /^#/ && NF { print $1 }' "${TARGETS_FILE}"
}

short_commit() {
    printf '%s\n' "${GHOSTTY_COMMIT:0:12}"
}

release_tag() {
    printf 'ghostty-%s-zig-%s\n' "$(short_commit)" "${ZIG_VERSION}"
}

build_version() {
    # Ghostty requires -Dlib-version-string to be valid semantic versioning.
    printf '0.1.0-dev.%s+zig.%s\n' "$(short_commit)" "${ZIG_VERSION}"
}

build_root() {
    printf '%s/%s/%s\n' "${BUILD_DIR}" "$(release_tag)" "$1"
}

host_zig_key() {
    local os arch
    case "$(uname -s)" in
        Linux) os=linux ;;
        Darwin) os=macos ;;
        *) die "unsupported Zig host OS: $(uname -s)" ;;
    esac
    case "$(uname -m)" in
        x86_64|amd64) arch=x86_64 ;;
        arm64|aarch64) arch=aarch64 ;;
        *) die "unsupported Zig host architecture: $(uname -m)" ;;
    esac
    printf '%s-%s\n' "${arch}" "${os}"
}

zig_root() {
    printf '%s/zig/%s/%s\n' "${CACHE_DIR}" "${ZIG_VERSION}" "$(host_zig_key)"
}

zig_exe() {
    printf '%s/zig\n' "$(zig_root)"
}

ghostty_source() {
    printf '%s/ghostty/%s\n' "${CACHE_DIR}" "${GHOSTTY_COMMIT}"
}

shared_library() {
    local directory=$1 target_os=$2 candidate
    local -a candidates=()
    shopt -s nullglob
    if [[ ${target_os} == linux ]]; then
        candidates=("${directory}"/libghostty-vt.so.*)
    else
        candidates=("${directory}"/libghostty-vt*.dylib)
    fi
    shopt -u nullglob
    for candidate in "${candidates[@]}"; do
        if [[ -f ${candidate} && ! -L ${candidate} ]]; then
            printf '%s\n' "${candidate}"
            return 0
        fi
    done
    return 1
}

ensure_safe_managed_path() {
    local path=$1 root=$2
    [[ -n ${path} && ${path} != / && ${path} == "${root}"/* ]] ||
        die "refusing to operate on unmanaged path: ${path}"
}

validate_versions
