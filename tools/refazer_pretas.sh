#!/bin/bash
# Refaz no Real-ESRGAN as saidas que vieram estragadas, pretas ou com lixo (GPU sem memoria ao dividir com outro processo).
# Uso: bash tools/refazer_pretas.sh <work> (usa <work>/in, <work>/out e <work>/pretas.txt, gerado por pretas.py)
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
W="$ROOT/$1"
for tentativa in 1 2 3; do
  n=$(tr -d '\r' < "$W/pretas.txt" | grep -c . || true)
  echo "tentativa $tentativa: $n estragadas"
  [ "$n" = "0" ] && exit 0
  rm -rf "$W/redo_in" "$W/redo_out"; mkdir -p "$W/redo_in" "$W/redo_out"
  tr -d '\r' < "$W/pretas.txt" | while read -r f || [ -n "$f" ]; do [ -n "$f" ] && cp "$W/in/$f" "$W/redo_in/"; done
  (cd "$ROOT/downloads/realesrgan" && ./realesrgan-ncnn-vulkan.exe -i "$W/redo_in" -o "$W/redo_out" -n realesrgan-x4plus -f png -t 128 >/dev/null 2>&1)
  cp "$W/redo_out/"* "$W/out/"
  python "$ROOT/tools/pretas.py" "$W/in" "$W/out" "$W/pretas.txt"
done
