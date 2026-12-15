# Security Policy

Hopboard handles sensitive clipboard data and local-network connections across devices. Security reports are taken seriously.

## Supported versions

| Version | Supported | Notes |
| --- | --- | --- |
| `0.3.2` (Windows) | Yes | Current Windows release; uses the rotated RSA-3072 update-signing key |
| `0.3.1` (Android preview) | Best-effort | Latest published Android ARM64 preview APK |
| `< 0.3.1` | No | Lacks 0.3.1 pairing, filename, HTML/RTF, and update-signing hardening |

## Reporting a vulnerability

**Please do not report security vulnerabilities in public GitHub issues, pull requests, or discussions.**

Report vulnerabilities privately using GitHub's private vulnerability reporting:

- Open a private advisory at `https://github.com/Azrinfreeman/hopboard/security/advisories/new` (or use the **Security** tab -> **Report a vulnerability**).

Include as much of the following as you can:

- Hopboard version, OS/platform, and whether the device acted as host or guest.
- Steps to reproduce or a minimal proof of concept.
- Impact assessment (pairing bypass, MITM/certificate-pinning bypass, path traversal, privilege escalation, clipboard leak, DoS, etc.).

### Response expectations

As a solo-maintained open-source project:

- **Acknowledgement:** Within 5 business days.
- **Triage and update:** Within 14 days with confirmation, severity assessment, or questions.
- **Disclosure:** Coordinated after a fix and release (or mitigation notes) are available.

## Security scope and known limitations

Hopboard's design and current constraints are documented openly in [docs/USER_GUIDE.md](docs/USER_GUIDE.md#connection-and-privacy):

- **What is in scope:** TLS 1.2+ pinned-certificate transport, SRP-6a (3072-bit, SHA-256) pairing verification, mDNS spoofing resistance, password-manager exclusion (`ExcludeClipboardContentFromMonitorProcessing` and related formats), HTML/RTF sanitization, filename/path validation, streamed file hash verification, DPAPI / Android KeyStore / iOS Keychain identity storage, and RSA-3072 signed update manifest verification.
- **Known limitations:**
  - **No Authenticode signature on Windows yet:** `Hopboard-Setup-*-x64.exe` currently triggers Windows SmartScreen warnings. Always verify `.sha256` checksums on releases.
  - **Pre-handshake socket exhaustion:** A flood of TCP connections that start without completing a TLS handshake can still occupy local-network sockets (noted in [docs/USER_GUIDE.md](docs/USER_GUIDE.md#security-hardening-in-031)).
  - **No independent audit:** Hopboard has not undergone a third-party security audit.
