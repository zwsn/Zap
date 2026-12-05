# Zap Repository Rules & Guidelines

## 1. Mandatory README Sync Rule
- **Whenever any code or configuration change adds, removes, or modifies anything documented in `README.md`** (including features, keyboard shortcuts, settings tabs/options, default web search rules, supported macOS version, installation steps, update behavior, or UI screenshots), **you MUST update `README.md` in the same commit** so documentation never drifts from the implementation.
- Keep `README.md` in **English** as the primary language.

## 2. Versioning & Release Automation (Git Hooks)
- Enable repository hooks once after cloning:
  ```bash
  ./scripts/setup_git_hooks.sh
  ```
- **`.githooks/pre-commit`**: Automatically increments `MARKETING_VERSION` (last numeric segment, e.g. `1.4 -> 1.5`) and `CURRENT_PROJECT_VERSION` (`+1`) in `Zap.xcodeproj/project.xcproj` and stages it (skipped if `MARKETING_VERSION` was already updated manually or `SKIP_AUTO_BUMP=1`).
- **`.githooks/post-commit`**: Automatically builds `dist/release_<version>.dmg` via `./scripts/build_release_dmg.sh` and publishes a new GitHub Release with the DMG attached via `./scripts/publish_github_release.sh` (set `SKIP_RELEASE_DMG=1` or `SKIP_GITHUB_RELEASE=1` to skip when needed).

## 3. Dual Remotes
- `origin`: Private LAN NAS Forgejo (`ssh://git@NaChoNAS.local:2222/h3r4/Zap.git`)
- `github`: Public GitHub repository (`https://github.com/zwsn/Zap.git`)

## 4. Verification Before Commit
- Run unit tests before committing core logic changes:
  ```bash
  xcodebuild -project Zap.xcodeproj -scheme Zap -configuration Debug -destination "platform=macOS,arch=arm64" test
  ```
