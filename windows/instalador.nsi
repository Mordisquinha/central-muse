; Instalador do Central Muse para Windows. Só para a pessoa que instala: não pede administrador.
; Gerado por montar.sh, em qualquer sistema. /S instala calado; /REABRIR=1 abre o app no fim de uma instalação calada.
Unicode true
ManifestDPIAware true
ManifestSupportedOS all
RequestExecutionLevel user
SetCompressor /SOLID lzma
!include MUI2.nsh
!include LogicLib.nsh
!include WinVer.nsh
!include x64.nsh
!include FileFunc.nsh

!ifndef VERSAO
  !error "Use montar.sh"
!endif
!define TAREFA "CentralMuse.Versoes"
!define DESINSTALAR "Software\Microsoft\Windows\CurrentVersion\Uninstall\CentralMuse"
!define NAVEGADOR "SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"

Name "Central Muse"
OutFile "${SAIDA}"
InstallDir "$LOCALAPPDATA\Programs\Central Muse"
BrandingText "Central Muse ${VERSAO}"
VIProductVersion "${VERSAO4}"
VIAddVersionKey ProductName "Central Muse"
VIAddVersionKey ProductVersion "${VERSAO}"
VIAddVersionKey FileVersion "${VERSAO}"
VIAddVersionKey FileDescription "Instalador do Central Muse"
VIAddVersionKey LegalCopyright "App não oficial, sem ligação com a Meta"

!define MUI_ICON "icone.ico"
!define MUI_UNICON "icone.ico"
!define MUI_WELCOMEFINISHPAGE_BITMAP "lateral.bmp"
!define MUI_WELCOMEPAGE_TITLE "Seus agentes Muse, uma janela só"
!define MUI_WELCOMEPAGE_TEXT "O Central Muse ${VERSAO} será instalado só para você, sem precisar de administrador.$\r$\n$\r$\nCada conta do Muse fica separada das outras. Você entra na página oficial; o app não vê a sua senha.$\r$\n$\r$\nApp não oficial, sem ligação com a Meta."
!define MUI_FINISHPAGE_TITLE "Pronto para usar"
!define MUI_FINISHPAGE_TEXT "Abra o Central Muse, clique em Adicionar agente e entre na conta."
!define MUI_FINISHPAGE_RUN "$INSTDIR\CentralMuse.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Abrir o Central Muse"
!define MUI_FINISHPAGE_SHOWREADME ""
!define MUI_FINISHPAGE_SHOWREADME_TEXT "Criar um atalho na área de trabalho"
!define MUI_FINISHPAGE_SHOWREADME_FUNCTION AtalhoNaMesa
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "PortugueseBR"

Function AtalhoNaMesa
  CreateShortcut "$DESKTOP\Central Muse.lnk" "$INSTDIR\CentralMuse.exe"
FunctionEnd

; Espera o app sair: $0 = quantas vezes olhar, de 0,2 em 0,2 s. Volta com $1 = 1 se ele continua aberto.
!macro ESPERAR_SAIR un
Function ${un}EsperarSair
  ${Do}
    StrCpy $1 0
    System::Call 'kernel32::OpenMutexW(i 0x00100000, i 0, w "CentralMuse.Aberto") p .r2'
    ${If} $2 P<> 0
      System::Call 'kernel32::CloseHandle(p r2)'
      StrCpy $1 1
    ${EndIf}
    ${If} $1 = 0
    ${OrIf} $0 <= 0
      ${ExitDo}
    ${EndIf}
    IntOp $0 $0 - 1
    Sleep 200
  ${Loop}
FunctionEnd
!macroend
!insertmacro ESPERAR_SAIR ""
!insertmacro ESPERAR_SAIR "un."

Function .onInit
  ${IfNot} ${RunningX64}
  ${OrIfNot} ${AtLeastWin10}
  ${OrIfNot} ${AtLeastBuild} 17763
    MessageBox MB_ICONSTOP "O Central Muse precisa do Windows 10 (versão 1809) ou mais novo, de 64 bits." /SD IDOK
    SetErrorLevel 3
    Abort
  ${EndIf}
FunctionEnd

