#!/bin/sh
# tts.wasm と files.js を作る (clang と wasm-ld)。片仮名の読みから音まで全部入りで、声ファイルだけ別に渡す
set -eu
cd "$(dirname "$0")"
clang --target=wasm32-unknown-unknown -Oz -mbulk-memory -nostdlib -Ilibc -fvisibility=hidden -Wl,--no-entry -Wl,--export-dynamic -Wl,--strip-all \
  -o tts.wasm wasm.c
# index.html を手元で開くだけで鳴らせるように、tts.wasm と声を 1 つの files.js に入れる
{
  echo "// wasm.sh が作った"
  echo "const FILES = {"
  for f in tts.wasm ../../voices/*.k2fn ../../voices/*.hyo; do echo "  \"$(basename "$f")\": \"$(base64 < "$f" | tr -d '\n')\","; done
  echo "};"
} > files.js
