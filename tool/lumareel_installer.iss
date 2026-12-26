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
ChangesAssociations=no
VersionInfoVersion={#AppVersion}.{#AppBuild}
VersionInfoProductVersion={#AppVersion}.{#AppBuild}
VersionInfoTextVersion={#AppVersion}
VersionInfoProductTextVersion={#AppVersion}
VersionInfoCompany=Lumareel
VersionInfoDescription=Lumareel desktop video player Setup
VersionInfoProductName=Lumareel
DisableReadyMemo=no
ShowLanguageDialog=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Excludes: "Install-Lumareel.ps1"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Lumareel"; Filename: "{app}\lumareel.exe"; WorkingDir: "{app}"; IconFilename: "{app}\lumareel.exe"; Comment: "Lumareel desktop video player"
Name: "{autodesktop}\Lumareel"; Filename: "{app}\lumareel.exe"; WorkingDir: "{app}"; IconFilename: "{app}\lumareel.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\lumareel.exe"; Description: "{cm:LaunchProgram,Lumareel}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; The uninstaller removes installed files. User data (%APPDATA%\com.lumareel\lumareel),
; screenshots, recordings and downloaded media are intentionally kept.
Type: filesandordirs; Name: "{app}\data"
Type: filesandordirs; Name: "{app}\tool"