Section
  ; Numa atualização o app já está saindo; senão, a pessoa fecha.
  StrCpy $0 100
  ${IfNot} ${Silent}
    StrCpy $0 2
  ${EndIf}
  Call EsperarSair
  ${DoWhile} $1 = 1
    MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "O Central Muse está aberto.$\r$\n$\r$\nClique com o botão direito no ícone dele, ao lado do relógio, escolha Sair e depois clique em Repetir." /SD IDCANCEL IDRETRY +3
    SetErrorLevel 4
    Abort "O Central Muse ainda está aberto."
    StrCpy $0 10
    Call EsperarSair
  ${Loop}
  ; Uma ronda no meio também seguraria os arquivos.
  nsExec::Exec '"$SYSDIR\schtasks.exe" /End /TN ${TAREFA}'
  Pop $2

  ; O novo é montado ao lado e só então troca de lugar: ou fica o novo, ou volta o antigo.
  RMDir /r "$INSTDIR.novo"
  RMDir /r "$INSTDIR.velho"
  ClearErrors
  SetOutPath "$INSTDIR.novo"
  File /r "${ARQUIVOS}"
  WriteUninstaller "$INSTDIR.novo\Desinstalar.exe"
  SetOutPath "$TEMP"
  ${If} ${Errors}
    RMDir /r "$INSTDIR.novo"
    SetErrorLevel 5
    Abort "Não consegui copiar os arquivos. Confira o espaço em disco."
  ${EndIf}
  ${If} ${FileExists} "$INSTDIR\*.*"
    StrCpy $0 25
    ${Do}
      Rename "$INSTDIR" "$INSTDIR.velho"
      ${IfNot} ${FileExists} "$INSTDIR\*.*"
      ${OrIf} $0 <= 0
        ${ExitDo}
      ${EndIf}
      IntOp $0 $0 - 1
      Sleep 400
    ${Loop}
    ${If} ${FileExists} "$INSTDIR\*.*"
      RMDir /r "$INSTDIR.novo"
      SetErrorLevel 6
      Abort "Outro programa está usando os arquivos do Central Muse. Reinicie o PC e tente de novo."
    ${EndIf}
  ${EndIf}
  ClearErrors
  Rename "$INSTDIR.novo" "$INSTDIR"
  ${If} ${Errors}
    Rename "$INSTDIR.velho" "$INSTDIR"
    SetErrorLevel 7
    Abort "Não consegui trocar a versão. A anterior continua instalada."
  ${EndIf}
  RMDir /r "$INSTDIR.velho"

  CreateShortcut "$SMPROGRAMS\Central Muse.lnk" "$INSTDIR\CentralMuse.exe"
  ; O clique na notificação volta ao app por este endereço.
  WriteRegStr HKCU "Software\Classes\centralmuse" "" "URL:Central Muse"
  WriteRegStr HKCU "Software\Classes\centralmuse" "URL Protocol" ""
  WriteRegStr HKCU "Software\Classes\centralmuse\shell\open\command" "" '"$INSTDIR\CentralMuse.exe" "%1"'
  WriteRegStr HKCU "${DESINSTALAR}" DisplayName "Central Muse"
  WriteRegStr HKCU "${DESINSTALAR}" DisplayVersion "${VERSAO}"
  WriteRegStr HKCU "${DESINSTALAR}" DisplayIcon "$INSTDIR\CentralMuse.exe"
  WriteRegStr HKCU "${DESINSTALAR}" Publisher "Central Muse"
  WriteRegStr HKCU "${DESINSTALAR}" URLInfoAbout "https://github.com/Mordisquinha/central-muse"
  WriteRegStr HKCU "${DESINSTALAR}" InstallLocation "$INSTDIR"
  WriteRegStr HKCU "${DESINSTALAR}" UninstallString '"$INSTDIR\Desinstalar.exe"'
  WriteRegStr HKCU "${DESINSTALAR}" QuietUninstallString '"$INSTDIR\Desinstalar.exe" /S'
  WriteRegDWORD HKCU "${DESINSTALAR}" NoModify 1
  WriteRegDWORD HKCU "${DESINSTALAR}" NoRepair 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKCU "${DESINSTALAR}" EstimatedSize $0

  ; O navegador que o app usa. Já vem no Windows 11 e na maioria dos 10; só roda se faltar.
  ReadRegStr $0 HKLM "${NAVEGADOR}" "pv"
  ${If} $0 == ""
  ${OrIf} $0 == "0.0.0.0"
    ReadRegStr $0 HKCU "${NAVEGADOR}" "pv"
  ${EndIf}
  ${If} $0 == ""
  ${OrIf} $0 == "0.0.0.0"
    DetailPrint "Instalando o navegador WebView2, da Microsoft..."
    InitPluginsDir
    File "/oname=$PLUGINSDIR\webview2.exe" "${WEBVIEW2}"
    ExecWait '"$PLUGINSDIR\webview2.exe" /silent /install' $0
    ${If} $0 <> 0
      MessageBox MB_ICONEXCLAMATION "O Central Muse foi instalado, mas o WebView2, da Microsoft, não. Sem ele o app não abre. Confira a internet e instale por go.microsoft.com/fwlink/p/?LinkId=2124703" /SD IDOK
    ${EndIf}
  ${EndIf}

  ; Atualização pedida de dentro do app: reabre sozinho.
  ${GetParameters} $0
  ClearErrors
  ${GetOptions} $0 "/REABRIR=" $1
  ${If} ${Silent}
  ${AndIfNot} ${Errors}
  ${AndIf} $1 == "1"
    Exec '"$INSTDIR\CentralMuse.exe" --esperar'
  ${EndIf}
  ClearErrors
SectionEnd

Section Uninstall
  StrCpy $0 2
  Call un.EsperarSair
  ${If} $1 = 1
    MessageBox MB_ICONSTOP "Feche o Central Muse antes: botão direito no ícone ao lado do relógio, Sair." /SD IDOK
    SetErrorLevel 4
    Abort
  ${EndIf}
  nsExec::Exec '"$SYSDIR\schtasks.exe" /Delete /F /TN ${TAREFA}'
  Pop $0
  Delete "$SMPROGRAMS\Central Muse.lnk"
  Delete "$DESKTOP\Central Muse.lnk"
  DeleteRegKey HKCU "Software\Classes\centralmuse"
  DeleteRegKey HKCU "Software\Classes\AppUserModelId\CentralMuse.App"
  DeleteRegKey HKCU "${DESINSTALAR}"
  ; Só a pasta que este instalador criou, e só se for mesmo ela.
  ${If} ${FileExists} "$INSTDIR\CentralMuse.exe"
    SetOutPath "$TEMP"
    RMDir /r "$INSTDIR"
  ${EndIf}
  ${If} ${FileExists} "$LOCALAPPDATA\Central Muse\*.*"
    ; Calado, a resposta é Não: ninguém perde login sem dizer sim.
    MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Apagar também os logins e a lista de agentes guardados neste PC?" /SD IDNO IDNO +2
    RMDir /r "$LOCALAPPDATA\Central Muse"
  ${EndIf}
SectionEnd
