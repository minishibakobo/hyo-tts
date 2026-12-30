#!/bin/sh
# hyo.wasm を作る (clang と wasm-ld)。片仮名の読みから音まで全部入りで、声ファイルだけ別に渡す。
# -DHYO_WITH_TUNE を外すと、m-mio-net-5297 のほかの声だけを鳴らせる、少し小さい版になる
set -eu
cd "$(dirname "$0")"
clang --target=wasm32-unknown-unknown -Oz -mbulk-memory -nostdlib -fvisibility=hidden -Wl,--no-entry -Wl,--export-dynamic -Wl,--strip-all \
  -DHYO_WITH_TUNE -o hyo.wasm wasm.c
