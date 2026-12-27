; Lumareel Windows installer (Inno Setup 6).
; Normally invoked by tool\package_windows.ps1 with /DAppVersion, /DAppBuild,
; /DStageDir and /DOutputDir defined on the compiler command line.

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef AppBuild
  #define AppBuild "0"
#endif
#ifndef StageDir
  #define StageDir AddBackslash(SourcePath) + "..\build\package\Lumareel-" + AppVersion + "-windows-x64"
#endif
#ifndef OutputDir
  #define OutputDir AddBackslash(SourcePath) + "..\dist"
#endif

[Setup]
AppId={{8E9A7C3D-5B8F-4A2E-9C1D-3F7A6B2E4D10}
AppName=Lumareel
AppVersion={#AppVersion}
AppVerName=Lumareel {#AppVersion}
AppPublisher=Lumareel
AppPublisherURL=https://github.com/flyu518/lumareel
AppSupportURL=https://github.com/flyu518/lumareel
AppUpdatesURL=https://github.com/flyu518/lumareel
AppCopyright=Copyright (C) 2026 Lumareel
DefaultDirName={autopf}\Lumareel
DefaultGroupName=Lumareel
DisableProgramGroupPage=yes
DisableWelcomePage=no
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
OutputDir={#OutputDir}
OutputBaseFilename=Lumareel-{#AppVersion}-windows-x64-setup
SetupIconFile={#SourcePath}\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\lumareel.exe
UninstallDisplayName=Lumareel {#AppVersion}
Compression=lzma2/max
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
ChangesAssociations=yes
VersionInfoVersion={#AppVersion}.{#AppBuild}
VersionInfoProductVersion={#AppVersion}.{#AppBuild}
VersionInfoTextVersion={#AppVersion}
VersionInfoProductTextVersion={#AppVersion}
VersionInfoCompany=Lumareel
VersionInfoDescription=Lumareel desktop video player Setup
VersionInfoProductName=Lumareel
DisableReadyMemo=no
ShowLanguageDialog=no
MissingMessagesWarning=yes
NotRecognizedMessagesWarning=yes

[Languages]
; Chinese is listed first so it is the fallback default; Inno Setup auto-detects
; the Windows UI language and uses English on non-Chinese systems.
Name: "chinese"; MessagesFile: "{#SourcePath}\..\packaging\ChineseSimplified.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
english.AdditionalTasks=Additional tasks:
english.FileAssocTask=Add Lumareel to the "Open with" menu for common video files (.mp4, .mkv, .webm, .mov, .m4v, .avi, .ts, .flv, .wmv)
chinese.AdditionalTasks=附加任务：
chinese.FileAssocTask=将 Lumareel 加入常见视频文件（.mp4、.mkv、.webm、.mov、.m4v、.avi、.ts、.flv、.wmv）的“打开方式”菜单

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "fileassoc"; Description: "{cm:FileAssocTask}"; GroupDescription: "{cm:AdditionalTasks}"

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Excludes: "Install-Lumareel.ps1"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Lumareel"; Filename: "{app}\lumareel.exe"; WorkingDir: "{app}"; IconFilename: "{app}\lumareel.exe"; Comment: "Lumareel desktop video player"
Name: "{autodesktop}\Lumareel"; Filename: "{app}\lumareel.exe"; WorkingDir: "{app}"; IconFilename: "{app}\lumareel.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\lumareel.exe"; Description: "{cm:LaunchProgram,Lumareel}"; Flags: nowait postinstall skipifsilent

[Registry]
; Register the application and ProgID so Lumareel appears in the Windows "Open with"
; menu without overriding the user's existing default player. All entries live under
; HKA (HKCU for per-user installs, HKLM for all-users installs) and are removed by
; the uninstaller.
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "Lumareel"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\lumareel.exe,0"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\lumareel.exe"" ""%1"""; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".mp4"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".mkv"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".webm"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".mov"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".m4v"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".avi"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".ts"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".flv"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Applications\lumareel.exe\SupportedTypes"; ValueType: string; ValueName: ".wmv"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\Lumareel.VideoFile"; ValueType: string; ValueName: ""; ValueData: "Lumareel Video File"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Lumareel.VideoFile\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\lumareel.exe,0"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\Lumareel.VideoFile\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\lumareel.exe"" ""%1"""; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\.mp4\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.mkv\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.webm\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.mov\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.m4v\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.avi\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.ts\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.flv\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc
Root: HKA; Subkey: "Software\Classes\.wmv\OpenWithProgids"; ValueType: string; ValueName: "Lumareel.VideoFile"; ValueData: ""; Flags: uninsdeletevalue; Tasks: fileassoc

[UninstallDelete]
; The uninstaller removes installed files. User data (%APPDATA%\com.lumareel\lumareel),
; screenshots, recordings and downloaded media are intentionally kept.
Type: filesandordirs; Name: "{app}\data"
Type: filesandordirs; Name: "{app}\tool"
