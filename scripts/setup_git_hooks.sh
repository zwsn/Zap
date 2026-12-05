#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

chmod +x \
    "${PROJECT_ROOT}/.githooks/pre-commit" \
    "${PROJECT_ROOT}/.githooks/post-commit" \
    "${PROJECT_ROOT}/scripts/bump_version.sh" \
    "${PROJECT_ROOT}/scripts/build_release_dmg.sh" \
    "${PROJECT_ROOT}/scripts/publish_github_release.sh" \
    "${PROJECT_ROOT}/scripts/setup_git_hooks.sh"

git -C "${PROJECT_ROOT}" config core.hooksPath .githooks
echo "Git hooks enabled (core.hooksPath = .githooks)."
