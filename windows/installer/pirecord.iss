; Instalador de Pirecord para Windows (Inno Setup 6). Lo compila el flujo de
; GitHub (.github/workflows/release.yml):
;   iscc /DAppVersion=1.0.0.3001 /DSourceDir=<build\windows\x64\runner\Release> pirecord.iss
;
; El AppId es fijo: una versión nueva se instala encima de la anterior (cierra la
; app si está abierta) y las notas no se tocan, porque viven en %APPDATA%, no en
; la carpeta de la app. Se instala para el usuario, sin pedir administrador.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

[Setup]
AppId={{51CD814E-DA2A-473E-9056-571A457C7CD6}
AppName=Pirecord
AppVersion={#AppVersion}
AppVerName=Pirecord {#AppVersion}
AppPublisher=Pirecord
DefaultDirName={localappdata}\Programs\Pirecord
DefaultGroupName=Pirecord
DisableProgramGroupPage=yes
DisableDirPage=yes
PrivilegesRequired=lowest
OutputBaseFilename=pirecord-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\Pirecord.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "it"; MessagesFile: "compiler:Languages\Italian.isl"
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\Pirecord"; Filename: "{app}\Pirecord.exe"
Name: "{autodesktop}\Pirecord"; Filename: "{app}\Pirecord.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Pirecord.exe"; Description: "{cm:LaunchProgram,Pirecord}"; Flags: nowait postinstall skipifsilent
; Actualización desde la app (instala en silencio): volver a abrirla.
Filename: "{app}\Pirecord.exe"; Flags: nowait; Check: WizardSilent
