# Compila o app e o instalador em windows\saida. Precisa do .NET 10 SDK e do Inno Setup 6.
# Uso: ./montar.ps1 [-Versao 1.1] [-Origem endereço] [-Saida pasta]
param([string]$Versao = '1.1', [string]$Origem = '', [string]$Saida = "$PSScriptRoot\saida")
$ErrorActionPreference = 'Stop'; $PSNativeCommandUseErrorActionPreference = $true
if (Test-Path "$Saida\app") { Remove-Item "$Saida\app" -Recurse -Force }
$extra = if ($Origem) { @("-p:Origem=$Origem") } else { @() }
# Pastas de trabalho à parte: assim duas montagens podem correr juntas.
dotnet publish "$PSScriptRoot\CentralMuse\CentralMuse.csproj" -c Release -o "$Saida\app" "-p:Version=$Versao" --artifacts-path "$Saida\obra" -v q --nologo @extra
$navegador = "$Saida\MicrosoftEdgeWebview2Setup.exe"
if (-not (Test-Path $navegador)) { Invoke-WebRequest 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile $navegador }
$dono = Get-AuthenticodeSignature $navegador
if ($dono.Status -ne 'Valid' -or $dono.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'O instalador do WebView2 não veio assinado pela Microsoft.' }
$iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Instale o Inno Setup 6: winget install JRSoftware.InnoSetup' }
& $iscc /Qp "/DVersao=$Versao" "/DPasta=$Saida\app" "/DDestino=$Saida" "$PSScriptRoot\instalador.iss"
Get-Item "$Saida\Central-Muse-Windows.exe" | Select-Object Name, Length
