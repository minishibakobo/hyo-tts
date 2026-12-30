#!/bin/sh
# 声ファイルを、マイコンのコードに include する形 (C の配列) に変える。使い方: sh src/rom.sh voices/名前.hyo   ->  voices/名前.h
set -eu
cd "$(dirname "$0")/.."
v=$1
name=$(basename "$v")
name=${name%.*}
mkdir -p build
cc -O2 -o build/rom src/rom.c
build/rom "$v" "build/$name"
mv "build/$name.h" "voices/$name.h"
