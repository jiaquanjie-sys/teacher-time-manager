# 教师自我时间管理 · 授权发码工具（中文图形界面）
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$Cli = Join-Path $Root "ttm-license-issuer.exe"
$Secret = Join-Path $Root "keys\private.key"
$OutDir = Join-Path $Root "output"
$KeysDir = Join-Path $Root "keys"

if (-not (Test-Path -LiteralPath $Cli)) {
  [System.Windows.Forms.MessageBox]::Show(
    "找不到发码程序：ttm-license-issuer.exe",
    "错误",
    [System.Windows.Forms.MessageBoxButtons]::OK,
    [System.Windows.Forms.MessageBoxIcon]::Error
  ) | Out-Null
  exit 1
}

function Ensure-Dirs {
  if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir | Out-Null
  }
  if (-not (Test-Path -LiteralPath $KeysDir)) {
    New-Item -ItemType Directory -Path $KeysDir | Out-Null
  }
}

function Quote-Arg([string]$value) {
  '"' + ($value -replace '"', '\"') + '"'
}

function Invoke-Issuer([string]$arguments) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Cli
  $psi.Arguments = $arguments
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
  $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

  $p = New-Object System.Diagnostics.Process
  $p.StartInfo = $psi
  [void]$p.Start()
  $stdout = $p.StandardOutput.ReadToEnd()
  $stderr = $p.StandardError.ReadToEnd()
  $p.WaitForExit()
  return [pscustomobject]@{
    ExitCode = $p.ExitCode
    StdOut = $stdout
    StdErr = $stderr
  }
}

function New-Label($text, $x, $y, $w = 100) {
  $lbl = New-Object System.Windows.Forms.Label
  $lbl.Text = $text
  $lbl.Location = New-Object System.Drawing.Point($x, $y)
  $lbl.Size = New-Object System.Drawing.Size($w, 24)
  $lbl.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
  return $lbl
}

function New-TextBox($x, $y, $w = 320) {
  $tb = New-Object System.Windows.Forms.TextBox
  $tb.Location = New-Object System.Drawing.Point($x, $y)
  $tb.Size = New-Object System.Drawing.Size($w, 26)
  return $tb
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "教师自我时间管理 · 授权发码"
$form.Size = New-Object System.Drawing.Size(520, 460)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 10)

$form.Controls.Add((New-Label "授权粒度" 24 24 90))
$cmbScope = New-Object System.Windows.Forms.ComboBox
$cmbScope.Location = New-Object System.Drawing.Point(120, 22)
$cmbScope.Size = New-Object System.Drawing.Size(340, 28)
$cmbScope.DropDownStyle = "DropDownList"
[void]$cmbScope.Items.Add("按人")
[void]$cmbScope.Items.Add("按校")
[void]$cmbScope.Items.Add("按设备")
$cmbScope.SelectedIndex = 0
$form.Controls.Add($cmbScope)

$form.Controls.Add((New-Label "授权对象" 24 68 90))
$txtTo = New-TextBox 120 66 340
$form.Controls.Add($txtTo)

$form.Controls.Add((New-Label "期限(月)" 24 112 90))
$cmbMonths = New-Object System.Windows.Forms.ComboBox
$cmbMonths.Location = New-Object System.Drawing.Point(120, 110)
$cmbMonths.Size = New-Object System.Drawing.Size(140, 28)
$cmbMonths.DropDownStyle = "DropDownList"
[void]$cmbMonths.Items.Add("1")
[void]$cmbMonths.Items.Add("6")
$cmbMonths.SelectedIndex = 1
$form.Controls.Add($cmbMonths)

$form.Controls.Add((New-Label "设备数" 280 112 70))
$txtDevices = New-TextBox 350 110 110
$txtDevices.Text = "1"
$form.Controls.Add($txtDevices)

$form.Controls.Add((New-Label "学校备注" 24 156 90))
$txtSchool = New-TextBox 120 154 340
$form.Controls.Add($txtSchool)

$form.Controls.Add((New-Label "其他备注" 24 200 90))
$txtNotes = New-TextBox 120 198 340
$form.Controls.Add($txtNotes)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = New-Object System.Drawing.Point(24, 250)
$lblStatus.Size = New-Object System.Drawing.Size(450, 70)
$lblStatus.ForeColor = [System.Drawing.Color]::DimGray
if (Test-Path -LiteralPath $Secret) {
  $lblStatus.Text = "私钥状态：已就绪（keys\private.key）`r`n输出目录：output\"
} else {
  $lblStatus.Text = "私钥状态：未找到，请先点击「生成密钥」`r`n输出目录：output\"
  $lblStatus.ForeColor = [System.Drawing.Color]::Firebrick
}
$form.Controls.Add($lblStatus)

