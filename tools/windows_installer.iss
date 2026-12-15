; Build with tools/build_windows_installer.ps1.
#ifndef BundleDir
  #error BundleDir must point to the staged Windows release.
#endif

[Setup]
AppId={{B20BE21D-731B-4DE3-9574-4495880285C0}
AppName=Hopboard
AppVersion={#AppVersion}
AppPublisher=Hopboard
VersionInfoVersion={#FileVersion}
DefaultDirName={localappdata}\Programs\Hopboard
DefaultGroupName=Hopboard
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename=Hopboard-Setup-{#AppVersion}-x64
SetupIconFile={#AppIcon}
UninstallDisplayIcon={app}\hopboard.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter=*.exe,*.dll
RestartApplications=no
SetupLogging=yes

[Tasks]
Name: desktopicon; Description: "Create a &desktop shortcut"; GroupDescription: "Shortcuts:"; Flags: unchecked
Name: autostart; Description: "Launch Hopboard in the tray at Windows sign-in"; Flags: unchecked; Check: IsFreshInstall

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Hopboard"; Filename: "{app}\hopboard.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Hopboard"; Filename: "{app}\hopboard.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "Hopboard"; ValueData: """{app}\hopboard.exe"" --start-in-tray"; Tasks: autostart

[Run]
Filename: "{app}\hopboard.exe"; WorkingDir: "{app}"; Description: "Open Hopboard"; Flags: nowait postinstall skipifsilent

[Messages]
SetupAppRunningError=Hopboard is running. Choose Quit from its system tray menu, then click OK to continue. Closing its window keeps it running.
UninstallAppRunningError=Hopboard is running. Choose Quit from its system tray menu, then click OK to continue.

[UninstallDelete]
Type: filesandordirs; Name: "{localappdata}\Hopboard\Received"
Type: filesandordirs; Name: "{localappdata}\LocalClipboard\Updates"

[Code]
const
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  HopboardUninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{B20BE21D-731B-4DE3-9574-4495880285C0}_is1';
  HopboardMutex = 'Local\LocalClipboard.v1';
  WmEndSession = $0016;
  EndSessionCloseApp = 1;

var
  PreviousInstall: String;

function InitializeSetup(): Boolean;
begin
  RegQueryStringValue(HKCU64, HopboardUninstallKey, 'InstallLocation', PreviousInstall);
  Result := True;
end;

function InitializeUninstall(): Boolean;
var
  AppWindow: HWND;
  WaitedMs: Integer;
begin
  if CheckForMutexes(HopboardMutex) then
  begin
    AppWindow := FindWindowByWindowName('Hopboard');
    if AppWindow <> 0 then
    begin
      PostMessage(AppWindow, WmEndSession, 1, EndSessionCloseApp);
      WaitedMs := 0;
      while CheckForMutexes(HopboardMutex) and (WaitedMs < 5000) do
      begin
        Sleep(100);
        WaitedMs := WaitedMs + 100;
      end;
    end;
  end;

  if CheckForMutexes(HopboardMutex) then
  begin
    if not UninstallSilent then
      MsgBox('Hopboard is running. Choose Quit from its system tray menu, then try uninstalling again.', mbError, MB_OK);
    Result := False;
  end
  else
    Result := True;
end;

function IsFreshInstall(): Boolean;
begin
  Result := PreviousInstall = '';
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if (CurStep = ssPostInstall) and (PreviousInstall <> '') and
     (CompareText(RemoveBackslashUnlessRoot(PreviousInstall), ExpandConstant('{app}')) = 0) then
    DeleteFile(ExpandConstant('{app}\local_clipboard.exe'));
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Command: String;
begin
  if (CurUninstallStep = usUninstall) and
     RegQueryStringValue(HKCU, RunKey, 'Hopboard', Command) and
     (CompareText(Command, ExpandConstant('"{app}\hopboard.exe" --start-in-tray')) = 0) then
    RegDeleteValue(HKCU, RunKey, 'Hopboard');
end;
