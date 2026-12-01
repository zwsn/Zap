#!/usr/bin/env bash
set -euo pipefail

# Build Zap (Release) and package it into dist/release_<version>.dmg
# Usage:
#   ./scripts/build_release_dmg.sh            # uses MARKETING_VERSION from Xcode project
#   ./scripts/build_release_dmg.sh 1.0.1      # overrides MARKETING_VERSION for this build

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECT_PATH="${PROJECT_ROOT}/Zap.xcodeproj"
SCHEME="Zap"
CONFIGURATION="Release"
OUT_DIR="${OUT_DIR:-${PROJECT_ROOT}/dist}"

# Determine version (CLI arg overrides project MARKETING_VERSION)
EXTRA_BUILD_ARGS=()
if [[ $# -ge 1 && -n "${1}" ]]; then
    VERSION="$1"
    EXTRA_BUILD_ARGS+=("MARKETING_VERSION=${VERSION}")
else
    VERSION="$(xcodebuild -project "${PROJECT_PATH}" -scheme "${SCHEME}" -configuration "${CONFIGURATION}" -showBuildSettings 2>/dev/null \
        | awk -F ' = ' '/^[[:space:]]*MARKETING_VERSION = / { print $2; exit }')"
    VERSION="${VERSION:-1.0}"
fi

WORK_DIR="$(mktemp -d -t zap-release-XXXXXX)"
DERIVED_DATA="${WORK_DIR}/DerivedData"
STAGING_DIR="${WORK_DIR}/dmg-staging"
BUILD_LOG="${WORK_DIR}/xcodebuild.log"
OUTPUT_DMG="${OUT_DIR}/release_${VERSION}.dmg"

cleanup() {
    rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

echo "==> Building ${SCHEME} v${VERSION} (${CONFIGURATION})..."
if ! xcodebuild \
    -project "${PROJECT_PATH}" \
    -scheme "${SCHEME}" \
    -configuration "${CONFIGURATION}" \
    -destination "platform=macOS,arch=arm64" \
    -derivedDataPath "${DERIVED_DATA}" \
    clean build \
    ${EXTRA_BUILD_ARGS[@]+"${EXTRA_BUILD_ARGS[@]}"} \
    >"${BUILD_LOG}" 2>&1; then
    echo "Error: xcodebuild failed. Last 40 lines:" >&2
    tail -n 40 "${BUILD_LOG}" >&2
    exit 1
fi

APP_PATH="${DERIVED_DATA}/Build/Products/${CONFIGURATION}/${SCHEME}.app"
if [[ ! -d "${APP_PATH}" ]]; then
    echo "Error: Built app not found at ${APP_PATH}" >&2
    exit 1
fi

echo "==> Staging DMG contents..."
mkdir -p "${STAGING_DIR}" "${OUT_DIR}"
cp -R "${APP_PATH}" "${STAGING_DIR}/"
ln -s /Applications "${STAGING_DIR}/Applications"

rm -f "${OUTPUT_DMG}"

echo "==> Creating ${OUTPUT_DMG}..."
hdiutil create \
    -volname "Zap ${VERSION}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "${OUTPUT_DMG}" >/dev/null

DMG_SIZE="$(du -sh "${OUTPUT_DMG}" | awk '{print $1}')"
DMG_SHA256="$(shasum -a 256 "${OUTPUT_DMG}" | awk '{print $1}')"

echo ""
echo "Release DMG created successfully:"
echo "  File:   ${OUTPUT_DMG}"
echo "  Size:   ${DMG_SIZE}"
echo "  SHA256: ${DMG_SHA256}"