$btnIssue = New-Object System.Windows.Forms.Button
$btnIssue.Text = "签发授权"
$btnIssue.Location = New-Object System.Drawing.Point(120, 340)
$btnIssue.Size = New-Object System.Drawing.Size(120, 36)
$form.Controls.Add($btnIssue)

$btnOpen = New-Object System.Windows.Forms.Button
$btnOpen.Text = "打开输出目录"
$btnOpen.Location = New-Object System.Drawing.Point(250, 340)
$btnOpen.Size = New-Object System.Drawing.Size(120, 36)
$form.Controls.Add($btnOpen)

$btnKeygen = New-Object System.Windows.Forms.Button
$btnKeygen.Text = "生成密钥"
$btnKeygen.Location = New-Object System.Drawing.Point(380, 340)
$btnKeygen.Size = New-Object System.Drawing.Size(80, 36)
$form.Controls.Add($btnKeygen)

$btnIssue.Add_Click({
  try {
    Ensure-Dirs
    if (-not (Test-Path -LiteralPath $Secret)) {
      [System.Windows.Forms.MessageBox]::Show("未找到私钥 keys\private.key，请先生成密钥。", "提示") | Out-Null
      return
    }

    $to = $txtTo.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($to)) {
      [System.Windows.Forms.MessageBox]::Show("请填写授权对象名称。", "提示") | Out-Null
      return
    }

    $scopeMap = @{ 0 = "person"; 1 = "school"; 2 = "device" }
    $scope = $scopeMap[$cmbScope.SelectedIndex]
    $months = [string]$cmbMonths.SelectedItem
    $maxDev = $txtDevices.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($maxDev)) { $maxDev = "1" }
    if ($maxDev -notmatch '^\d+$') {
      [System.Windows.Forms.MessageBox]::Show("设备数请填写正整数。", "提示") | Out-Null
      return
    }

    $safeTo = ($to -replace '[\\/:*?"<>|]', "_")
    $ts = Get-Date -Format "yyyyMMdd-HHmmss"
    $outFile = Join-Path $OutDir ("{0}-{1}-{2}.ttmlic" -f $scope, $safeTo, $ts)

    $args = @(
      "issue",
      "--secret", (Quote-Arg $Secret),
      "--scope", $scope,
      "--to", (Quote-Arg $to),
      "--months", $months,
      "--max-devices", $maxDev,
      "--notes", (Quote-Arg $txtNotes.Text.Trim()),
      "--school-note", (Quote-Arg $txtSchool.Text.Trim()),
      "--out", (Quote-Arg $outFile)
    ) -join " "

    $result = Invoke-Issuer $args
    if ($result.ExitCode -ne 0) {
      $msg = if ($result.StdErr) { $result.StdErr } else { $result.StdOut }
      [System.Windows.Forms.MessageBox]::Show(
        "签发失败：`r`n$msg",
        "失败",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
      ) | Out-Null
      return
    }

    $lblStatus.ForeColor = [System.Drawing.Color]::SeaGreen
    $lblStatus.Text = "签发成功：`r`n$outFile"
    [System.Windows.Forms.MessageBox]::Show("授权文件已生成：`r`n$outFile", "成功") | Out-Null
  } catch {
    [System.Windows.Forms.MessageBox]::Show(
      "发生错误：`r`n$($_.Exception.Message)",
      "错误",
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
  }
})

$btnOpen.Add_Click({
  Ensure-Dirs
  Start-Process explorer.exe $OutDir
})

$btnKeygen.Add_Click({
  $confirm = [System.Windows.Forms.MessageBox]::Show(
    "生成新密钥后，需要把新公钥同步写入安装包，旧安装包将无法校验新签发的授权。`r`n确定继续吗？",
    "确认",
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    [System.Windows.Forms.MessageBoxIcon]::Warning
  )
  if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) { return }

  try {
    Ensure-Dirs
    $result = Invoke-Issuer ("keygen --out-dir " + (Quote-Arg $KeysDir))
    if ($result.ExitCode -ne 0) {
      $msg = if ($result.StdErr) { $result.StdErr } else { $result.StdOut }
      [System.Windows.Forms.MessageBox]::Show(
        "生成失败：`r`n$msg",
        "失败",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
      ) | Out-Null
      return
    }

    $lblStatus.ForeColor = [System.Drawing.Color]::DimGray
    $lblStatus.Text = "私钥状态：已就绪（keys\private.key）`r`n请备份私钥，并把公钥交给开发者写入安装包。"
    [System.Windows.Forms.MessageBox]::Show("密钥已生成。`r`n$($result.StdOut)", "完成") | Out-Null
  } catch {
    [System.Windows.Forms.MessageBox]::Show(
      "发生错误：`r`n$($_.Exception.Message)",
      "错误",
      [System.Windows.Forms.MessageBoxButtons]::OK,
      [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
  }
})

[void]$form.ShowDialog()
