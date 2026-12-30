#!/bin/sh
# mio 以外の声の材料を、決めた版から取る。使い方: sh train/fetch.sh tohoku|librivox ...   (mio の教師は rake teacher)
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/models
[ $# -gt 0 ] || { echo "使い方: sh train/fetch.sh tohoku|librivox ..." >&2; exit 1; }
for a in "$@"; do
  case $a in
  tohoku) # 東北大学 伊藤・能勢研究室の HTS 用の声 (CC BY 4.0)
    [ -d build/models/tohoku-f01 ] || git clone -q https://github.com/icn-lab/htsvoice-tohoku-f01 build/models/tohoku-f01
    git -C build/models/tohoku-f01 checkout -q 8e3306021db135c265f5eda5f062dc489707ddf8 ;;
  librivox) # LibriVox の朗読を文ごとに切った Kokoro Speech Dataset の見本 100 本 (パブリックドメイン)
    curl -fsSL -o build/models/librivox.zip https://github.com/kaiidams/Kokoro-Speech-Dataset/releases/download/1.3/kokoro-speech-v1_3-sample-flac.zip
    unzip -qo build/models/librivox.zip -d build/models/librivox
    ruby -e 'csv = Dir["build/models/librivox/**/metadata.csv"].fetch(0); File.write("build/models/librivox.tsv", File.readlines(csv, chomp: true, encoding: "UTF-8").map { |l| n, t = l.split("|"); "#{File.dirname(csv)}/wavs/#{n}.flac\t#{t.delete(" \u3000")}\n" }.join)' ;;
  esac
done
