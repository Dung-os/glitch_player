# build_release.ps1 — bump the build number in pubspec.yaml and build the release artifacts.
# Requires: Flutter SDK on PATH.
# Usage:
#   .\build_release.ps1                # builds the APK (Android) and reports skipped desktop targets
#   .\build_release.ps1 -Target all    # builds every target this host can produce
#   .\build_release.ps1 -Target windows # Android APK + Windows bundle
#   .\build_release.ps1 -Target linux   # Android APK + Linux bundle (run this on Linux)
#   .\build_release.ps1 -Target apk     # Android APK only
#   .\build_release.ps1 -SkipVersionBump
#
# Notes:
#   * The build number is bumped once per run, not once per target.
#   * Windows and Linux desktop builds cannot be cross-compiled: `flutter build windows`
#     needs a Windows host, `flutter build linux` needs a Linux host. Targets that the
#     current host cannot produce are skipped with a warning instead of failing the run.

[CmdletBinding()]
param(
    [ValidateSet('apk', 'windows', 'linux', 'all')]
    [string]$Target = 'all',
    [switch]$SkipVersionBump
)

$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$pubspecPath = Join-Path $root 'pubspec.yaml'
if (-not (Test-Path -LiteralPath $pubspecPath)) {
    throw "pubspec.yaml not found at $pubspecPath"
}

if (-not $SkipVersionBump) {
    $content = [System.IO.File]::ReadAllText($pubspecPath)

    $linePattern = '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$'
    $match = [regex]::Match($content, $linePattern)
    if (-not $match.Success) {
        throw "Cannot parse 'version: x.y.z+N' in $pubspecPath"
    }

    $base = $match.Groups[1].Value
    $build = [int]$match.Groups[2].Value + 1
    $newLine = "version: $base+$build"

    # Replace only the matched span, keeping the rest of the file untouched.
    $updated = $content.Substring(0, $match.Index) + $newLine + $content.Substring($match.Index + $match.Length)

    # Preserve the original UTF-8 BOM (pubspec.yaml is written with one).
    $utf8Bom = New-Object System.Text.UTF8Encoding($true)
    [System.IO.File]::WriteAllText($pubspecPath, $updated, $utf8Bom)

    Write-Host "Bumped version: $base+$($match.Groups[2].Value) -> $base+$build"
}
else {
    Write-Host 'Version bump skipped (-SkipVersionBump).'
}

$hostIsWindows = $false
$hostIsLinux = $false
if (Test-Path Variable:\IsWindows) { $hostIsWindows = [bool]$IsWindows }
if (Test-Path Variable:\IsLinux) { $hostIsLinux = [bool]$IsLinux }
if (-not (Test-Path Variable:\IsWindows) -and -not (Test-Path Variable:\IsLinux)) {
    # Windows PowerShell 5.1: no $IsWindows/$IsLinux, so assume the legacy host.
    $hostIsWindows = $true
}

$wanted = @()
switch ($Target) {
    'apk' { $wanted = @('apk') }
    'windows' { $wanted = @('apk', 'windows') }
    'linux' { $wanted = @('apk', 'linux') }
    'all' { $wanted = @('apk', 'windows', 'linux') }
}

function Invoke-FlutterBuild {
    param([string]$Label, [string]$Arguments)

    Write-Host "==> flutter $Arguments"
    Push-Location $root
    try {
        $output = & flutter $Arguments.Split(' ') 2>&1
        $output | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) {
            throw "flutter $Arguments failed with exit code $LASTEXITCODE"
        }
    }
    finally {
        Pop-Location
    }
    Write-Host "Built $Label"
}

$artifacts = @()

if ($wanted -contains 'apk') {
    Invoke-FlutterBuild -Label 'Android APK' -Arguments 'build apk --release'
    $artifacts += (Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk')
}

if ($wanted -contains 'windows') {
    if ($hostIsWindows) {
        Invoke-FlutterBuild -Label 'Windows bundle' -Arguments 'build windows --release'
        $artifacts += (Join-Path $root 'build\windows\x64\runner\Release')
    }
    else {
        Write-Warning 'Skipping the Windows target: `flutter build windows` requires a Windows host.'
    }
}

if ($wanted -contains 'linux') {
    if ($hostIsLinux) {
        Invoke-FlutterBuild -Label 'Linux bundle' -Arguments 'build linux --release'
        $artifacts += (Join-Path $root 'build\linux\x64\release\bundle')
    }
    else {
        Write-Warning 'Skipping the Linux target: `flutter build linux` requires a Linux host.'
    }
}

Write-Host ''
Write-Host 'Build finished. Artifacts:'
foreach ($artifact in $artifacts) {
    Write-Host "  $artifact"
}
