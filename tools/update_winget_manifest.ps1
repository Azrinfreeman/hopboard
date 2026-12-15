param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$InstallerSha256,
    [string]$SourceVersion = '0.3.2'
)
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot
$manifestsRoot = Join-Path $workspace 'packaging/winget/manifests/a/Azrinfreeman/Hopboard'
$sourceDir = Join-Path $manifestsRoot $SourceVersion
$targetDir = Join-Path $manifestsRoot $Version

if ($Version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$') {
    throw "Invalid SemVer version: $Version"
}
$sha = $InstallerSha256.Trim().ToUpperInvariant()
if ($sha -notmatch '^[A-F0-9]{64}$') {
    throw 'InstallerSha256 must be a 64-character hex SHA-256 digest.'
}
if (-not (Test-Path -LiteralPath $sourceDir)) {
    throw "Source manifest directory not found: $sourceDir"
}

New-Item -ItemType Directory -Path $targetDir -Force | Out-Null

$versionManifest = (Get-Content -LiteralPath (Join-Path $sourceDir 'Azrinfreeman.Hopboard.yaml') -Raw) -replace
    "(?m)^PackageVersion:\s*.*$", "PackageVersion: $Version"
Set-Content -LiteralPath (Join-Path $targetDir 'Azrinfreeman.Hopboard.yaml') -Value $versionManifest -NoNewline -Encoding utf8

$installerManifest = Get-Content -LiteralPath (Join-Path $sourceDir 'Azrinfreeman.Hopboard.installer.yaml') -Raw
$installerManifest = $installerManifest -replace "(?m)^PackageVersion:\s*.*$", "PackageVersion: $Version"
$installerManifest = $installerManifest -replace "(?m)^(\s*InstallerUrl:\s*).*$", "`${1}https://github.com/Azrinfreeman/hopboard/releases/download/v$Version/Hopboard-Setup-$Version-x64.exe"
$installerManifest = $installerManifest -replace "(?m)^(\s*InstallerSha256:\s*).*$", "`${1}$sha"
Set-Content -LiteralPath (Join-Path $targetDir 'Azrinfreeman.Hopboard.installer.yaml') -Value $installerManifest -NoNewline -Encoding utf8

$localeManifest = Get-Content -LiteralPath (Join-Path $sourceDir 'Azrinfreeman.Hopboard.locale.en-US.yaml') -Raw
$localeManifest = $localeManifest -replace "(?m)^PackageVersion:\s*.*$", "PackageVersion: $Version"
$localeManifest = $localeManifest -replace "(?m)^ReleaseNotesUrl:\s*.*$", "ReleaseNotesUrl: https://github.com/Azrinfreeman/hopboard/releases/tag/v$Version"
Set-Content -LiteralPath (Join-Path $targetDir 'Azrinfreeman.Hopboard.locale.en-US.yaml') -Value $localeManifest -NoNewline -Encoding utf8

Write-Output "Generated WinGet manifests at $targetDir"
if (Get-Command winget -ErrorAction SilentlyContinue) {
    winget validate --manifest $targetDir
    if ($LASTEXITCODE -ne 0) { throw 'winget validate failed.' }
}
