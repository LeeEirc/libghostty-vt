#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

[[ $# -eq 4 ]] || {
    printf 'usage: %s <event-name> <ref-name> <zig-override> <ghostty-override>\n' "$0" >&2
    exit 2
}
event_name=$1
ref_name=$2
zig_override=$3
ghostty_override=$4

if [[ ${event_name} == workflow_dispatch ]]; then
    [[ -z ${zig_override} ]] || export ZIG_VERSION=${zig_override}
    [[ -z ${ghostty_override} ]] || export GHOSTTY_COMMIT=${ghostty_override}
elif [[ ${event_name} != push ]]; then
    printf 'error: unsupported release event: %s\n' "${event_name}" >&2
    exit 1
fi

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
expected_tag=$(release_tag)
if [[ ${event_name} == push && ${ref_name} != "${expected_tag}" ]]; then
    die "pushed tag ${ref_name} does not match configured ${expected_tag}"
fi

output=${GITHUB_OUTPUT:-/dev/stdout}
{
    printf 'zig_version=%s\n' "${ZIG_VERSION}"
    printf 'ghostty_commit=%s\n' "${GHOSTTY_COMMIT}"
    printf 'short_commit=%s\n' "$(short_commit)"
    printf 'release_tag=%s\n' "${expected_tag}"
} >> "${output}"
