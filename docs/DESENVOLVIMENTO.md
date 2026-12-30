# Só as Command Line Tools montam o app do Mac

## Montar
- **Mac:** feche o app e rode `macos/montar.sh` (`VERSAO=x.y` muda a versão). O app sai em `entrega/`.
- **Android:** dentro de `android/`, `ANDROID_HOME=<sdk> ./gradlew :app:assembleRelease`. SDK 37.1, Gradle 9.6.

## Testar
```bash
macos/provar.sh            # lógica
macos/provar.sh --fotos    # troca de telas
macos/provar-abertura.sh   # o app aberto tem janela (depois de montar.sh)
android/provar.sh          # com um emulador já ligado
```

## A chave do Android é insubstituível
Ela fica em `assinatura/`, **fora do Git**, de propósito. Sem essa pasta não há como atualizar o app já instalado. **Faça uma cópia fora deste Mac.**

## Publicar uma versão
1. Suba `versionName` e `versionCode` em `android/app/build.gradle.kts` e `VERSAO` em `macos/montar.sh`. A tag é `v` + a versão; é ela que os apps comparam.
2. Monte os dois e rode todas as provas.
3. Empacote com os nomes exatos; os botões do README dependem deles:
   ```bash
   ditto -c -k --keepParent "entrega/Central Muse.app" entrega/Central-Muse-Mac.zip
   cp android/app/build/outputs/apk/release/app-release.apk entrega/Central-Muse.apk
   gh release create vX.Y entrega/Central-Muse-Mac.zip entrega/Central-Muse.apk --title "Central Muse X.Y" --notes "..."
   ```

## O Mac usa assinatura local
É ad hoc, sem notarização. Em outro Mac, o download pelo navegador é bloqueado até a liberação manual. O binário é só para chip da Apple.
