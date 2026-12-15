# Contributing to Hopboard

Thanks for your interest in Hopboard. Contributions are welcome across bug fixes, documentation, tests, Windows C++ clipboard integration, Android Kotlin adapters, and UI improvements.

## Ways to contribute

- **Report bugs or request features:** Use the repository [issue forms](https://github.com/Azrinfreeman/hopboard/issues/new/choose).
- **Pick up a starter task:** Look for issues labeled [`good first issue`](https://github.com/Azrinfreeman/hopboard/issues?q=is%3Aopen+label%3A%22good+first+issue%22) or [`help wanted`](https://github.com/Azrinfreeman/hopboard/issues?q=is%3Aopen+label%3A%22help+wanted%22).
- **Discuss ideas before building:** Open an issue (or Discussion when enabled) before starting large changes so scope and security constraints align early.

## Development setup

Verified toolchain: **Flutter 3.47.9** (stable) / **Dart 3.13.x** (`sdk: ^3.13.5` in `pubspec.yaml`).

1. Clone the repository and fetch dependencies:

```powershell
git clone https://github.com/Azrinfreeman/hopboard.git
cd hopboard
flutter pub get
```

2. Run static analysis and tests before making changes:

```powershell
flutter analyze --no-pub
flutter test --no-pub --exclude-tags large
```

The `large` tag covers the 1 GiB TLS relay stress test (`test/transfer_test.dart`). Run the full suite with `flutter test --no-pub` when changing transport, framing, or transfer code.

3. Platform builds (optional, depending on what you change):

- **Windows:** Requires Visual Studio with Desktop development with C++ and the Windows SDK. Build with `flutter build windows --release` or `./tools/build_windows.ps1`. Packaging the installer also requires Inno Setup 6 (`./tools/build_windows_installer.ps1`).
- **Android:** Requires Android SDK platforms 36 / 37.0, build tools 36.0.0, and NDK 28.2.13676358 (`flutter build apk --debug` for local testing; release APKs require owner-held signing configuration in [release-signing.md](docs/tutorial/release-signing.md)).
- **iOS:** Requires macOS, Xcode, and Apple provisioning (`flutter build ios --release --no-codesign`).

See [docs/USER_GUIDE.md](docs/USER_GUIDE.md#build-from-source) for full build details.

## Source layout

| Path | Responsibility |
| --- | --- |
| `lib/core/` | Transport, TLS identity, SRP-6a pairing, framing, transfers, and session state |
| `lib/app/` | App controller, clipboard sync orchestration, reconnect logic, and Flutter UI |
| `lib/features/history/` | RAM-only Windows clipboard history model and dialog |
| `lib/platform/` | Platform boundaries for clipboard, mDNS discovery, secure vault, and signed updates |
| `windows/`, `android/`, `ios/` | Native C++, Kotlin, and Swift clipboard and storage adapters |
| `test/`, `integration_test/` | Automated unit, widget, TLS loopback, and Windows integration tests |
| `tools/` | Build, installer, icon, and update-signing scripts |

## Pull request guidelines

- Keep PRs focused on one clear change.
- Preserve Hopboard's local-only, no-cloud privacy model: do not introduce telemetry, analytics, external network calls (outside explicit user-triggered GitHub update checks), or persistence of shared clipboard content to disk.
- Ensure `flutter analyze --no-pub` has zero issues and `flutter test --no-pub --exclude-tags large` passes.
- Add or update tests for behavior, protocol, security, or UI changes.
- Update relevant documentation (`README.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`) if user-visible behavior changes.
- Follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Security issues

Do not open public issues for security vulnerabilities. Follow [SECURITY.md](SECURITY.md) instead.
