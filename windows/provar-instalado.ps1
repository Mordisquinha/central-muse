# Prova o caminho inteiro num Windows descartável: instala, abre, avisa, atualiza com um clique e desinstala.
# Mexe no usuário atual: rode numa máquina de teste. Uso: ./provar-instalado.ps1 <instalador 1.0.9> <instalador 1.1> <porta do servidor local> <pasta das fotos>
param([string]$Antigo, [string]$Novo, [int]$Porta, [string]$Fotos)
$ErrorActionPreference = 'Stop'
$script:falhas = 0; $script:total = 0
function Prova($nome, $ok, $detalhe = '') { $script:total++; if ($ok) { "OK     $nome" } else { $script:falhas++; "FALHOU $nome → $detalhe" } }
function Ate($segundos, [scriptblock]$pronto) { $t = [Diagnostics.Stopwatch]::StartNew(); while ($t.Elapsed.TotalSeconds -lt $segundos) { if (& $pronto) { return $true }; Start-Sleep -Milliseconds 300 }; $false }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
function Foto($nome) { $r = [Windows.Forms.SystemInformation]::VirtualScreen; $b = New-Object Drawing.Bitmap $r.Width, $r.Height; $g = [Drawing.Graphics]::FromImage($b); $g.CopyFromScreen($r.Location, [Drawing.Point]::Empty, $r.Size); $b.Save("$Fotos\$nome.png"); $g.Dispose(); $b.Dispose() }
$app = "$env:LOCALAPPDATA\Programs\Central Muse\CentralMuse.exe"; $dados = "$env:LOCALAPPDATA\Central Muse"
function Vivo { Get-Process CentralMuse -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -eq 'Central Muse' } }
function VersaoInstalada { if (Test-Path $app) { (Get-Item $app).VersionInfo.FileVersion } }

# Um GitHub de mentira neste PC, que anuncia a versão nova com o SHA-256 dela.
$site = Join-Path ([IO.Path]::GetTempPath()) 'muse-site'; New-Item "$site\repo\releases" -ItemType Directory -Force | Out-Null
Copy-Item $Novo "$site\repo\releases\pacote.exe"
$resumo = (Get-FileHash $Novo -Algorithm SHA256).Hash.ToLower()
$latest = @{ tag_name = 'v1.1'; draft = $false; prerelease = $false; assets = @(@{ name = 'Central-Muse-Windows.exe'; url = "http://127.0.0.1:$Porta/repo/releases/pacote.exe"; digest = "sha256:$resumo" }) } | ConvertTo-Json -Depth 5
$servidor = Start-Process python -ArgumentList '-I', '-m', 'http.server', $Porta, '--bind', '127.0.0.1', '--directory', $site -PassThru -WindowStyle Hidden
try {
  # Uma conta que já existia precisa sobreviver a tudo.
  New-Item $dados -ItemType Directory -Force | Out-Null
  $contas = '[{"id":"11111111-2222-3333-4444-555555555555","nome":"Agente antigo","cor":"menta","pausada":true}]'
  Set-Content "$dados\contas.json" $contas -NoNewline -Encoding utf8

  $p = Start-Process $Antigo -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -PassThru -Wait
  Prova 'instala sem perguntar nada e sem administrador' ($p.ExitCode -eq 0 -and (VersaoInstalada) -like '1.0.9*') "$($p.ExitCode) $(VersaoInstalada)"
  Prova 'atalho no menu Iniciar' (Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Central Muse.lnk")

  Start-Process $app
  Prova 'o app instalado abre com janela' (Ate 40 { Vivo }) (Get-Process CentralMuse -ErrorAction SilentlyContinue | Out-String)
  Prova 'e instala a ronda de hora em hora' (Ate 20 { schtasks /Query /TN CentralMuse.Versoes 2>$null; $LASTEXITCODE -eq 0 })
  Start-Sleep 3; Foto 'instalado'
  Start-Process $app; Start-Sleep 3
  Prova 'abrir de novo não abre um segundo app' (@(Get-Process CentralMuse).Count -eq 1) (@(Get-Process CentralMuse).Count)

  # Fecha de verdade, para a ronda rodar com o app fechado.
  Stop-Process -Name CentralMuse -Force; Start-Sleep 2
  Set-Content "$site\repo\releases\latest" $latest -NoNewline -Encoding utf8
  schtasks /Run /TN CentralMuse.Versoes | Out-Null
  Prova 'com o app fechado, a ronda acha a versão nova e notifica' (Ate 30 { (Test-Path "$dados\versoes.log") -and (Get-Content "$dados\versoes.log" -Raw -Encoding utf8) -match '1\.1: avisada' }) (Get-Content "$dados\versoes.log" -Raw -Encoding utf8 -ErrorAction SilentlyContinue)
  Start-Sleep 1; Foto 'notificacao'
  $senha = (Get-Content "$dados\ajustes.json" -Raw -Encoding utf8 | ConvertFrom-Json).senhaDoAviso

  # O mesmo endereço que o botão "Atualizar" da notificação abre.
  Start-Process "centralmuse:atualizar?$senha"
  Prova 'o clique em Atualizar baixa, confere, troca e reabre' (Ate 120 { (VersaoInstalada) -like '1.1.0*' -and (Vivo) }) "$(VersaoInstalada) $(Get-Process CentralMuse -ErrorAction SilentlyContinue | Out-String)"
  Start-Sleep 3; Foto 'atualizado'
  Prova 'a lista de agentes continua' ((Get-Content "$dados\contas.json" -Raw -Encoding utf8) -match 'Agente antigo') (Get-Content "$dados\contas.json" -Raw)

  Stop-Process -Name CentralMuse -Force; Start-Sleep 2
  Start-Process "$(Split-Path $app)\unins000.exe" -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES' -Wait
  $sumiu = Ate 20 { -not (Test-Path $app) }
  schtasks /Query /TN CentralMuse.Versoes 2>$null | Out-Null
  Prova 'desinstalar tira o app, a ronda e o endereço próprio, e guarda os logins' ($sumiu -and $LASTEXITCODE -ne 0 -and -not (Test-Path 'HKCU:\Software\Classes\centralmuse') -and (Test-Path "$dados\contas.json"))
}
finally { Stop-Process -Id $servidor.Id -Force -ErrorAction SilentlyContinue }
"$($script:total - $script:falhas) de $($script:total) provas de instalação passaram"
exit $script:falhas
