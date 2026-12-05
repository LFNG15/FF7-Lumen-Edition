# FINAL FANTASY VII: Lumen Edition

Pack de um clique da Lumen Connection para o **FINAL FANTASY VII da Steam** (relançamento 2026, app 3837340).
Ele junta a tradução PT-BR, o motor gráfico FFNx, uma fonte nova em alta resolução e cenários e texturas em HD.
O pacote não traz arquivos do jogo: tudo é gerado ou aplicado sobre a instalação do próprio jogador.

## Estrutura

| Pasta | O que tem |
|---|---|
| `installer/` | Instalador (PowerShell + WPF, no visual da Lumen Connection), desinstalador, créditos, LEIA-ME |
| `tools/` | Geradores: tudo em HD de uma vez (`gerar_hd.sh`), cenários HD (`bg_hd.py`), texturas (`tex_hd.py`), fonte (`font_hd.py`), vídeos (`fmv_hd.py`), montagem do pacote (`build_pacote.py`) |
| `presets/` | Configuração do FFNx usada como base |

`downloads/`, `ref/`, `build/` e `dist/` são locais e ficam fora do git.

## Como os cenários HD funcionam

1. `bg_hd.py prepare` lê cada mapa do `flevel.lgp` e monta cada camada como uma imagem contínua.
   As áreas escondidas atrás das camadas da frente ficam marcadas como vazias, para não vazar o
   verde de preenchimento.
2. Um ampliador (Real-ESRGAN, ou Lanczos para testes) amplia `work/in` em 4x para `work/out`.
3. `bg_hd.py assemble` recorta cada bloco ampliado e o devolve à página e à paleta de origem.
   O resultado vai para `mods/Textures/field/<mapa>/<mapa>_<pagina>_<paleta>.png`, que é onde o FFNx procura.

`bg_check.py` remonta o cenário a partir das páginas geradas, para conferir sem abrir o jogo.

## Montar o pacote

```
python tools/font_hd.py <menu_us.lgp> downloads/fonts/FiraSansCondensed-SemiBold.ttf build/conteudo_fonte
python tools/build_pacote.py [--hd build/conteudo_hd] [--zip]
```

Os créditos e as licenças estão em `installer/CREDITOS.txt`.
