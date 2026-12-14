; Inno Setup script for Zahi Karigar Pro (Windows).
; Build the app first (see scripts\build_windows.ps1), then:
;   iscc /DAppVersion=1.0.0 installer\zahi_karigar_pro.iss
; Output: installer\Output\ZahiKarigarPro-Setup-<version>.exe
;
; Upgrades: keep AppId the same forever. Installing a newer version over an
; older one replaces program files only. Customer data lives in
; %APPDATA%\Zahi Tech\Zahi Karigar Pro and is never touched by setup or by
; uninstall. The app takes a safety backup before upgrading its database.

#ifndef AppVersion
  #define AppVersion "1.2.0"
#endif
#define AppName "Zahi Karigar Pro"
#define AppExe "ZahiKarigarPro.exe"
#define BuildDir "..\app\build\windows\x64\runner\Release"

[Setup]
AppId={{82FD2E9A-92B4-4D2D-916C-8E7CFAC27155}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Zahi Tech
DefaultDirName={autopf}\Zahi Tech\Zahi Karigar Pro
DefaultGroupName=Zahi Karigar Pro
UninstallDisplayIcon={app}\{#AppExe}
SetupIconFile=..\app\windows\runner\resources\app_icon.ico
OutputDir=Output
OutputBaseFilename=ZahiKarigarPro-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
PrivilegesRequired=admin
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Microsoft Visual C++ runtime. Flutter apps need it; copy these three files
; from C:\Windows\System32 of the build PC into installer\redist\ (allowed by
; Microsoft's redistribution terms for the Visual C++ runtime).
Source: "redist\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "redist\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "redist\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; Only program files are removed. Business data and backups stay on the PC.
