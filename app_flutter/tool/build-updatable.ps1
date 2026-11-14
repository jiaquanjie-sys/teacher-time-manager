param([string]$CloudUrl = 'https://api.teacherdesk.top')
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$versionLine = Select-String -LiteralPath pubspec.yaml -Pattern '^version:\s*(\d+\.\d+\.\d+)\+(\d+)'
if (!$versionLine) { throw 'Missing build number' }
$version = $versionLine.Matches[0].Groups[1].Value
$build = $versionLine.Matches[0].Groups[2].Value
Set-Content -LiteralPath lib/domain/services/update_version.dart -Encoding utf8 -Value "// Generated from pubspec.yaml.`nconst updateBuild = $build;`nconst updateVersion = '$version';"
New-Item -ItemType Directory -Force -Path windows/update | Out-Null
& D:/flutter/bin/dart.bat compile exe tool/update_worker.dart -o windows/update/ttm_updater.exe
if ($LASTEXITCODE -ne 0) { throw 'Updater compile failed' }
& D:/flutter/bin/flutter.bat build windows --release --no-pub "--dart-define=TTM_CLOUD_URL=$CloudUrl"
if ($LASTEXITCODE -ne 0) { throw 'Application build failed' }
$release = 'build/windows/x64/runner/Release'
Copy-Item -LiteralPath windows/update/ttm_updater.exe -Destination "$release/ttm_updater.exe" -Force
@{version=$version;build=[int]$build} | ConvertTo-Json -Compress | Set-Content -LiteralPath "$release/data/update-version.json" -Encoding utf8
Write-Host 'Built current release with updater. No installer created and no update published.'
