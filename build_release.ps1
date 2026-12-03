# build_release.ps1 — bump the build number in pubspec.yaml and build a release APK.
# Requires: Flutter SDK on PATH.
# Idempotent: each run bumps the build number by exactly one; safe to re-run.

$ErrorActionPreference = 'Stop'

$root = $PSScriptRoot
$pubspecPath = Join-Path $root 'pubspec.yaml'
if (-not (Test-Path -LiteralPath $pubspecPath)) {
    throw "pubspec.yaml not found at $pubspecPath"
}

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

Push-Location $root
try {
    flutter build apk --release
    if ($LASTEXITCODE -ne 0) {
        throw "flutter build apk --release failed with exit code $LASTEXITCODE"
    }
}
finally {
    Pop-Location
}

Write-Host "Build finished: $root\build\app\outputs\flutter-apk\app-release.apk"
