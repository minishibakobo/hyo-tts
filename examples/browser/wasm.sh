#!/bin/sh
# hyo.wasm と files.js を作る (clang と wasm-ld)。片仮名の読みから音まで全部入りで、声ファイルだけ別に渡す。
# -DHYO_WITH_TUNE を外すと、m-mio-net-5297 のほかの声だけを鳴らせる、少し小さい版になる
set -eu
cd "$(dirname "$0")"
clang --target=wasm32-unknown-unknown -Oz -mbulk-memory -nostdlib -fvisibility=hidden -Wl,--no-entry -Wl,--export-dynamic -Wl,--strip-all \
  -DHYO_WITH_TUNE -o hyo.wasm wasm.c
# index.html を手元で開くだけで鳴らせるように、hyo.wasm と声を 1 つの files.js に入れる
{
  echo "// wasm.sh が作った"
  echo "const FILES = {"
  for f in hyo.wasm ../../voices/*.hyo; do echo "  \"$(basename "$f")\": \"$(base64 < "$f" | tr -d '\n')\","; done
  echo "};"
} > files.js
