; Inno Setup script for the VALOWISH Windows installer.
; Built in CI: ISCC /DAppVersion=<version> /DSourceDir=<Release folder> /DOutputDir=<dist> /DIconFile=<app_icon.ico> tool\windows_installer.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif

[Setup]
AppId={{7D3E2A91-4C5B-4F8E-A1D2-9B6C0E4F7A23}
AppName=VALOWISH
AppVersion={#AppVersion}
AppPublisher=Alex Godly
DefaultDirName={autopf}\VALOWISH
DefaultGroupName=VALOWISH
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename=VALOWISH-{#AppVersion}-Windows-x64-Setup
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\VALOWISH.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\VALOWISH"; Filename: "{app}\VALOWISH.exe"
Name: "{autodesktop}\VALOWISH"; Filename: "{app}\VALOWISH.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\VALOWISH.exe"; Description: "Open VALOWISH"; Flags: nowait postinstall skipifsilent
