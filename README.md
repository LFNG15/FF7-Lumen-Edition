# FINAL FANTASY VII: Lumen Edition

Pack de um clique da [Lumen Connection](https://lumenconnection.com.br/mods) para o **FINAL FANTASY VII da Steam**
(relançamento 2026, app 3837340). É uma alternativa ao 7th Heaven, com a praticidade em primeiro lugar:
um instalador só aplica a tradução PT-BR, o motor gráfico FFNx, uma fonte nova com acentos, cenários
e texturas em HD e os vídeos em HD.

Projeto de fãs, gratuito e sem afiliação com a Square Enix. Os arquivos originais do jogo não são
distribuídos: o conteúdo em HD é derivado deles e só funciona sobre uma cópia original da Steam.

## Para jogar

1. Baixe `FF7_Lumen_Edition_v<versão>.zip` na [última release](https://github.com/LFNG15/FF7-Lumen-Edition/releases/latest).
2. Feche o jogo, extraia o zip e dê dois cliques em `INSTALAR.bat`.
3. Confira as opções e clique em **INSTALAR**. Os cenários, texturas e vídeos em HD são baixados
   pelo próprio instalador, das partes desta release, com conferência de SHA-256.
4. Jogue pelo atalho **FINAL FANTASY VII Lumen Edition** na Área de Trabalho.

O botão Jogar da Steam continua abrindo o jogo original. Para remover, use `DESINSTALAR.bat`:
ele devolve tudo como era e mantém seus saves.

## Estrutura

| Pasta | O que tem |
|---|---|
| `installer/` | Instalador e desinstalador (PowerShell + WPF, no visual da Lumen Connection), créditos, LEIA-ME |
| `tools/` | Geradores: tudo em HD de uma vez (`gerar_hd.sh`), cenários (`bg_hd.py`), texturas (`tex_hd.py`), fonte (`font_hd.py`), vídeos (`fmv_hd.py`), pacote e release (`build_pacote.py`) |
| `presets/` | Configuração do FFNx usada como base |

`downloads/`, `ref/`, `build/` e `dist/` são locais e ficam fora do git.

## Como os cenários HD funcionam

1. `bg_hd.py prepare` lê cada mapa do `flevel.lgp` e monta cada camada como uma imagem contínua.
   As áreas escondidas atrás das camadas da frente ficam marcadas como vazias, para não vazar o
   verde de preenchimento.
2. O Real-ESRGAN (`realesrgan-x4plus`) amplia `work/in` em 4x para `work/out`.
3. `bg_hd.py assemble` recorta cada bloco ampliado e o devolve à página e à paleta de origem, com o
   contorno dos objetos suavizado. O resultado vai para `mods/Textures/field/<mapa>/<mapa>_<pagina>_<paleta>.png`,
   que é onde o FFNx procura.

`bg_check.py` remonta o cenário a partir das páginas geradas, para conferir sem abrir o jogo.
Os vídeos são ampliados em 2x (`realesr-animevideov3`) e instalados em `override/movies`, que o FFNx
lê antes de `data/movies`.

## Montar o pacote e a release

```
bash tools/gerar_hd.sh "<pasta do jogo>"
python tools/fmv_hd.py "<pasta do jogo>/ff7/workingdir/data/movies" build/conteudo_videos build/fmvwork --upscaler esrgan:downloads/realesrgan/realesrgan-ncnn-vulkan.exe
python tools/font_hd.py <menu_us.lgp> downloads/fonts/FiraSansCondensed-SemiBold.ttf build/conteudo_fonte
python tools/build_pacote.py --release
```

`dist/release` fica com o instalador, as partes de até 1,9 GB e o `SHA256SUMS.txt` para subir na release.

## Créditos

FFNx (GPL-3.0), Fira Sans Condensed (OFL 1.1), Real-ESRGAN (BSD-3-Clause) e, como opcional baixado
à parte, os personagens 3D do NiNoStyle. Lista completa em [`installer/CREDITOS.txt`](installer/CREDITOS.txt).
