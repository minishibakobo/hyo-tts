#!/bin/sh
# 元の録音まで条件をたどれる声から作る。先に sh tools/build.sh と、聞き取りの道具 (docs/notes.md) が要る
set -eu
cd "$(dirname "$0")"
sh fetch.sh tohoku librivox
SENTENCES=1200 bundle exec ruby hts.rb tohoku models/tohoku-f01/tohoku-f01-neutral.htsvoice
KEEP=0.15 bundle exec ruby recorded.rb librivox models/librivox.tsv 60 300
for v in tohoku librivox; do
  SPLIT=1 LEAVES=1500 bundle exec ruby train.rb $v=$v:same $v-plain=$v:base
  for s in 1.4k 2k 5k 2k-clear 5k-clear; do bundle exec ruby build.rb $s $v; done
done
