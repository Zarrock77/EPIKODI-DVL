; DVL installer for Windows (ADR 0007), built with Inno Setup 6:
;   iscc /DVersion=<x.y.z> /DBundle=<folder> /DOutputName=<file name> packaging\windows\dvl.iss
; Bundle is the Flutter Release folder with mediad.exe copied next to dvl.exe. The installer is
; written to packaging\windows\Output.

#ifndef Version
  #error Pass /DVersion=<x.y.z>
#endif
#ifndef Bundle
  #error Pass /DBundle=<folder of dvl.exe and mediad.exe>
#endif
#ifndef OutputName
  #define OutputName "dvl-setup"
#endif

[Setup]
; Never change this id: installing a new version replaces the installed one because of it.
AppId={{3D370D5D-1AEE-4D8F-84BE-E3A1C052A55B}
AppName=DVL
AppVersion={#Version}
AppPublisher=DVL group
DefaultDirName={autopf}\DVL
DisableProgramGroupPage=yes
; For all users by default (C:\Program Files\DVL); the dialog offers "only for me" without admin rights.
PrivilegesRequired=admin
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile=..\..\docs\design\logo\png\dvl.ico
UninstallDisplayIcon={app}\dvl.exe
OutputBaseFilename={#OutputName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
; Asks to close a running DVL before replacing its files.
CloseApplications=yes

[Tasks]
Name: desktopicon; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[Files]
Source: "{#Bundle}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\DVL"; Filename: "{app}\dvl.exe"
Name: "{autodesktop}\DVL"; Filename: "{app}\dvl.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\dvl.exe"; Description: "{cm:LaunchProgram,DVL}"; Flags: nowait postinstall skipifsilent
