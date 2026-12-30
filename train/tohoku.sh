#!/bin/sh
# 東北大の声 (名前に tohoku が付く 3 つ) を、元の声に例文を読ませる所から作り直して voices/ に書く。sox と open_jtalk が要る。
# 途中の計算の丸めで、同梱の声とは少し違うものができる (eval/notes.md の「作り直す」)。
set -eu
cd "$(dirname "$0")/.."
export BUNDLE_GEMFILE="$PWD/train/Gemfile"
bundle install
sh train/tools.sh analyze
sh train/fetch.sh tohoku
SENTENCES=1200 bundle exec ruby train/hts.rb tohoku build/models/tohoku-f01/tohoku-f01-neutral.htsvoice
SPLIT=1 LEAVES=1500 bundle exec ruby train/train.rb tohoku=tohoku:same tohoku-plain=tohoku:base
for s in 2k 2k-clear 5k-clear; do bundle exec ruby train/build.rb $s tohoku; done
