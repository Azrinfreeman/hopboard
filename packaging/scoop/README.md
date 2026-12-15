# Azrinfreeman Scoop Bucket (Template)

Personal Scoop bucket for Hopboard (and compatible tools by Azrinfreeman) prior to meeting `ScoopInstaller/Extras` popularity thresholds.

## Setup (for users once `Azrinfreeman/scoop-bucket` is published alongside Hopboard v0.3.3)

```powershell
scoop bucket add azrinfreeman https://github.com/Azrinfreeman/scoop-bucket
scoop install azrinfreeman/hopboard
```

## Notes

- `bucket/hopboard.json` targets the CRT-bundled portable archive (`Hopboard-Windows-<version>-x64.zip`) produced by `tools/build_windows.ps1`, starting with `v0.3.3`.
- Before pushing `Azrinfreeman/scoop-bucket`, replace `REPLACE_WITH_0_3_3_PORTABLE_ZIP_SHA256` with the exact SHA-256 from `Hopboard-Windows-0.3.3-x64.zip.sha256` after `v0.3.3` assets are published.
