#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

mkdir -p -- "${DIST_DIR}"
assets=()
while IFS= read -r asset; do
    assets+=("${asset}")
done < <(find "${DIST_DIR}" -maxdepth 1 -type f -name '*.tar.gz' -exec basename {} \; | sort)
[[ ${#assets[@]} -gt 0 ]] || die "no release archives found in ${DIST_DIR}"
(
    cd "${DIST_DIR}"
    : > SHA256SUMS
    for asset in "${assets[@]}"; do
        printf '%s  %s\n' "$(sha256_file "${asset}")" "${asset}" >> SHA256SUMS
    done
)
note "wrote ${DIST_DIR}/SHA256SUMS"
