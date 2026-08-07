#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

require_command sha256sum
mkdir -p -- "${DIST_DIR}"
mapfile -t assets < <(find "${DIST_DIR}" -maxdepth 1 -type f -name '*.tar.gz' -printf '%f\n' | sort)
[[ ${#assets[@]} -gt 0 ]] || die "no release archives found in ${DIST_DIR}"
(
    cd "${DIST_DIR}"
    sha256sum "${assets[@]}" > SHA256SUMS
)
note "wrote ${DIST_DIR}/SHA256SUMS"

