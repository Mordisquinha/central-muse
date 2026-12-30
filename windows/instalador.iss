; Instalador do Central Muse para Windows. Só para a pessoa que instala: não pede administrador.
#ifndef Versao
  #define Versao "1.1"
#endif
#ifndef Pasta
  #define Pasta "saida\app"
#endif
#ifndef Destino
  #define Destino "saida"
#endif
#define Tarefa "CentralMuse.Versoes"

[Setup]
AppId={{7C1D8D0E-5B0F-4B57-9A53-2E1C6E1B7A41}
AppName=Central Muse
AppVersion={#Versao}
AppVerName=Central Muse {#Versao}
AppPublisher=Central Muse
AppPublisherURL=https://github.com/Mordisquinha/central-muse
VersionInfoVersion={#Versao}
VersionInfoProductName=Central Muse
VersionInfoProductTextVersion={#Versao}
VersionInfoDescription=Instalador do Central Muse
PrivilegesRequired=lowest
DefaultDirName={localappdata}\Programs\Central Muse
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableReadyPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.17763
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
SetupIconFile=icone.ico
UninstallDisplayIcon={app}\CentralMuse.exe
UninstallDisplayName=Central Muse
ShowLanguageDialog=no
CloseApplications=no
RestartApplications=no
OutputDir={#Destino}
OutputBaseFilename=Central-Muse-Windows

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "atalho"; Description: "Criar um atalho na área de trabalho"

[InstallDelete]
; Arquivo que saiu do app numa versão nova não fica para trás.
Type: filesandordirs; Name: "{app}\casca"

[Files]
Source: "{#Pasta}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs
; O navegador que o app usa. Já vem no Windows 11 e na maioria dos 10; só roda se faltar.
Source: "{#Pasta}\..\MicrosoftEdgeWebview2Setup.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall; Check: FaltaNavegador

[Icons]
Name: "{autoprograms}\Central Muse"; Filename: "{app}\CentralMuse.exe"; AppUserModelID: "CentralMuse.App"
Name: "{autodesktop}\Central Muse"; Filename: "{app}\CentralMuse.exe"; AppUserModelID: "CentralMuse.App"; Tasks: atalho

[Registry]
; O clique na notificação volta ao app por este endereço.
Root: HKCU; Subkey: "Software\Classes\centralmuse"; ValueType: string; ValueData: "URL:Central Muse"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\centralmuse"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKCU; Subkey: "Software\Classes\centralmuse\shell\open\command"; ValueType: string; ValueData: """{app}\CentralMuse.exe"" ""%1"""
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\CentralMuse.App"; ValueType: string; ValueName: "DisplayName"; ValueData: "Central Muse"; Flags: uninsdeletekey

[Run]
Filename: "{tmp}\MicrosoftEdgeWebview2Setup.exe"; Parameters: "/silent /install"; StatusMsg: "Instalando o navegador WebView2, da Microsoft..."; Check: FaltaNavegador
Filename: "{app}\CentralMuse.exe"; Description: "Abrir o Central Muse"; Flags: nowait postinstall skipifsilent
; Atualização pedida de dentro do app: reabre sozinho.
Filename: "{app}\CentralMuse.exe"; Parameters: "--esperar"; Flags: nowait; Check: Reabrir

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /F /TN {#Tarefa}"; Flags: runhidden; RunOnceId: "Versoes"

[Code]
const
  Navegador = 'SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}';
  Aberto = 'CentralMuse.Aberto';

function TemVersao(Raiz: Integer; Chave: String): Boolean;
var V: String;
begin
  Result := RegQueryStringValue(Raiz, Chave, 'pv', V) and (V <> '') and (V <> '0.0.0.0');
end;

function FaltaNavegador: Boolean;
begin
  Result := not (TemVersao(HKLM32, Navegador) or TemVersao(HKCU, Navegador));
end;

function Reabrir: Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:REABRIR|0}') = '1');
end;

{ O app aberto segura os arquivos. Numa atualização ele já está saindo; senão, a pessoa fecha. }
function EsperarSair(Segundos: Integer): Boolean;
var I: Integer;
begin
  for I := 1 to Segundos * 5 do
  begin
    if not CheckForMutexes(Aberto) then break;
    Sleep(200);
  end;
  Result := not CheckForMutexes(Aberto);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var Codigo: Integer;
begin
  Result := '';
  { Uma ronda no meio também seguraria os arquivos. }
  Exec(ExpandConstant('{sys}\schtasks.exe'), '/End /TN {#Tarefa}', '', SW_HIDE, ewWaitUntilTerminated, Codigo);
  while not EsperarSair(20) do
    if WizardSilent or (MsgBox('O Central Muse está aberto. Clique com o botão direito no ícone dele, ao lado do relógio, escolha Sair e depois clique em Repetir.', mbConfirmation, MB_RETRYCANCEL) = IDCANCEL) then
    begin
      Result := 'O Central Muse ainda está aberto.';
      exit;
    end;
end;

function InitializeUninstall: Boolean;
begin
  Result := EsperarSair(1);
  if not Result then
    SuppressibleMsgBox('Feche o Central Muse antes de desinstalar: botão direito no ícone ao lado do relógio, Sair.', mbError, MB_OK, IDOK);
end;

procedure CurUninstallStepChanged(Passo: TUninstallStep);
begin
  if (Passo = usPostUninstall) and DirExists(ExpandConstant('{localappdata}\Central Muse')) then
    { Em desinstalação silenciosa a resposta é Não: ninguém perde login sem dizer sim. }
    if SuppressibleMsgBox('Apagar também os logins e a lista de agentes guardados neste PC?', mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) = IDYES then
      DelTree(ExpandConstant('{localappdata}\Central Muse'), True, True, True);
end;
