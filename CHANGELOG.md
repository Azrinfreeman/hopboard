# Changelog

All notable changes to Hopboard are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Windows **Clipboard history** dialog: press `Enter` in the search field to copy the first matching entry, or click/tap any history row directly (`#1`).

## [0.3.3] - 2026-12-15

### Added

- Contributor governance and documentation: `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`, `CHANGELOG.md`, GitHub issue forms, and a pull request template.
- GitHub Actions CI workflow running `flutter analyze`, `flutter test --exclude-tags large`, and Windows release build verification on `windows-latest`.
- CRT-bundled versioned Windows portable ZIP output in `tools/build_windows.ps1`, plus `Azrinfreeman.Hopboard` WinGet manifests and `Azrinfreeman/scoop-bucket` template under `packaging/`.

### Fixed

- Handle Windows 8.3 short paths (such as `RUNNER~1` in `TEMP`) when verifying that the file receive cache contains no symbolic links or junctions.
- Support graceful shutdown via Windows Restart Manager (`WM_QUERYENDSESSION` / `WM_ENDSESSION`) and installer/uninstaller coordination for silent upgrades (`#5`).

### Security

- Updated Remotion dependencies in `video/hopboard-trailer` to `^4.0.550` (`npm audit` reports 0 vulnerabilities).

## [0.3.2] - 2026-12-04

Windows release (`Hopboard-Setup-0.3.2-x64.exe`). Android preview stays on `v0.3.1`.

### Added

- Windows startup controls: launch in the tray at Windows sign-in and opt-in restoration of the last hosted session on its saved adapter and port.
- Timed pause options in the tray menu and **Session actions**, plus host-managed per-device sharing modes (**Send and receive**, **Send only**, **Receive only**, **Manual send and copy**).
- Opt-in overlay VPN address support (`100.64.0.0/10` and `fd00::/8` over IPv4/IPv6, e.g. Tailscale) and saved-host address editing.
- Opt-in, RAM-only Windows clipboard history (up to 25 unique entries, 5-minute expiry, search/copy/clear, skipping private copies and Hopboard's own writes).
- Quiet tray notice naming the sending device when incoming text replaces the local clipboard.

### Changed

- Rotated the RSA-3072 update-signing key (`0.3.1` installs must upgrade to `0.3.2` manually once; in-app updates work again from `0.3.2` onward).
- Host keeps listening on the selected network adapter; a full session no longer clears a guest's saved host.

## [0.3.1] - 2026-11-10

Windows installer (`Hopboard-Setup-0.3.1-x64.exe`) and signed Android ARM64 preview APK (`Hopboard-Android-arm64.apk`).

### Added

- Signed in-app Windows update verification (`.manifest.json` + `.manifest.sig` checked against pinned RSA-3072 public key).
- Android confirmation before sharing text from another app into Hopboard; exclusion of encrypted identity and pairings from cloud backup and device transfer.
- Warning banner for received risky file types (`.exe`, `.lnk`, `.url`, `.bat`, `.ps1`, `.msi`, `.dll`).
- Uninstaller cleanup of the downloaded-updates cache while keeping pairings for reinstalls.

### Security

- Dropped HTML/RTF clipboard formatting when unsafe or potentially leaking credentials while keeping plain text.
- Rejected Unicode and bidirectional-control tricks in received file names; withheld final byte of streamed files until SHA-256 verification passes.
- Ended pairing invitations on decline/timeout and enforced per-address/per-device limits on pairing attempts and transfer tickets.

## [0.3.0] - 2026-11-07

### Added

- Seamless Windows clipboard sharing: newest copy wins across paired Windows PCs, virtual files and folders stream while Explorer pastes, and HTML/RTF formatting travels with plain text.
- Project website, 60-second demo trailer, and illustrated posters.

## [0.2.2-rc.8] - 2026-11-07 (Pre-release)

### Added

- Windows pre-release introducing seamless clipboard sync, streaming files/videos, and HTML/RTF formatted text.

## [0.2.1] - 2026-11-03

### Fixed

- Preserved ordinary existing Windows clipboard text on initial session snapshot and accepted later fresh remote copies automatically.
- Released temporary local-copy protection after the matching local send is acknowledged while preserving private content, invitations, and offline edits.

## [0.2.0] - 2026-11-03

### Added

- Windows image, mixed text/image, file, and folder sharing.
- Contention retries up to 5 seconds and separate write confirmation to avoid repeated writes and false conflicts.

## [0.2.0-dev] - 2026-10-30 (Pre-release)

### Added

- Development preview of Windows image/file/folder sharing and in-app update notices.

## [0.1.2] - 2026-10-29

### Added

- Initial published Windows x64 installer and local Wi-Fi clipboard sharing foundation.

[Unreleased]: https://github.com/Azrinfreeman/hopboard/compare/v0.3.2...main
[0.3.2]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.2
[0.3.1]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.1
[0.3.0]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.0
[0.2.2-rc.8]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.2.2-rc.8
[0.2.1]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.2.1
[0.2.0]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.2.0
[0.2.0-dev]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.2.0-dev
[0.1.2]: https://github.com/Azrinfreeman/hopboard/releases/tag/v0.1.2
