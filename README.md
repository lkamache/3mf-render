# 3MF Render

App para macOS: uma janela pequena onde você arrasta um arquivo `.3mf` e vê o render 3D do **plate 1** — e pode escolher os outros plates.

Desenvolvido por **Leonardo Kamache**.

**Versão atual: 1.4** (build 7) — [baixar o DMG](https://github.com/lkamache/3mf-render/releases/latest) (macOS 13+, Apple Silicon).

## Compilar

    ./build.sh          # gera build/3MF Render.app (precisa apenas das Command Line Tools)

O `build.sh` também compila a extensão de Quick Look e a coloca em `Contents/PlugIns`.

## Distribuir

    ./package.sh        # gera dist/3MF-Render-<versão>.dmg (Apple Silicon) com a versão atual
    ./package.sh 1.2.2  # muda a versão para 1.2.2, incrementa o build e gera o DMG

- Sem certificado: assinatura ad-hoc. Quem baixar precisa liberar o app na primeira abertura
  (Ajustes do Sistema → Privacidade e Segurança → "Abrir Mesmo Assim").
- Com um certificado "Developer ID Application" no Keychain, o script assina automaticamente.
  Para também notarizar (o app abre sem avisos em qualquer Mac):

      xcrun notarytool store-credentials 3mf --apple-id voce@email.com --team-id TEAMID   # uma vez
      NOTARY_PROFILE=3mf ./package.sh

- Versão (`CFBundleShortVersionString`) e build (`CFBundleVersion`) ficam no `Info.plist`.
  Convenção: 1.1 → 1.1.1 para correções, 1.1 → 1.2 para funções novas, 2.0 para mudanças grandes.
  O script não aceita versão menor que a atual e, se falhar, desfaz a mudança de versão.
  Ao terminar, ele também atualiza a linha "Versão atual" deste README.

## Usar

- Arraste um `.3mf` para a janela (ou ⌘O, ou "Abrir com" no Finder).
- Arraste com o botão esquerdo para girar. Arraste com o botão direito ou com o botão do meio (clique da roda) para deslocar a câmera: o modelo acompanha o cursor, e a velocidade acompanha o zoom. Scroll do mouse (ou dois dedos/pinça no trackpad) faz zoom na direção do cursor — rolar para baixo aproxima, para cima afasta. ⌘0 redefine a câmera.
- Arquivos com vários plates: menu no canto inferior esquerdo, ⌘[ e ⌘] para o plate anterior/próximo, ou clique com o botão direito (sem arrastar) para pular para o próximo (depois do último, volta ao primeiro). Arrastar com o botão direito desloca a câmera e não troca o plate.
- "3D / Fatiador": alterna entre o render próprio e a imagem do plate 1 salva pelo Bambu Studio (quando existir).
- ⌘S salva a imagem em PNG. ⌘C copia o render para a área de transferência.
- 1 topo, 2 frente, 3 lateral, 4 isométrica. 5 alterna câmera em perspectiva e ortográfica.
- ⌘I abre o painel com dimensões, cores e filamentos do plate. Em arquivos já fatiados pelo Bambu Studio, o painel também mostra o tempo estimado e o peso (`Metadata/slice_info.config`).
- ⇧⌘M mostra ou oculta a mesa. ⇧⌘T faz o PNG salvo ou copiado sair com fundo transparente.
- Com o 3MF Render instalado, os arquivos `.3mf` aparecem no Finder com o ícone dele (se ainda aparecer o ícone de outro app, rode `killall Finder`).

### Quick Look no Finder

Com o app em `/Applications` (ou em `~/Applications`):

1. Abra o 3MF Render uma vez, para o macOS registrar a extensão.
2. No Terminal: `qlmanage -r` (e, se a prévia antiga continuar, `qlmanage -r cache`).
3. No Finder, selecione um `.3mf` e aperte a barra de espaço.

A prévia usa o mesmo render 3D do plate 1. Para conferir se a extensão foi reconhecida:

    pluginkit -m -p com.apple.quicklook.preview | grep 3mfrender

Linha de comando (render sem janela):

    "build/3MF Render.app/Contents/MacOS/3MFRender" --render arquivo.3mf saida.png 800 [plate]

## Suporte

- Bambu Studio / OrcaSlicer: vários plates, objetos em `3D/Objects/*.model`, cor por filamento/parte e pintura multicolor (`paint_color`).
- Partes negativas, modificadores e bloqueadores de suporte não são desenhados (como no fatiador).
- PrusaSlicer: volumes com extrusoras e pintura (`mmu_segmentation`).
- 3MF genérico: `basematerials` / `colorgroup`.

## Licença

[MIT](LICENSE) © 2026 Leonardo Kamache
