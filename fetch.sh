#!/bin/sh
# 教師の声を、決めた版から取る。使い方: sh fetch.sh [kome] [tohoku] [librivox]   何も付けなければ kome だけ
set -eu
cd "$(dirname "$0")"
mkdir -p models
[ $# -gt 0 ] || set -- kome
for a in "$@"; do
  case $a in
  kome) # kome-tts の声 mio (Apache-2.0)
    curl -fsSL -o models/kome-voice.bin https://raw.githubusercontent.com/satoru-net/kome-tts/6025327e574325dda3394d908d334de88925778c/voice/kome-voice.bin
    echo "54121f3982e4a3922a81563ebfad1c95f1a728e2ad2831aeec6a66b084df7f9d  models/kome-voice.bin" > models/sum
    if command -v sha256sum >/dev/null; then sha256sum -c models/sum; else shasum -a 256 -c models/sum; fi ;;
  tohoku) # 東北大学 伊藤・能勢研究室の HTS 用の声 (CC BY 4.0)
    [ -d models/tohoku-f01 ] || git clone -q https://github.com/icn-lab/htsvoice-tohoku-f01 models/tohoku-f01
    git -C models/tohoku-f01 checkout -q 8e3306021db135c265f5eda5f062dc489707ddf8 ;;
  librivox) # LibriVox の朗読を文ごとに切った Kokoro Speech Dataset の見本 100 本 (パブリックドメイン)
    curl -fsSL -o models/librivox.zip https://github.com/kaiidams/Kokoro-Speech-Dataset/releases/download/1.3/kokoro-speech-v1_3-sample-flac.zip
    unzip -qo models/librivox.zip -d models/librivox
    ruby -e 'csv = Dir["models/librivox/**/metadata.csv"].fetch(0); File.write("models/librivox.tsv", File.readlines(csv, chomp: true, encoding: "UTF-8").map { |l| n, t = l.split("|"); "#{File.dirname(csv)}/wavs/#{n}.flac\t#{t.delete(" \u3000")}\n" }.join)' ;;
  esac
done
