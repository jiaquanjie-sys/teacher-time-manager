# Copy repo-root migrations into Flutter assets (same relative paths as Tauri bundle).
$ErrorActionPreference = "Stop"
$appRoot = Split-Path -Parent $PSScriptRoot
$projectRoot = Split-Path -Parent $appRoot
$manifestPath = Join-Path $projectRoot "migrations\manifest.json"
$stageRoot = Join-Path $appRoot "assets\project_root"

if (-not (Test-Path $manifestPath)) {
    throw "manifest not found: $manifestPath"
}

$manifest = Get-Content -Raw -Encoding UTF8 $manifestPath | ConvertFrom-Json
$files = @($manifest.migrations)

if (Test-Path $stageRoot) {
    Remove-Item -Recurse -Force $stageRoot
}

foreach ($relativePath in $files) {
    $src = Join-Path $projectRoot ($relativePath -replace "/", [IO.Path]::DirectorySeparatorChar)
    $dest = Join-Path $stageRoot ($relativePath -replace "/", [IO.Path]::DirectorySeparatorChar)
    if (-not (Test-Path $src)) {
        throw "missing migration: $src"
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
    Copy-Item -Force $src $dest
}

$manifestDestDir = Join-Path $stageRoot "migrations"
New-Item -ItemType Directory -Force -Path $manifestDestDir | Out-Null
Copy-Item -Force $manifestPath (Join-Path $manifestDestDir "manifest.json")

Write-Output "synced $($files.Count) SQL files -> $stageRoot"
