# Hopboard Open-Source Adoption, Distribution, and Codex for OSS Plan

**Authoritative plan path:** `docs/plans/oss-adoption-and-distribution-plan.md`  
**Repository:** `https://github.com/Azrinfreeman/hopboard`  
**Website:** `https://azrinfreeman.github.io/hopboard/`

## Outcome

Turn Hopboard from a solo-maintained repository (0 stars, 0 open issues, 42% GitHub Community Profile, unsigned Windows installer, no automated PR CI) into a contributor-ready, easily installable Windows/Android open-source project with verified external adoption—supporting a strong application to OpenAI's **Codex for Open Source** (`https://openai.com/form/codex-for-oss/`).

### Acceptance Criteria

1. **Community readiness (Phase 1):** GitHub Community Profile reaches 100% (`LICENSE`, `README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, issue templates, PR template), `CHANGELOG.md` tracks all published tags (`v0.1.2`–`v0.3.2`), PR/push CI runs `flutter analyze`, `flutter test --exclude-tags large`, and `flutter build windows --release`, docs match verified test/version numbers, and 4–6 scoped `good first issue` tickets exist.
2. **Windows package managers (Phase 2):** `Azrinfreeman.Hopboard` is merged in `microsoft/winget-pkgs` and installs/uninstalls cleanly; `Azrinfreeman/scoop-bucket` provides a working `hopboard` manifest with `checkver`/`autoupdate`.
3. **Consistent maintenance (Phase 3):** `v0.3.3` ships with a CRT-bundled versioned portable ZIP, verified `0.3.2` → `0.3.3` signed in-app update, updated Android preview parity/notes, and submitted SignPath Foundation application.
4. **Staged distribution (Phase 4):** Public launch happens **alongside `v0.3.3`** across AlternativeTo, YouTube, Show HN, Reddit, and DEV.to with working WinGet/direct downloads.
5. **Adoption evidence & Codex for OSS application (Phase 5):** Bi-weekly GitHub traffic/download snapshots, real user feedback converted into issues/PRs, and an honest Codex for Open Source application grounded in observed usage and security-critical workflows.

## Decisions

| Question | Decision | Decided by | Date |
| --- | --- | --- | --- |
| WinGet Package ID | `Azrinfreeman.Hopboard` | User | 2026-12-15 |
| Public launch timing | Wait and launch alongside `v0.3.3` (adds CRT-bundled portable ZIP, verified in-app update, updated Android APK) | User | 2026-12-15 |
| Execution start | Start Phase 1 immediately in `Azrinfreeman/hopboard` | User | 2026-12-15 |
| Telemetry | Do not add in-app analytics or telemetry; use GitHub release/traffic metrics and community feedback only | Plan constraint | 2026-12-15 |

## Boundaries

- **Hopboard only:** ScreenPace is out of scope for this repository plan (though `Azrinfreeman/scoop-bucket` can later host both).
- **No unverified claims:** Do not claim SignPath Authenticode approval, Codex for OSS acceptance, or `ScoopInstaller/Extras` inclusion before they occur.
- **No auto-push/public mutations without owner confirmation:** Local Phase 1 files are committed/pushed and remote GitHub settings (Discussions, Private Vulnerability Reporting, `good first issue` creation) are applied only with owner authorization.

## Implementation Phases

### Phase 1: Repository & Community Readiness

- Add [CONTRIBUTING.md](../../CONTRIBUTING.md), [SECURITY.md](../../SECURITY.md), [CODE_OF_CONDUCT.md](../../CODE_OF_CONDUCT.md), and [CHANGELOG.md](../../CHANGELOG.md).
- Add `.github/ISSUE_TEMPLATE/bug_report.yml`, `.github/ISSUE_TEMPLATE/feature_request.yml`, `.github/ISSUE_TEMPLATE/config.yml`, and `.github/PULL_REQUEST_TEMPLATE.md`.
- Add `.github/workflows/ci.yml` running `flutter analyze --no-pub`, `flutter test --no-pub --exclude-tags large` on `ubuntu-latest`, and `flutter build windows --release --no-pub` on `windows-latest` using Flutter `3.47.9` (`stable`).
- Sync version, test-count, and release-status drift across [README.md](../../README.md), [STATUS.md](../../STATUS.md), [docs/RELEASING.md](../RELEASING.md), and [docs/USER_GUIDE.md](../USER_GUIDE.md).
- On GitHub (enabled on 2026-12-15): Discussions, Private Vulnerability Reporting, and Dependabot alerts are active; 5 scoped `good first issue` tickets are filed:
  1. `#1` History dialog: copy first match on Enter and allow tapping a row (`lib/features/history/history_dialog.dart`, `test/clipboard_history_test.dart`).
  2. `#2` History dialog: show match count and relative entry age (`lib/features/history/history_dialog.dart`, `lib/features/history/clipboard_history.dart`).
  3. `#3` Tools: add a release version consistency check script (`pubspec.yaml`, `README.md`, `site/index.html`, `tools/`).
  4. `#4` Diagnostics: copy a non-sensitive troubleshooting summary for bug reports (`lib/app/controller.dart`, `lib/app/ui.dart`).
  5. `#5` Windows installer: support graceful shutdown during silent WinGet upgrades (`tools/windows_installer.iss`, `windows/runner/clipboard_bridge.cpp`).
- Remaining owner action in Phase 1: pin `hopboard` on GitHub profile and confirm `docs/diagrams/hopboard-social-preview.jpg` social preview. (Community files, `ci.yml` passing on `windows-latest`, 100% Community Profile, Discussions, Private Vulnerability Reporting, Dependabot alerts, and issues `#1`–`#5` are complete.)

**Verification:** `flutter analyze --no-pub` passes; `flutter test --no-pub --exclude-tags large` passes (183 tests); `ci.yml` passes on `main` and a test PR; `gh api repos/Azrinfreeman/hopboard/community/profile` returns `health_percentage: 100`.

### Phase 2: Windows Package Managers (WinGet + Scoop)

- **WinGet (`microsoft/winget-pkgs`):**
  - Install `Microsoft.WingetCreate`.
  - Create `Azrinfreeman.Hopboard` manifests (`InstallerType: inno`, `Scope: user`, `Architecture: x64`, `ProductCode: {B20BE21D-731B-4DE3-9574-4495880285C0}_is1`).
  - Run `winget validate`, test clean silent `winget install` and `winget uninstall`, and explicitly test silent `winget upgrade` while Hopboard is running in the tray (`AppMutex=Local\LocalClipboard.v1`, `CloseApplications=no` in `tools/windows_installer.iss`).
  - Submit PR to `microsoft/winget-pkgs`.
- **Scoop (two-stage):**
  - **Stage A:** Create `Azrinfreeman/scoop-bucket` with `bucket/hopboard.json` pointing to the CRT-bundled versioned portable ZIP (shipped in `v0.3.3`), with `checkver` and `autoupdate`.
  - **Stage B:** Submit to `ScoopInstaller/Extras` once Hopboard reaches ~100 GitHub stars and active usage.

**Verification:** `winget show Azrinfreeman.Hopboard` resolves and installs silently; `scoop install azrinfreeman/hopboard` launches `hopboard.exe` without missing runtime DLLs.

### Phase 3: Maintenance Release (`v0.3.3`) & SignPath Application

- Complete remaining `docs/foundations-roadmap.md` acceptance items (late adapter sign-in restoration; full `0.3.2` → `0.3.3` signed in-app update).
- Ship `Hopboard-Setup-0.3.3-x64.exe` (with `.sha256`, `.manifest.json`, `.manifest.sig`), CRT-bundled `Hopboard-Windows-0.3.3-x64.zip` (+ `.sha256`), and updated Android ARM64 APK.
- Update `CHANGELOG.md`, `site/index.html`, `README.md`, `microsoft/winget-pkgs`, and `Azrinfreeman/scoop-bucket`.
- Complete SignPath prerequisites (`docs/RELEASING.md`)—verifiable CI build from Phase 1, contributor MFA, signing roles, privacy/code-signing disclosure—and apply at `https://signpath.org/apply.html`.

**Verification:** Installed `0.3.2` updates cleanly in-app to `0.3.3`; WinGet and Scoop manifests update with matching SHA-256 checksums.

### Phase 4: Staged Distribution (At `v0.3.3` Launch)

- **Wave 1 (Directories & Search):** Google Search Console + Bing Webmaster Tools indexing (`docs/tutorial/google-indexing-and-seo-guide.md`), AlternativeTo listing, YouTube trailer upload (`docs/media/Hopboard-Trailer.mp4`), and IzzyOnDroid evaluation once Android moves past preview.
- **Wave 2 (Communities, spaced out and rule-checked):** Show HN, tailored posts in `r/opensource`, `r/windows` / `r/Windows11` / `r/software`, `r/FlutterDev`, `r/selfhosted` / `r/privacy` (where self-promotion rules permit), and a DEV.to engineering post.
- **Wave 3 (Follow-ups):** Announce major milestones only (Authenticode signing, Android image/file sharing).

### Phase 5: Adoption Evidence & Codex for Open Source

- Snapshot GitHub traffic (`traffic/views`, `traffic/popular/referrers`, `traffic/clones`), release `download_count`, stars, forks, issues, and external PRs every 10–14 days (GitHub retains traffic only 14 days).
- Convert external bug reports and suggestions into tracked GitHub Issues/Discussions linked in commits and release notes.
- Submit `https://openai.com/form/codex-for-oss/` once `v0.3.3` is live on WinGet, community health is 100%, and initial external adoption is documented.
