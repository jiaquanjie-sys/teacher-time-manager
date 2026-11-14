# Build Flutter Windows release and optionally compile Inno Setup installer.
# Does not require WebView2. Does not touch Documents\TeacherTimeManager.
param([string]$CloudUrl = "https://api.teacherdesk.top")
$ErrorActionPreference = "Stop"

$installerDir = $PSScriptRoot
$appRoot = Split-Path -Parent $installerDir
$iss = Join-Path $installerDir "setup.iss"
$releaseDir = Join-Path $appRoot "build\windows\x64\runner\Release"
$exeName = "teacher_time_manager.exe"
$outputDir = Join-Path $installerDir "output"

function Find-VcCrtDir {
    $roots = @()
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $installPath = & $vswhere -latest -products * -property installationPath 2>$null
        if ($installPath) { $roots += [string]$installPath.Trim() }
    }
    $roots += @(
        "${env:ProgramFiles(x86)}\Microsoft Visual Studio\2022\BuildTools",
        "${env:ProgramFiles}\Microsoft Visual Studio\2022\Community",
        "${env:ProgramFiles}\Microsoft Visual Studio\2022\Professional",
        "${env:ProgramFiles}\Microsoft Visual Studio\2022\Enterprise"
    )
    $dirs = @()
    foreach ($root in ($roots | Where-Object { $_ } | Select-Object -Unique)) {
        $probe = Join-Path $root "VC\Redist\MSVC"
        if (-not (Test-Path $probe)) { continue }
        $dirs += Get-ChildItem -Path $probe -Directory -ErrorAction SilentlyContinue |
            ForEach-Object {
                Get-ChildItem -Path (Join-Path $_.FullName "x64") -Directory -Filter "Microsoft.VC14*.CRT" -ErrorAction SilentlyContinue
            }
    }
    if (-not $dirs) { return $null }
    return ($dirs | Sort-Object FullName -Descending | Select-Object -First 1).FullName
}

function Copy-VcCrtBesideExe {
    param([Parameter(Mandatory = $true)][string]$ReleaseDir)

    $required = @("vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll")
    $crtDir = Find-VcCrtDir
    if ($crtDir) {
        Write-Host "Bundling VC++ CRT from $crtDir"
        Copy-Item -Path (Join-Path $crtDir "*.dll") -Destination $ReleaseDir -Force
    } else {
        Write-Host "VS Redist CRT folder not found; copying from System32"
        $sys = Join-Path $env:SystemRoot "System32"
        $fallback = @(
            "vcruntime140.dll",
            "vcruntime140_1.dll",
            "vcruntime140_threads.dll",
            "msvcp140.dll",
            "msvcp140_1.dll",
            "msvcp140_2.dll",
            "msvcp140_atomic_wait.dll",
            "msvcp140_codecvt_ids.dll",
            "concrt140.dll",
            "vccorlib140.dll"
        )
        foreach ($name in $fallback) {
            $src = Join-Path $sys $name
            if (Test-Path $src) {
                Copy-Item -Path $src -Destination $ReleaseDir -Force
            }
        }
    }

    foreach ($name in $required) {
        $path = Join-Path $ReleaseDir $name
        if (-not (Test-Path $path)) {
            throw "VC++ CRT missing after bundle: $path"
        }
    }
}

function Find-Iscc {
    $candidates = @(
        "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
        "${env:ProgramFiles}\Inno Setup 6\ISCC.exe",
        "${env:LOCALAPPDATA}\Programs\Inno Setup 6\ISCC.exe"
    )
    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
    }
    $cmd = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

Set-Location $appRoot

Write-Host "flutter pub get"
flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed: $LASTEXITCODE" }

