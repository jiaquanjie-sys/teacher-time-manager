; 时间工作台 · Flutter Desktop Windows 安装包
; 与旧 Tauri NSIS（0.1.17，卸载键按产品名）分离：本脚本使用独立 AppId。
; 不下载、不安装 WebView2。不删除用户数据目录。

#define MyAppName "时间工作台"
#define MyAppVersion "0.2.51"
#define MyAppPublisher "TeacherTimeManager"
#define MyAppExeName "teacher_time_manager.exe"
; 花括号需成对写出，Inno 将 {{ 解析为 {
#define MyAppId "{{9F2E8C41-6A7B-4D13-BE5A-71C0D4A8F620}"

#ifndef ReleaseDir
  #define ReleaseDir "..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "output"
#endif

[Setup]
AppId={#MyAppId}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppCopyright=Copyright (C) 2026 TeacherTimeManager
DefaultDirName={localappdata}\Programs\TeacherTimeManager
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir={#OutputDir}
OutputBaseFilename=TeacherTimeManager-Setup-{#MyAppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
UninstallDisplayName={#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
CloseApplications=yes
RestartApplications=no
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
MinVersion=10.0
SetupLogging=yes
InfoBeforeFile=upgrade-notice.txt
; 与旧 Tauri「教师自我时间管理」卸载键不同，避免互相覆盖
UsePreviousAppDir=yes
DisableWelcomePage=no

#ifexist "..\windows\runner\resources\app_icon.ico"
SetupIconFile=..\windows\runner\resources\app_icon.ico
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Messages]
english.WelcomeLabel2=This will install {#MyAppName} {#MyAppVersion} on your computer.%n%nSign in to your cloud account to migrate old standalone data automatically. Close the old application before migration.

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional icons:"; Flags: checkedonce

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Excludes: "*.pdb,*.exp,*.lib,native_assets.json"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent

[Code]
function InitializeUninstall(): Boolean;
begin
  { User data lives outside the install dir; do not delete Documents\TeacherTimeManager. }
  Result := True;
end;
