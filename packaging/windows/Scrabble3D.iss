#ifndef AppVersion
  #define AppVersion "4.0.14"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\stage"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\artifacts"
#endif

[Setup]
AppId=Scrabble3D-5c332bc8-d7f8-4296-841a-0c7873c0a731
AppName=Scrabble3D
AppVersion={#AppVersion}
DefaultDirName={autopf}\Scrabble3D
DefaultGroupName=Scrabble3D
OutputDir={#OutputDir}
OutputBaseFilename=Scrabble3D-{#AppVersion}-Windows-x64-Setup
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
PrivilegesRequired=admin
LicenseFile={#SourceDir}\LICENSE
SetupIconFile={#SourceDir}\Scrabble3D.ico
UninstallDisplayIcon={app}\Scrabble3D.exe

[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Scrabble3D"; Filename: "{app}\Scrabble3D.exe"
Name: "{autodesktop}\Scrabble3D"; Filename: "{app}\Scrabble3D.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Scrabble3D.exe"; Description: "Launch Scrabble3D"; Flags: nowait postinstall skipifsilent
