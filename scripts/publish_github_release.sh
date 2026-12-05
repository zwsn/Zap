#!/usr/bin/env bash
set -euo pipefail

# Push current branch + tag to GitHub and create/update a GitHub Release with dist/release_<version>.dmg
# Usage:
#   ./scripts/publish_github_release.sh            # uses MARKETING_VERSION from project.xcproj
#   ./scripts/publish_github_release.sh 1.5        # explicit version

export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin:${PATH:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJ_FILE="${PROJECT_ROOT}/Zap.xcodeproj/project.xcproj"
GITHUB_REMOTE="${GITHUB_REMOTE:-github}"
GITHUB_REPO="${GITHUB_REPO:-zwsn/Zap}"

if ! command -v gh >/dev/null 2>&1; then
    echo "[publish_github_release] gh CLI not found; skipping GitHub release." >&2
    exit 0
fi

if ! git -C "${PROJECT_ROOT}" remote get-url "${GITHUB_REMOTE}" >/dev/null 2>&1; then
    echo "[publish_github_release] Remote '${GITHUB_REMOTE}' not configured; skipping GitHub release." >&2
    exit 0
fi

if [[ $# -ge 1 && -n "${1}" ]]; then
    VERSION="$1"
else
    VERSION="$(awk -F '"' '/"MARKETING_VERSION":/ { print $4; exit }' "${PROJ_FILE}")"
fi

if [[ -z "${VERSION}" ]]; then
    echo "[publish_github_release] Error: Could not determine version." >&2
    exit 1
fi

TAG="v${VERSION}"
DMG_PATH="${PROJECT_ROOT}/dist/release_${VERSION}.dmg"

if [[ ! -f "${DMG_PATH}" ]]; then
    echo "[publish_github_release] Error: DMG not found at ${DMG_PATH}" >&2
    exit 1
fi

BRANCH="$(git -C "${PROJECT_ROOT}" rev-parse --abbrev-ref HEAD)"
SHA256="$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')"
COMMIT_SUBJECT="$(git -C "${PROJECT_ROOT}" log -1 --pretty=%s)"

echo "==> Pushing ${BRANCH} to ${GITHUB_REMOTE}..."
git -C "${PROJECT_ROOT}" push "${GITHUB_REMOTE}" "${BRANCH}"

echo "==> Tagging ${TAG} and pushing tag to ${GITHUB_REMOTE}..."
git -C "${PROJECT_ROOT}" tag -f -a "${TAG}" -m "Zap ${TAG}: ${COMMIT_SUBJECT}"
git -C "${PROJECT_ROOT}" push -f "${GITHUB_REMOTE}" "refs/tags/${TAG}"

NOTES_BODY="### Changes
- ${COMMIT_SUBJECT}

### Checksum
- \`release_${VERSION}.dmg\` SHA-256: \`${SHA256}\`

### First-Launch Note (macOS Gatekeeper)
Zap is currently self-signed. If macOS reports that Zap cannot be opened, run:
\`\`\`bash
xattr -cr /Applications/Zap.app
\`\`\`"

if gh release view "${TAG}" --repo "${GITHUB_REPO}" >/dev/null 2>&1; then
    echo "==> Updating existing GitHub Release ${TAG}..."
    gh release upload "${TAG}" "${DMG_PATH}" --clobber --repo "${GITHUB_REPO}"
    gh release edit "${TAG}" --title "Zap ${TAG}" --notes "${NOTES_BODY}" --repo "${GITHUB_REPO}"
else
    echo "==> Creating GitHub Release ${TAG}..."
    gh release create "${TAG}" "${DMG_PATH}" \
        --repo "${GITHUB_REPO}" \
        --title "Zap ${TAG}" \
        --notes "${NOTES_BODY}" \
        --latest
fi

echo "==> Published GitHub Release: https://github.com/${GITHUB_REPO}/releases/tag/${TAG}"