Write-Host "flutter build windows --release"
if ($CloudUrl) {
    $cloudUri = $null
    if (-not [Uri]::TryCreate($CloudUrl, [UriKind]::Absolute, [ref]$cloudUri) -or $cloudUri.Scheme -ne 'https' -or $cloudUri.UserInfo -or $cloudUri.Query -or $cloudUri.Fragment -or $cloudUri.AbsolutePath -ne '/') {
        throw "CloudUrl must be an HTTPS origin, such as https://cloud.example.com"
    }
    & (Join-Path $appRoot "tool/build-updatable.ps1") -CloudUrl $CloudUrl
} else {
    flutter build windows --release
}
if ($LASTEXITCODE -ne 0) { throw "flutter build failed: $LASTEXITCODE" }

$exe = Join-Path $releaseDir $exeName
if (-not (Test-Path $exe)) {
    throw "Release exe not found: $exe"
}

Copy-VcCrtBesideExe -ReleaseDir $releaseDir

$pubspec = Get-Content -LiteralPath (Join-Path $appRoot "pubspec.yaml") -Raw
$versionMatch = [regex]::Match($pubspec, '(?m)^version:\s*(\d+\.\d+\.\d+)(?:\+\d+)?\s*$')
if (-not $versionMatch.Success) { throw "Cannot read application version" }
$expectedVersion = $versionMatch.Groups[1].Value
$builtVersion = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
if ($builtVersion -notmatch ('^' + [regex]::Escape($expectedVersion) + '(?:\+|\.|$)')) {
    throw "Built executable version does not match pubspec: $builtVersion / $expectedVersion"
}
$installerVersion = [regex]::Match((Get-Content -LiteralPath $iss -Raw), '#define MyAppVersion "([^"]+)"').Groups[1].Value
if ($installerVersion -ne $expectedVersion) { throw "Installer version does not match pubspec" }
if (Get-ChildItem -LiteralPath $releaseDir -Recurse -File | Where-Object { $_.Name -eq 'private.key' -or $_.Name -like '*issuer*.zip' }) {
    throw "Release bundle contains signing secrets or an issuer archive"
}

$required = @(
    "flutter_windows.dll",
    "local_notifier_plugin.dll",
    "window_manager_plugin.dll",
    "screen_retriever_windows_plugin.dll",
    "sqlite3.dll",
    "sqlite3_flutter_libs_plugin.dll",
    "vcruntime140.dll",
    "vcruntime140_1.dll",
    "msvcp140.dll",
    (Join-Path "data" "icudtl.dat"),
    (Join-Path "data" "app.so")
)
foreach ($rel in $required) {
    $path = Join-Path $releaseDir $rel
    if (-not (Test-Path $path)) {
        throw "Release bundle incomplete, missing: $path"
    }
}
$assets = Join-Path $releaseDir "data\flutter_assets"
if (-not (Test-Path $assets -PathType Container)) {
    throw "Release bundle incomplete, missing: $assets"
}

New-Item -ItemType Directory -Force -Path $outputDir | Out-Null

$iscc = Find-Iscc
if ($iscc) {
    Write-Host "Compiling Inno Setup with $iscc"
    & $iscc "/O$outputDir" $iss
    if ($LASTEXITCODE -ne 0) {
        throw "ISCC failed with exit code $LASTEXITCODE"
    }
    Write-Host "Installer written under $outputDir"
} else {
    $zipPath = Join-Path $outputDir "TeacherTimeManager-portable-0.2.30.zip"
    if (Test-Path $zipPath) { Remove-Item -Force $zipPath }
    Write-Host "Inno Setup (ISCC.exe) not found; packing portable zip instead."
    Compress-Archive -Path (Join-Path $releaseDir "*") -DestinationPath $zipPath -Force
    Write-Host "Portable zip: $zipPath"
    Write-Host "Install Inno Setup 6 to produce TeacherTimeManager-Setup-0.2.30.exe"
}

Write-Host "Cloud accounts: old standalone data migrates after login and is removed after server confirmation."
Write-Host "Do not run the old Tauri build against the same database."
