#!/usr/bin/env bash
set -euo pipefail

# Bump MARKETING_VERSION and CURRENT_PROJECT_VERSION in Zap.xcodeproj/project.xcproj
# Usage:
#   ./scripts/bump_version.sh          # increments last numeric component (e.g. 1.2 -> 1.3) & build +1
#   ./scripts/bump_version.sh 2.0      # sets MARKETING_VERSION to 2.0 & increments build +1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJ_FILE="${PROJECT_ROOT}/Zap.xcodeproj/project.xcproj"

if [[ ! -f "${PROJ_FILE}" ]]; then
    echo "Error: ${PROJ_FILE} not found" >&2
    exit 1
fi

CURRENT_MARKETING="$(awk -F '"' '/"MARKETING_VERSION":/ { print $4; exit }' "${PROJ_FILE}")"
CURRENT_BUILD="$(awk -F '"' '/"CURRENT_PROJECT_VERSION":/ { print $4; exit }' "${PROJ_FILE}")"

if [[ -z "${CURRENT_MARKETING}" || -z "${CURRENT_BUILD}" ]]; then
    echo "Error: Could not read MARKETING_VERSION or CURRENT_PROJECT_VERSION from ${PROJ_FILE}" >&2
    exit 1
fi

if [[ $# -ge 1 && -n "${1}" ]]; then
    NEXT_MARKETING="$1"
else
    # Increment the last numeric segment (e.g. 1.2 -> 1.3, 1.9 -> 1.10, 1.2.3 -> 1.2.4)
    IFS='.' read -r -a PARTS <<< "${CURRENT_MARKETING}"
    LAST_IDX=$((${#PARTS[@]} - 1))
    LAST_PART="${PARTS[$LAST_IDX]}"
    if ! [[ "${LAST_PART}" =~ ^[0-9]+$ ]]; then
        echo "Error: MARKETING_VERSION '${CURRENT_MARKETING}' does not end with a number" >&2
        exit 1
    fi
    PARTS[$LAST_IDX]=$((10#${LAST_PART} + 1))
    NEXT_MARKETING="$(IFS='.'; echo "${PARTS[*]}")"
fi

if ! [[ "${CURRENT_BUILD}" =~ ^[0-9]+$ ]]; then
    echo "Error: CURRENT_PROJECT_VERSION '${CURRENT_BUILD}' is not numeric" >&2
    exit 1
fi
NEXT_BUILD=$((10#${CURRENT_BUILD} + 1))

TMP_FILE="$(mktemp "${PROJ_FILE}.XXXXXX")"
awk -v next_mv="${NEXT_MARKETING}" -v next_bv="${NEXT_BUILD}" '
    /"MARKETING_VERSION":/ {
        sub(/"MARKETING_VERSION": "[^"]*"/, "\"MARKETING_VERSION\": \"" next_mv "\"")
    }
    /"CURRENT_PROJECT_VERSION":/ {
        sub(/"CURRENT_PROJECT_VERSION": "[^"]*"/, "\"CURRENT_PROJECT_VERSION\": \"" next_bv "\"")
    }
    { print }
' "${PROJ_FILE}" > "${TMP_FILE}"
mv "${TMP_FILE}" "${PROJ_FILE}"

echo "Bumped Zap version: ${CURRENT_MARKETING} (${CURRENT_BUILD}) -> ${NEXT_MARKETING} (${NEXT_BUILD})"
