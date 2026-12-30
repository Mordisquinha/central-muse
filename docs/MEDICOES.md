# 67 provas passam, e a troca de versão foi vista nas duas plataformas

Medido em 30/12/2026, num MacBook com M3 Pro (macOS 26.3) e num emulador Android 16.

| O quê | Como | Resultado |
|---|---|---|
| Lógica no Mac | `macos/provar.sh`, WebKit real, página de ensaio local | 41 de 41 |
| Troca de telas no Mac | `macos/provar.sh --fotos`, janela fora da tela | 6 de 6 |
| App aberto tem janela | `macos/provar-abertura.sh` | 5 de 5 |
| Lógica no Android | `android/provar.sh`, emulador | 15 de 15 |
| Mac 1.0.9 → 1.1 | Cópia à parte, release verdadeira, clique no aviso | Baixou, trocou e reabriu com janela |
| Android 1.1 → 1.2 | Servidor local imitando o GitHub privado, toques reais | Instalou; o arquivo foi baixado sem a chave no redirecionamento |
| Android 1.0 → 1.1 | APK publicado, o novo instalado por cima | Agente mantido |
| Chave errada no APK de release | GitHub verdadeiro | Recusada com mensagem, sem travar |
| Nome do agente no Muse real | Só leitura, 3 contas no Mac | 3 nomes lidos |

A prova de janela nasceu de um defeito real: a versão com o erro passa em só 1 das 5.

## O que ninguém viu funcionar
1. Enviar mensagem e aprovar pedido no Muse real.
2. Nome, avatar e login completo no Android com conta real.
3. Atualização no Android com uma chave verdadeira do GitHub.
4. Microfone, câmera, atalhos e avisos do sistema.
5. Celular físico.

## A página de ensaio limita o que os números dizem
Ela imita o Muse; não é o Muse. Um número verde aqui prova a lógica do app, não que o desenho atual da Meta seja reconhecido em todos os casos.
