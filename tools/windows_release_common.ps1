function Get-HopboardWindowsReleaseInfo {
    param([Parameter(Mandatory = $true)][string]$Workspace)

    $bundle = Join-Path $Workspace 'build/windows/x64/runner/Release'
    $executable = Join-Path $bundle 'hopboard.exe'
    foreach ($required in @('hopboard.exe', 'flutter_windows.dll', 'data/app.so', 'data/icudtl.dat')) {
        if (-not (Test-Path -LiteralPath (Join-Path $bundle $required))) {
            throw "Missing Windows release file: $required. Build the release first."
        }
    }

    $metadata = (Get-Item -LiteralPath $executable).VersionInfo
    $version = $metadata.ProductVersion -replace '\+.*$', ''
    $fileVersion = '{0}.{1}.{2}.{3}' -f $metadata.FileMajorPart, $metadata.FileMinorPart, $metadata.FileBuildPart, $metadata.FilePrivatePart
    if ($version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?$') {
        throw 'Unexpected executable version.'
    }

    return @{
        Bundle = $bundle
        Version = $version
        FileVersion = $fileVersion
    }
}

function Resolve-VCRuntimeDirectory {
    param([string]$VCRuntimeDirectory)

    if (-not $VCRuntimeDirectory) {
        $visualStudioRoots = @(
            "$env:ProgramFiles\Microsoft Visual Studio",
            "${env:ProgramFiles(x86)}\Microsoft Visual Studio"
        )
        $redistPaths = foreach ($root in $visualStudioRoots) {
            Join-Path $root '*\*\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT'
        }
        $candidates = Get-ChildItem -Path $redistPaths -Directory -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending
        $VCRuntimeDirectory = $candidates | Where-Object {
            Test-Path -LiteralPath (Join-Path $_.FullName 'vcruntime140_1.dll')
        } | Select-Object -First 1 -ExpandProperty FullName
    }

    if (-not $VCRuntimeDirectory) {
        throw 'Pass -VCRuntimeDirectory with the Visual Studio x64 CRT redistributable directory.'
    }

    return $VCRuntimeDirectory
}

function New-HopboardWindowsStage {
    param(
        [Parameter(Mandatory = $true)][string]$Workspace,
        [Parameter(Mandatory = $true)][string]$Bundle,
        [Parameter(Mandatory = $true)][string]$VCRuntimeDirectory
    )

    # A fresh staging directory avoids stale files without deleting a prior build.
    $stage = Join-Path $Workspace ('build/installer-stage/' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage -Force | Out-Null

    Get-ChildItem -LiteralPath $Bundle |
        Where-Object { $_.Name -ne 'local_clipboard.exe' } |
        Copy-Item -Destination $stage -Recurse

    foreach ($runtime in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
        $source = Join-Path $VCRuntimeDirectory $runtime
        if (-not (Test-Path -LiteralPath $source)) {
            throw "Missing x64 CRT redistributable: $source"
        }
        Copy-Item -LiteralPath $source -Destination $stage
    }

    return $stage
}

function Write-HopboardSha256 {
    param([Parameter(Mandatory = $true)][string]$FilePath)

    $checksum = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$FilePath.sha256" -Value "$checksum  $(Split-Path -Leaf $FilePath)" -Encoding ascii
    return $checksum
}
