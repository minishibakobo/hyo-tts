#!/bin/sh
# ブラウザ用の hyo.wasm を作る (clang と wasm-ld)。かなの読みから音まで全部入りで、声ファイルだけ別に渡す
set -eu
cd "$(dirname "$0")"
make() { clang --target=wasm32-unknown-unknown -Oz -mbulk-memory -nostdlib -fvisibility=hidden -Wl,--no-entry -Wl,--export-dynamic -Wl,--strip-all "$@" wasm.c; }
make -o hyo.wasm
# 抑揚のニューラルネットも読める版
make -DHYO_WITH_TUNE -o hyo-tune.wasm
wc -c hyo.wasm hyo-tune.wasm
