; Inno Setup script for the Zahi Tech License Generator (Windows).
; Install this ONLY on Zahi Tech's own computer. Never give it to customers.
;   iscc /DAppVersion=1.0.0 installer\license_generator.iss
; The signing key is not part of the installer. It is created on first run
; (or imported from its USB backup) and lives in Documents\Zahi Tech License Generator.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppName "Zahi Tech License Generator"
#define AppExe "ZahiLicenseGenerator.exe"
#define BuildDir "..\license_generator\build\windows\x64\runner\Release"

[Setup]
AppId={{DE530503-CE1B-46D2-9904-490131911493}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=Zahi Tech
DefaultDirName={autopf}\Zahi Tech\License Generator
DefaultGroupName=Zahi Tech
UninstallDisplayIcon={app}\{#AppExe}
OutputDir=Output
OutputBaseFilename=ZahiLicenseGenerator-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
PrivilegesRequired=admin

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "redist\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "redist\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "redist\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
