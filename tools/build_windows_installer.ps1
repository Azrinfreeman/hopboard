param(
    [switch]$SkipBuild,
    [string]$InnoCompiler,
    [string]$VCRuntimeDirectory
)
$ErrorActionPreference = 'Stop'
$workspace = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'windows_release_common.ps1')

if (-not $InnoCompiler) {
    $command = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($command) { $InnoCompiler = $command.Source }
    foreach ($candidate in @(
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe",
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
    )) {
        if (-not $InnoCompiler -and (Test-Path -LiteralPath $candidate)) {
            $InnoCompiler = $candidate
        }
    }
}
if (-not $InnoCompiler -or -not (Test-Path -LiteralPath $InnoCompiler)) {
    throw 'Install Inno Setup 6 or pass -InnoCompiler with the path to ISCC.exe.'
}
if (-not $SkipBuild) {
    & (Join-Path $PSScriptRoot 'build_windows.ps1')
}

$info = Get-HopboardWindowsReleaseInfo -Workspace $workspace
$VCRuntimeDirectory = Resolve-VCRuntimeDirectory -VCRuntimeDirectory $VCRuntimeDirectory
$stage = $null
try {
    $stage = New-HopboardWindowsStage -Workspace $workspace -Bundle $info.Bundle -VCRuntimeDirectory $VCRuntimeDirectory
    $output = Join-Path $workspace 'dist'
    New-Item -ItemType Directory -Path $output -Force | Out-Null
    & $InnoCompiler "/DBundleDir=$stage" "/DAppVersion=$($info.Version)" "/DFileVersion=$($info.FileVersion)" "/DOutputDir=$output" "/DAppIcon=$(Join-Path $workspace 'windows/runner/resources/app_icon.ico')" (Join-Path $PSScriptRoot 'windows_installer.iss')
    if ($LASTEXITCODE -ne 0) { throw 'Installer compilation failed.' }
    $installer = Join-Path $output "Hopboard-Setup-$($info.Version)-x64.exe"
    $null = Write-HopboardSha256 -FilePath $installer
    Write-Output "Created $installer"
} finally {
    if ($stage -and (Test-Path -LiteralPath $stage)) {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}
