![Vários agentes Muse, uma só janela](docs/imagens/banner.png)

<p align="center">
<a href="https://github.com/Mordisquinha/central-muse/releases/latest/download/Central-Muse.apk"><img src="docs/imagens/baixar-android.svg" alt="Baixar o APK para Android" width="320"></a>
&nbsp;
<a href="https://github.com/Mordisquinha/central-muse/releases/latest/download/Central-Muse-Mac.zip"><img src="docs/imagens/baixar-mac.svg" alt="Baixar para Mac" width="320"></a>
</p>
<p align="center">Versão 1.1 · Android 10 ou mais novo · macOS 26 em Mac com chip da Apple</p>

> **Este repositório é privado.** Os downloads só funcionam num navegador logado numa conta do GitHub **com acesso**. Sem login, o GitHub responde "404 Not Found".

O Central Muse junta várias contas do [Muse](https://muse.ai) num lugar só. Cada conta fica isolada. Você escreve uma vez para vários agentes e decide os pedidos de aprovação um por um.

## O APK instala pelo próprio celular

1. No navegador do celular, entre no GitHub. O app do GitHub não basta: o login precisa ser no navegador.
2. Toque em **[Baixar o APK](https://github.com/Mordisquinha/central-muse/releases/latest/download/Central-Muse.apk)**.
3. Abra o arquivo baixado. O Android pede para permitir a instalação por esse navegador: permita.
4. Abra o Central Muse, toque em **Adicionar agente** e entre na conta. **O nome vem do próprio Muse**, sem digitar.

Precisa do **Android System WebView** atualizado. Sem o recurso de perfis separados, o app se recusa a abrir contas em vez de misturá-las.

## O app avisa da versão nova e instala quando você aceita

**Em palavras simples:** o Central Muse olha o GitHub ao abrir e a cada 6 horas. Achou versão nova, pergunta. Você aceita, ele baixa e instala.

**Quem tem a 1.0 instala a 1.1 à mão, uma vez.** A 1.0 não sabe procurar. Instale por cima, sem desinstalar: os logins ficam.

| | Mac | Android |
|---|---|---|
| Acesso ao repositório privado | O [GitHub CLI](https://cli.github.com) já logado | Uma chave que você cria uma vez |
| Depois de aceitar | Baixa, troca e reabre sozinho | Baixa e abre o instalador |
| O que o sistema pede | Nada | **Confirmar a instalação, sempre** |

**Criar a chave do Android** (o app mostra o botão **Ativar**):
1. No GitHub: **Settings > Developer settings > Fine-grained tokens > Generate new token**.
2. Em **Repository access**, escolha só `central-muse`.
3. Em **Permissions**, dê **Contents: Read-only**. Nada mais.
4. Cole no app. A chave fica cifrada no celular e só lê este repositório.

**Limites do Android:** ele não deixa um app de fora da loja se atualizar calado. Na primeira vez pede a permissão "instalar apps desconhecidos"; em toda versão pede a confirmação. Depois de instalar, o app fecha: abra de novo. Quando a chave vencer, o aviso para até você criar outra.

## Uma linha no Terminal instala e atualiza o Mac

Precisa do [GitHub CLI](https://cli.github.com) já logado (`gh auth login`).

```bash
gh api repos/Mordisquinha/central-muse/contents/instalar.sh -H "Accept: application/vnd.github.raw" | bash
```

Depois o próprio app avisa das versões novas. [O instalador](instalar.sh) confere o SHA-256 publicado, fecha o app daquela pasta, troca e reabre. Os logins ficam.

**Sem o Terminal:** baixe pelo botão **Baixar para Mac**, abra o `.zip` e arraste o app para Aplicativos. O app não foi verificado pela Apple, então o macOS deve bloquear a primeira abertura. Libere em **Ajustes do Sistema > Privacidade e Segurança > Abrir Mesmo Assim**.

No menu **Central Muse > Buscar atualização…** você procura na hora. Sem o GitHub CLI logado, a barra lateral diz que não consegue procurar.

## Todos os agentes à vista, um pedido por vez

![Três agentes lado a lado no Mac, numa página de ensaio](docs/imagens/mac.png)

![Lista, menu do agente e as 24 cores no Android, numa página de ensaio](docs/imagens/android.png)

<sub>Imagens dos apps com a página de ensaio dos testes. Não é o Muse nem uma conta real.</sub>

| Você quer | O app faz |
|---|---|
| Ver todos | No Mac, lado a lado. No Android, em lista |
| Falar com vários | Escreve uma vez e põe em cada agente escolhido |
| Aprovar | Junta os pedidos; você decide um por um |
| Não misturar contas | Um compartimento de navegador por conta |
| Guardar a senha só com a Meta | Você entra na página oficial; o app não vê a senha |

## Cada conta mora num compartimento próprio

**Em palavras simples:** é como abrir vários navegadores separados, um por conta, dentro de um app. O Central Muse não tem servidor. Ele mostra a página da Meta e aperta os botões que você mandar.

**Para quem programa:** SwiftUI + `WKWebView` no Mac (`WKWebsiteDataStore(forIdentifier:)`), Compose + `WebView` no Android (`ProfileStore`). Os dois usam a mesma ponte em JavaScript, [`compartilhado/ponte.js`](compartilhado/ponte.js), que lê o DOM e só roda em `muse.ai` e `agent.meta.ai`. Detalhes em [Arquitetura](docs/ARQUITETURA.md).

## As provas passam; o envio real ainda não foi visto

| Medido | Resultado |
|---|---|
| Lógica no Mac, contra a página de ensaio | 41 de 41 |
| Troca de telas no Mac | 6 de 6 |
| Janela aparece ao abrir, fechar, minimizar e reabrir | 5 de 5 |
| Lógica no Android, emulador | 15 de 15 |
| Mac 1.0.9 → 1.1, pelo GitHub verdadeiro | Avisou, baixou, trocou e reabriu |
| Android 1.1 → 1.2, com servidor que imita o GitHub | Aviso, permissão, confirmação e versão nova, dados mantidos |
| Android 1.0 publicada → 1.1 por cima | Agente mantido |
| 3 contas reais no Mac, só leitura | 3 de 3 "Pronto" |

**Nunca testado:** enviar mensagem e aprovar pedido no Muse real, nome e avatar no Android com conta real, atualização no Android com uma chave verdadeira, celular físico, microfone e câmera, avisos do sistema e o download pelo navegador num aparelho limpo. Método em [Medições](docs/MEDICOES.md).

## A Meta pode suspender contas usadas assim

O Muse não tem API pública para controlar o agente, e este app não é oficial.

- Os [Termos da Meta](https://www.facebook.com/terms/) (3.1) pedem uma só conta por pessoa.
- Eles (3.2) proíbem acessar ou coletar dados por meios automatizados sem permissão.
- Os [Termos do Muse](https://muse.ai/terms) (7.6) exigem supervisão humana. Por isso não existe "aprovar tudo".

Nada é enviado nem aprovado sem um toque seu, e a leitura pode ser desligada. **Isso reduz o risco. Não elimina.**

## Os limites que você vai sentir primeiro

- **Se a Meta redesenhar a página**, status, envio em massa e aprovações podem parar. A página oficial continua utilizável ali mesmo.
- O app lê só a conversa aberta de cada agente. Pedido em outra conversa não aparece.
- **O Android ainda difere do Mac:** um agente por vez na tela (sem as colunas lado a lado), sem aviso de aprovação com o app fechado, sem número no ícone e sem atalhos de teclado. Reordenar é por toque longo, não arrastando.
- O nome do agente é o que o Muse mostra. Com a leitura desligada, um agente novo fica como "Novo agente".
- No Mac, 3 agentes custaram cerca de 30% de um núcleo e 1,9 GB de memória. "Pausar" libera a parte de um agente e mantém o login.
- Entrar com Google ou com chave de acesso (passkey) pode falhar dentro do app.

## Para ir mais fundo

| Documento | O que você leva |
|---|---|
| [Arquitetura](docs/ARQUITETURA.md) | Como o isolamento e a ponte funcionam |
| [Privacidade](docs/PRIVACIDADE.md) | O que fica no aparelho e o que sai |
| [Medições](docs/MEDICOES.md) | O que foi provado, como, e o que falta |
| [Desenvolvimento](docs/DESENVOLVIMENTO.md) | Montar, testar e publicar |
| [Versões](CHANGELOG.md) | O que há em cada uma |
