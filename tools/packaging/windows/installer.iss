#define MyAppName "Open Integration Engine"
#ifndef MyAppVersion
  #define MyAppVersion "4.7.0"
#endif
#define MyAppPublisher "Open Integration Engine Project"
#define MyAppURL "https://openintegrationengine.org"
#define MyAppExeName "oieservice.exe"

#ifndef OutputBaseFilename
  #define OutputBaseFilename "oie_windows-x64_4.7.0-with-JRE"
#endif
#ifndef IncludeJre
  #define IncludeJre "true"
#endif
#ifndef ArchMode
  #define ArchMode "x64compatible"
#endif

[Setup]
AppId={{4145-9206-7630-8076}}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
OutputDir=installer
OutputBaseFilename={#OutputBaseFilename}
Compression=lzma2/max
SolidCompression=yes
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode={#ArchMode}

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[CustomMessages]
english.DeleteDataPrompt=Do you also want to remove local data, certificates, and configuration files?
spanish.DeleteDataPrompt=¿Desea eliminar también los datos locales, certificados y archivos de configuración?

[Files]
; 1. Bundle JRE directory when IncludeJre is enabled
#if IncludeJre == "true"
Source: "jre\*"; DestDir: "{app}\jre"; Flags: ignoreversion recursesubdirs createallsubdirs
#endif

; 2. Copy application files excluding installer scripts, Unix launchers, conf, and jre
Source: "*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Excludes: "installer.iss,installer\*,conf\*,oieserver,oieserver.ps1,jre\*"

; 3. Preserve existing configuration files during upgrades
Source: "conf\*"; DestDir: "{app}\conf"; Flags: onlyifdoesntexist recursesubdirs createallsubdirs

[Dirs]
Name: "{app}\appdata"
Name: "{app}\logs"

[Icons]
#if IncludeJre == "true"
Name: "{group}\{#MyAppName} CLI"; Filename: "{app}\jre\bin\java.exe"; Parameters: "-jar ""{app}\mirth-cli-launcher.jar"""; WorkingDir: "{app}"
#else
Name: "{group}\{#MyAppName} CLI"; Filename: "java.exe"; Parameters: "-jar ""{app}\mirth-cli-launcher.jar"""; WorkingDir: "{app}"
#endif
Name: "{group}\Uninstall {#MyAppName}"; Filename: "{uninstallexe}"

[Run]
Filename: "{app}\{#MyAppExeName}"; Parameters: "install"; Flags: runhidden
Filename: "{app}\{#MyAppExeName}"; Parameters: "start"; Flags: runhidden

[UninstallRun]
Filename: "{app}\{#MyAppExeName}"; Parameters: "stop"; Flags: runhidden
Filename: "taskkill.exe"; Parameters: "/F /IM {#MyAppExeName} /T"; Flags: runhidden
Filename: "{app}\{#MyAppExeName}"; Parameters: "uninstall"; Flags: runhidden

[UninstallDelete]
Type: filesandordirs; Name: "{app}\jre"
Type: files; Name: "{app}\*.*"
Type: dirifempty; Name: "{app}"

[Code]
var
  DeleteUserData: Boolean;

function InitializeUninstall(): Boolean;
begin
  Result := True;
  DeleteUserData := MsgBox(CustomMessage('DeleteDataPrompt'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if (CurUninstallStep = usPostUninstall) and DeleteUserData then
  begin
    DelTree(ExpandConstant('{app}\appdata'), True, True, True);
    DelTree(ExpandConstant('{app}\logs'), True, True, True);
    DelTree(ExpandConstant('{app}\conf'), True, True, True);
    RemoveDir(ExpandConstant('{app}'));
  end;
end;
