param([string]$PushConfig = '')
$ErrorActionPreference = 'Stop'
$app = Split-Path -Parent $PSScriptRoot
Push-Location $app
try {
    if (-not (Test-Path -LiteralPath 'android/key.properties')) {
        throw '缺少安卓签名配置 android/key.properties，请先保存正式签名密钥。'
    }
    $arguments = @('build', 'apk', '--release', '--dart-define-from-file=config/production.json')
    if ($PushConfig) {
        $arguments += "--dart-define-from-file=$PushConfig"
    }
    & flutter @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Android 构建失败' }
    $apk = Join-Path $app 'build/app/outputs/flutter-apk/app-release.apk'
    if (-not (Test-Path -LiteralPath $apk)) { throw '没有生成 APK' }
    Write-Host "APK: $apk"
    Get-FileHash -LiteralPath $apk -Algorithm SHA256
} finally { Pop-Location }
