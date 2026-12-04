# Hopboard foundations and clipboard history

Complete the Windows and Android foundations before expanding clipboard history. The published baseline is 0.3.1. Use the existing Flutter app, native clipboard adapters, pinned TLS, and secure pairing store.

| Stage | Implementation | Acceptance |
| --- | --- | --- |
| Version and Windows startup | Read the app version from Flutter build metadata. Add Windows tray startup and opt-in restoration of the last hosted session on its original adapter. Preserve client reconnect and existing installer and vault identity during upgrades. | Version matches the build. An explicit Leave prevents restart. A delayed adapter brings the host back without using another adapter. |
| Sharing controls | Add timed pause and host-managed device policies. Support opt-in overlay addresses and the saved-address editor for pinned connections without discovery. | Pause resumes automatically. Test both permitted and blocked publication and receipt paths. Address filters reject public endpoints. |
| Release acceptance | Build the installer and validate 0.3.1 upgrades, including the signed in-app update and preservation of pairings. Follow the existing signing and distribution process. | Verify exact release assets on real Windows and Android devices before claiming release readiness. |
| Clipboard history | Add Windows text history off by default. Keep up to 25 entries in process memory for five minutes. Show search, copy and clear in the Clipboard tab. Skip source-marked private copies and Hopboard's own writes. | Capture works with sharing off. Clearing, disabling, expiry, and quitting remove entries. Restoring text writes only to the local clipboard. |

Use the existing system typography, palette, compact settings rows and page spacing. Keep history content in the Clipboard tab and Windows startup controls in Devices.

## Release acceptance

- [x] Build the Windows 0.3.2 installer and upgrade an installed 0.3.1 copy in place. Verify that the old executable is removed and that the encrypted identity and pairing files are unchanged.
- [x] Launch the installed executable with the tray startup flag from the Windows system directory, then verify that a normal launch reopens the same instance.
- [x] Verify with a local controller test that a missing saved adapter keeps hosting on hold and that a network refresh starts a listener on the saved adapter and port. This check simulated the initial absence while leaving the physical adapter up.
- [x] Exercise the native clipboard privacy check with normal text and the four supported Windows exclusion formats in an isolated window station. The Flutter history tests cover exclusion and expiry.
- [x] Observe an established TCP session from a second device to the upgraded Windows host on IPv4 LAN port 47321. The user confirmed the other device had connected.
- [x] Send test text from the second device over that LAN session and verify it arrives in the Windows clipboard on the upgraded host.
- [x] Connect from the second device to the upgraded host's Tailscale IPv4 address on port 47321 and verify a distinct test message reaches the Windows clipboard.
- [x] Connect from the second device to the upgraded host's Tailscale IPv6 address on port 47321 and verify a distinct test message reaches the Windows clipboard.
- [ ] Test actual Windows sign-in and host restoration when its physical adapter comes online late.
- [x] Verify source-marked private copies in the installed app's history panel. With sharing off, an ordinary copy appeared and a copy marked `ExcludeClipboardContentFromMonitorProcessing` was skipped.
- [x] Sign the 0.3.2 installer and verify its manifest. The original updater key was lost, so 0.3.2 pins a new key and 0.3.1 installs must upgrade manually once.
- [ ] Verify the full in-app upgrade from an installed 0.3.2 to the next release with the exact installer bytes.
- [ ] Complete Authenticode onboarding before publishing signed Windows packages. Prepare WinGet, Scoop and Android distribution metadata against published assets and their verified checksums.

## Later updates

The later competitive roadmap still covers the quick-paste overlay, transforms, Android media and offline OCR, targeted send and resumable transfers, host failover, and expansion to macOS, Linux and iOS. Clipboard history remains RAM-only across those releases.
