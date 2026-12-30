# 60 provas passam, e nenhuma envia algo real

Medido em 30/12/2026, num MacBook com M3 Pro (macOS 26.3) e num emulador Android 16.

| O quê | Como | Resultado |
|---|---|---|
| Lógica no Mac | `macos/provar.sh`, WebKit real, página de ensaio local | 37 de 37 |
| Troca de telas no Mac | `macos/provar.sh --fotos`, janela fora da tela | 6 de 6 |
| App aberto tem janela | `macos/provar-abertura.sh`: abrir, fechar, Dock, minimizar, sair e reabrir | 5 de 5 |
| Lógica no Android | `android/provar.sh`, emulador | 12 de 12 |
| 3 contas reais no Mac | Só leitura, com o código do app | 3 "Pronto", com avatar |

As provas cobrem: 12 contas juntas no Mac e 8 no Android, login que não vaza entre contas e sobrevive a fechar a página, envio só para os escolhidos, rascunho preservado e recusa de aprovar pedido que mudou na tela.

A prova de janela nasceu de um defeito real: a versão com o erro passa em só 1 das 5.

## O que ninguém viu funcionar
1. Enviar mensagem e aprovar pedido no Muse real.
2. Login até o fim, com código por SMS, e login no Android.
3. Atalhos e avisos do sistema, inclusive com a janela fechada.
4. Celular físico.
5. Download pelo navegador num aparelho limpo, com o bloqueio do macOS e do Android.

## A página de ensaio limita o que os números dizem
Ela imita o Muse; não é o Muse. Um número verde aqui prova a lógica do app, não que o desenho atual da Meta seja reconhecido em todos os casos.
