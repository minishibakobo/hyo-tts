#!/bin/sh
# マイコンに置く形の声を作る。使い方: sh rom.sh [声ファイル]   ->  rom/名前.rom と rom/名前.h
set -eu
cd "$(dirname "$0")"
v=${1:-voices/m-mio-net-5297.hyo}
mkdir -p rom cache
cc -O2 -o cache/rom tools/rom.c
cache/rom "$v" "rom/$(basename "$v" .hyo)"
