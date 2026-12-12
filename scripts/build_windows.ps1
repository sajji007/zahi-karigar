# Builds Zahi Karigar Pro and the License Generator for Windows, then the installers.
# Run in PowerShell on a Windows 10/11 PC with Flutter, Visual Studio 2022
# ("Desktop development with C++") and Inno Setup 6 installed.
#
#   $env:ZK_LICENSE_PUBKEYS = "KID:BASE64"   # from License Generator > Signing key
#   .\scripts\build_windows.ps1 -Version 1.0.0
#
# NOT RUN by the developer: Windows builds cannot be made on the Linux build machine.
param([string]$Version = "1.0.0", [int]$Build = 1)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

if (-not $env:ZK_LICENSE_PUBKEYS) {
  Write-Error "Set ZK_LICENSE_PUBKEYS first (License Generator > Signing key). Without it the app cannot accept any licence."
}

Push-Location "$root\packages\zahi_license"; dart pub get; dart test; Pop-Location

Push-Location "$root\app"
flutter pub get
flutter test
flutter build windows --release --build-name=$Version --build-number=$Build `
  "--dart-define=ZK_LICENSE_PUBKEYS=$env:ZK_LICENSE_PUBKEYS"
Pop-Location

Push-Location "$root\license_generator"
flutter pub get
flutter test
flutter build windows --release --build-name=$Version --build-number=$Build
Pop-Location

$iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
& $iscc "/DAppVersion=$Version" "$root\installer\zahi_karigar_pro.iss"
& $iscc "/DAppVersion=$Version" "$root\installer\license_generator.iss"
Write-Host "Installers are in $root\installer\Output"
