# Hopboard

**Hopboard is a local Wi-Fi clipboard sharing app for Windows and Android.** Copy text, images, and files between Windows PCs, or send text between Windows and Android.

[Visit the Hopboard website](https://azrinfreeman.github.io/hopboard/)

Copy something on one PC and your other PCs on the same Wi-Fi get it, ready to paste: text, images, files and folders. Android phones can join too, but for now they send and receive through the app instead of the automatic clipboard. No account, no cloud server and no internet connection. Devices pair once with a six-digit code, and every connection is encrypted and certificate-pinned.

`Flutter` `Dart` `TLS` `SRP-6a` `mDNS` `C++` `Kotlin` `Windows` `Android`

[**⬇️ Download for Windows (v0.3.3)**](https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.3) · Windows 10 or 11 x64 · [**Android preview (v0.3.3)**](https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.3) · ARM64

[![Watch the 60-second Hopboard trailer](docs/media/poster-hero.jpg)](docs/media/Hopboard-Trailer.mp4)

<p align="center"><a href="docs/media/Hopboard-Trailer.mp4"><b>▶ Watch the 60-second trailer</b></a> (MP4, 6.8 MB)</p>

## Why I built it

I was tired of moving things from my PC to my other devices with a USB stick or an external hard drive. Copying over the local network works, but it takes setup every time. I wanted to right-click, choose **Copy**, and have every device on the same Wi-Fi running Hopboard receive it automatically, so all I do on the other device is paste.

## Features

| Area | What it does |
| --- | --- |
| Seamless clipboard (Windows) | Copy on one PC, press **Ctrl+V** on another. No need to open Hopboard. The newest copy wins in both directions |
| Files and folders (Windows) | Explorer files of any size appear on the other PC's clipboard at once and stream while Explorer pastes |
| Images and formatted text (Windows) | PNG images, mixed text and images, and HTML or RTF formatting |
| Android (works differently for now) | Not automatic like PC to PC. Send text with the Share menu, the notification's **Send to PC** button or **Paste & Send**, and copy received text from the app |
| Pairing | Six-digit code or QR, host approval, revoke any device; saved devices reconnect on their own |
| Privacy | Text stays in memory for five minutes; password manager copies are never sent automatically |
| Updates (Windows) | In-app updates install only after a signed manifest verifies |

<table>
  <tr>
    <td width="50%"><img src="docs/media/poster-copy-paste.jpg" alt="Copy here, paste there: Work laptop, Studio PC and an Android phone on the same Wi-Fi"></td>
    <td width="50%"><img src="docs/media/poster-paste.jpg" alt="Paste on another PC and keep going"></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/media/poster-phone.jpg" alt="Your phone joins in: Paste &amp; Send and Copy on Android"></td>
    <td width="50%"><img src="docs/media/poster-files.jpg" alt="Files, folders and ZIPs on Windows"></td>
  </tr>
</table>

<sub>The trailer and posters use illustrated app screens with invented devices and content.</sub>

## Architecture

```mermaid
flowchart LR
    subgraph Host["Host PC"]
        Clip["Clipboard bridge (C++)"] <--> Ctrl["App controller"]
        Ctrl <--> Engine["Session engine"]
        Vault["Secure vault (DPAPI)"] --- Engine
    end
    Engine <-->|"TLS 1.2+, pinned certificate"| PC2["Another Windows PC"]
    Engine <-->|"TLS 1.2+, pinned certificate"| Phone["Android phone"]
    Engine -.->|"mDNS: where to connect"| LAN(("Local Wi-Fi"))
    PC2 -.->|"Six-digit code, SRP-6a, once"| Engine
```

One device hosts and up to seven others join. Every copy goes through the host, which forwards it to the rest. The Flutter app shares one Dart core across platforms; C++, Kotlin and Swift adapters handle each system's clipboard and secure storage.

## Design decisions and tradeoffs

| Decision | Why | Cost |
| --- | --- | --- |
| Local network only, no relay server | Nothing leaves the Wi-Fi and no account is needed | Does not work across networks; the host must stay on |
| Pairing code checked with SRP-6a | The code is never sent, so listening on the network does not reveal it | More complex than a shared password; wrong guesses are capped |
| The pinned certificate decides, not discovery | A fake mDNS announcement cannot redirect or unpair a device | Changing a device's identity means pairing again |
| Shared text lives only in memory and expires | Nothing shared is written to disk | A device that joins late misses older items |
| Files appear on the clipboard at once and stream on paste | Pasting starts immediately at any size | The sender must stay connected until the paste finishes |
| Private copies are never sent automatically | Passwords do not spread to every device | Sharing one on purpose needs **Paste & Send** |
| Updates need an RSA-3072 signed manifest | A tampered release cannot install through the app | Losing the offline key stops future in-app updates |

## Testing and current status

- `flutter analyze` is clean and **183 non-stress automated tests** pass (184 total including the `large` 1 GiB relay stress test), covering real TLS connections, clipboard races, pairing, reconnection, clipboard history and attack cases such as spoofed hosts, guessed codes and connection floods.
- The 0.3.2 Windows installer (upgraded over 0.3.1) and 0.3.1 Android preview APK were tested on my own Windows PCs and Android phone.
- **Not yet verified:** iPhone (source only, never built), more third-party password managers, and long sessions with many devices.
- No independent security audit. The Windows installer has no Authenticode signature, so SmartScreen will warn.

Details are in [STATUS.md](STATUS.md).

## Get started

**Use it:** download the installer from [Releases](https://github.com/Azrinfreeman/hopboard/releases/latest) and run it on each PC. Check it against the attached `.sha256` file. Connect the devices to the same Wi-Fi, choose **Start session** on one PC, then **Add device** and enter the six-digit code on the other. Turn on **Automatic clipboard sharing** on both, then copy and paste as usual. Scoop: `scoop bucket add azrinfreeman https://github.com/Azrinfreeman/scoop-bucket` then `scoop install hopboard`. The Android APK is a preview on the [v0.3.3 release](https://github.com/Azrinfreeman/hopboard/releases/tag/v0.3.3); it is signed with a new key, so uninstall any earlier Android build first.

The [user guide](docs/USER_GUIDE.md) covers pairing, every feature, the Android steps, firewall settings and signed updates.

For publishing and search visibility, see the [Google indexing guide](docs/tutorial/google-indexing-and-seo-guide.md) or [download the PDF](docs/tutorial/Hopboard-Google-Indexing-Guide.pdf).

**Build from source:** install Flutter 3.47.9, then run:

```powershell
flutter pub get
flutter analyze
flutter test
./tools/build_windows.ps1
```

[Building and signing releases](docs/USER_GUIDE.md#build-from-source) covers the installer, the Android APK and iPhone.

## Roadmap

- [ ] File and image sharing on Android
- [ ] Verify a full in-app update from 0.3.2 to the next release (0.3.1 can't update in-app after the key change)
- [ ] Windows code signing through SignPath Foundation
- [ ] iPhone build and testing
- [ ] Long-session and multi-device stress testing

## Source map

| Folder | What is inside |
| --- | --- |
| `lib/core/` | Network transport, TLS identity, SRP pairing, framing, transfers and session state |
| `lib/app/` | Interface, clipboard sync and reconnect logic |
| `lib/platform/` | Clipboard, secure storage, discovery and update boundaries |
| `windows/`, `android/`, `ios/` | Native C++, Kotlin and Swift adapters |
| `test/`, `integration_test/` | Automated tests, including real TLS loopback sessions |
| `tools/` | Build, installer and update-signing scripts |

## Contributing and security

- **Contributing:** see [CONTRIBUTING.md](CONTRIBUTING.md) for setup, tests, PR expectations, and the [Code of Conduct](CODE_OF_CONDUCT.md).
- **Security:** report vulnerabilities privately using [SECURITY.md](SECURITY.md) rather than opening a public issue.
- **Release history:** see [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE). Third-party dependencies keep their own licenses.
