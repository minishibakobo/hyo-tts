#!/bin/sh
# 録音から声を作る道具を build/tools に作る。使い方: sh train/tools.sh [analyze] [julius]   何も付けなければ両方
#   analyze  WORLD (修正 BSD) で録音を高さ、周期成分、息に分ける。tohoku.sh と recorded.rb が使う
#   julius   Julius (BSD 3 条項) と segmentation-kit の音響モデル (MIT) で、音素の境目を探す。recorded.rb が使う
# ほかに sox と open_jtalk が要る。動かして確かめたのは Linux だけ。
set -eu
[ $# -gt 0 ] || set -- analyze julius
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$here/../build/tools"
cd "$here/../build/tools"
get() { [ -d "$1" ] || { git clone -q "$2" "$1" && git -C "$1" checkout -q "$3"; }; }
for a in "$@"; do
  case $a in
  analyze)
    get World https://github.com/mmorise/World c794856b537758a3d300757db2e5e31685a822c2
    W=World/src
    c++ -O2 -I $W -o analyze "$here/analyze.cpp" $W/cheaptrick.cpp $W/common.cpp $W/d4c.cpp $W/fft.cpp $W/harvest.cpp $W/matlabfunctions.cpp $W/stonemask.cpp ;;
  julius)
    get julius-src https://github.com/julius-speech/julius 1604011abafa2751181767f785e9aa4740743c65
    get segmentation-kit https://github.com/julius-speech/segmentation-kit e0e8bbaf98e27d19dfc6fe8312be607ad03592ad
    # 同梱の部品が C11 の static_assert を使う
    (cd julius-src && ./configure CFLAGS="-O2 -std=gnu11 -fcommon -w -include assert.h" >/dev/null && make >/dev/null 2>&1 && cp julius/julius ../julius) ;;
  esac
done
