param(
    [switch]$SkipBuild,
    [string]$VCRuntimeDirectory
)
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'windows_release_common.ps1')

Push-Location $workspace
$stage = $null
try {
    if (-not $SkipBuild) {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed.' }
        flutter build windows --release
        if ($LASTEXITCODE -ne 0) { throw 'Windows build failed.' }
    }

    $info = Get-HopboardWindowsReleaseInfo -Workspace $workspace
    $VCRuntimeDirectory = Resolve-VCRuntimeDirectory -VCRuntimeDirectory $VCRuntimeDirectory
    $stage = New-HopboardWindowsStage -Workspace $workspace -Bundle $info.Bundle -VCRuntimeDirectory $VCRuntimeDirectory

    $output = Join-Path $workspace 'dist'
    New-Item -ItemType Directory -Path $output -Force | Out-Null
    $archive = Join-Path $output "Hopboard-Windows-$($info.Version)-x64.zip"
    $stageEntries = Get-ChildItem -LiteralPath $stage
    Compress-Archive -LiteralPath $stageEntries.FullName -DestinationPath $archive -Force
    $null = Write-HopboardSha256 -FilePath $archive
    Write-Output "Created $archive"
} finally {
    if ($stage -and (Test-Path -LiteralPath $stage)) {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
