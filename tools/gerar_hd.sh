#!/bin/bash
# Gera todo o conteudo HD (cenarios + texturas) com Real-ESRGAN.
# Uso: bash tools/gerar_hd.sh <pasta do jogo>
set -e
GAME="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ESR="$ROOT/downloads/realesrgan/realesrgan-ncnn-vulkan.exe"
OUT="$ROOT/build/conteudo_hd"
FL="$GAME/ff7/workingdir/data/field/flevel.lgp"
cd "$ROOT"
echo "== cenarios: preparar $(date +%T)"
[ -f build/bgwork/index.json ] || python tools/bg_hd.py prepare "$FL" build/bgwork
echo "== cenarios: Real-ESRGAN $(date +%T)"
mkdir -p build/bgwork/out
(cd "$(dirname "$ESR")" && ./realesrgan-ncnn-vulkan.exe -i "$ROOT/build/bgwork/in" -o "$ROOT/build/bgwork/out" -n realesrgan-x4plus -f png >/dev/null 2>&1)
python tools/pretas.py build/bgwork/in build/bgwork/out build/bgwork/pretas.txt
bash tools/refazer_pretas.sh build/bgwork
echo "== cenarios: montar $(date +%T)"
python tools/bg_hd.py assemble "$FL" build/bgwork "$OUT"
echo "== texturas: Real-ESRGAN $(date +%T)"
rm -rf build/texwork/out; mkdir -p build/texwork/out
(cd "$(dirname "$ESR")" && ./realesrgan-ncnn-vulkan.exe -i "$ROOT/build/texwork/in" -o "$ROOT/build/texwork/out" -n realesrgan-x4plus -f png >/dev/null 2>&1)
python tools/pretas.py build/texwork/in build/texwork/out build/texwork/pretas.txt
bash tools/refazer_pretas.sh build/texwork
echo "== texturas: montar $(date +%T)"
python tools/tex_hd.py assemble build/texwork "$OUT"
# a fonte vem do font_hd.py (com acentos); a ampliada pela IA nao entra
rm -f "$OUT"/menu/usfont_*
echo "== fim $(date +%T)"
du -sh "$OUT"; find "$OUT" -type f | wc -l
