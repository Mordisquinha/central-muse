# Uma ponte só atende Mac e Android

**Em palavras simples:** o app abre a página oficial do Muse uma vez para cada conta, em compartimentos separados. Um pequeno programa lê o que está na tela e, quando você pede, escreve ou aperta um botão.

```
compartilhado/ponte.js ── lê a página e aperta botões ──┬── macos/    SwiftUI + WKWebView
                                                        └── android/  Compose + WebView
ensaio/index.html ─────── página falsa, só para as provas
```

## O login de uma conta não vaza para outra
Mac: `WKWebsiteDataStore(forIdentifier:)` por conta. Android: `ProfileStore` por conta. Sem `MULTI_PROFILE`, o app Android se recusa a abrir contas.

## A ponte fica fora das páginas de login
Ela roda só em `muse.ai`, `www.muse.ai` e `agent.meta.ai`, com checagem no nativo e no script. No Mac usa um `WKContentWorld` próprio. No Android roda no mundo da página e não deixa nada nela. A leitura é a cada 1,5 s, só do HTML na tela. Não toca em cookies, tokens, armazenamento nem rede.

## Um clique nunca vira dois
- **Envio:** `escrever` → `apertarEnviar` (só se o campo ainda tiver o mesmo texto) → `conferir`. Sem confirmação, o resultado é "incerto".
- **Aprovação:** cada pedido tem um resumo do texto e dos botões. No clique, a ponte relê a tela e recusa se o resumo mudou ou se há pedidos iguais.

## Agente fora da tela continua vivo
O Muse só desenha o que está visível. No Mac, um agente fora da tela vai para uma janela invisível fora dos monitores, e o app desliga a detecção de oclusão do WebKit. Essa é uma **API privada**: pode mudar num macOS novo e não passa na App Store.

## Janelas invisíveis já esconderam a principal
O SwiftUI via as janelas dos agentes, concluía que o app já tinha janela e não abria a principal. O app rodava sem nada na tela. Por isso existem `.defaultLaunchBehavior(.presented)`, a conferência 1 s após abrir e o clique no Dock tratado no `Delegado`, que também é dono da `Central`. Mexeu em `App.swift` ou em `Bastidor`? Rode `macos/provar-abertura.sh`: as outras provas não veem esse erro.

## Nome e avatar saem da própria página
A ponte lê o nome na etiqueta do avatar (`data-hatch-avatar-accessory="status-pill"`) e o MP4 em loop que o Muse já usa. O Mac toca com `AVPlayerLooper`; o Android, com `MediaPlayer` numa `TextureView`. O WebView não espera promessas, então o Android guarda o vídeo numa variável da página, busca e apaga.

## A atualização confia no repositório e confere o arquivo
`releases/latest` → tag maior que a instalada → download → SHA-256 publicado → instalação.
- **Mac:** `gh` faz a consulta e o download. Depois `codesign --verify`, identificador e versão do pacote; a troca é por renomeação e um processo à parte reabre. Assinatura ad hoc não prova autoria: **quem publica releases neste repositório põe código no seu Mac**.
- **Android:** chave cifrada pelo Android Keystore, enviada só a `api.github.com`; o redirecionamento do arquivo vai sem ela. O sistema recusa APK assinado com outra chave.
