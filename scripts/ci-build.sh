#!/usr/bin/env bash

set -euo pipefail

[[ $# -eq 1 ]] || {
    printf 'usage: %s <target>\n' "$0" >&2
    exit 2
}
target=$1
log_file=${RUNNER_TEMP:-/tmp}/libghostty-vt-${target}.log

set +e
make package TARGET="${target}" 2>&1 | tee "${log_file}"
status=${PIPESTATUS[0]}
set -e

if [[ ${status} -ne 0 ]]; then
    message=$(tr '\r' '\n' < "${log_file}" | tail -c 6000)
    message=${message//'%'/'%25'}
    message=${message//$'\r'/'%0D'}
    message=${message//$'\n'/'%0A'}
    printf '::error title=Build failed (%s)::%s\n' "${target}" "${message}"
    exit "${status}"
fi
