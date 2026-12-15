# Project status

Current source: **0.3.2+17**. Published: Windows installer on the [v0.3.2 release](https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.2) and release-signed Android ARM64 preview APK on the [v0.3.1 release](https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.1).

## Done

- Text sharing over the local network: pinned TLS, six-digit SRP pairing, host approval, mDNS discovery, automatic sync with conflict handling (Windows and Android; iPhone source included but never built).
- Windows images, mixed text and image copies, files, folders and ZIP packaging, with per-kind consent and a cleaned-up receive cache.
- Windows seamless clipboard: newest copy wins in both directions, virtual files that stream while Explorer pastes, and HTML/RTF formatted text.
- Android explicit send (Share, Send to PC, Paste & Send). A background callback diagnostic exists for automatic sending.
- Security hardening and signed in-app updates for Windows (see the [user guide](docs/USER_GUIDE.md#security-hardening-in-031)).
- Android release signing with an owner-held key.
- 60-second trailer (`video/hopboard-trailer`, published at `docs/media/Hopboard-Trailer.mp4`).

The 184-test Flutter suite passed during development, including the 1 GiB relay stress test. The final sharing-policy change passed all 183 non-stress tests (re-verified clean with `flutter analyze --no-pub` and 183 passing non-stress tests on 2026-12-15). Local Tailscale IPv4 and IPv6 checks covered pinned TLS pairing and text sharing on one PC. On the installed Windows candidate, a previously paired device sent distinct test text to the Windows clipboard over LAN, Tailscale IPv4 and Tailscale IPv6.

## Physical testing

- Windows 0.3.1 installer and Android 0.3.1 release APK verified on physical hardware.
- Windows 0.3.2 candidate built and installed over 0.3.1. The upgrade preserved the install directory and encrypted identity and pairing files. A launch with the tray flag stayed hidden, and a normal launch reopened the same instance.
- The local 0.3.1 installer passed verification against its signed manifest and the updater's pinned public key. The 0.3.2 installer is signed with a new update-signing key, rotated in this release, and its manifest verified against the newly pinned public key. 0.3.1 installs cannot update in-app to 0.3.2 and must install it manually; see the [release notes](docs/releases/v0.3.2.md).
- Local 0.3.2 acceptance checks verified a saved host listener after a simulated adapter delay and tested the native clipboard privacy check with seven Win32 clipboard samples in an isolated window station.

## Remaining & unverified

- Multi-PC continuous endurance, disk-full edge cases, and broad multi-device transfers.
- Extended Android background receive endurance across varied OEM battery optimizations.
- iPhone platform integration (source exists, needs Mac/Xcode and real device).
- No independent security audit. The Windows installer has no Authenticode signature, so SmartScreen warns.

## Roadmap & next milestones

The [foundations and clipboard history roadmap](docs/foundations-roadmap.md) tracks the competitive update. The current source includes startup controls, timed pause, per-device sharing, opt-in VPN addresses, and Windows clipboard history. Windows sign-in, physical adapter recovery, the installed history panel and the signed updater still need device acceptance.

1. **Android file and image sharing:** pickers, system share target, and receiving to app cache.
2. **In-app update cycle:** verify the end-to-end signed update from an installed 0.3.2 when 0.3.3 is published. 0.3.1 can't update in-app because 0.3.2 uses a new signing key.
3. **Windows Authenticode code signing:** complete SignPath application to remove SmartScreen warnings.
4. **iOS / iPhone support:** Mac build pipeline, iPhone testing, and iOS share extension.
