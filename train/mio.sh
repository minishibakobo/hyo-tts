#!/bin/sh
# mio の声 (h-mio-5k-wide と m-mio-net-5297) を、教師の値を集める所から作り直して voices/ に書く。
# 途中の計算の丸めで、同梱の声とは少し違うものができる (eval/notes.md の「作り直す」)。
set -eu
cd "$(dirname "$0")/.."
export BUNDLE_GEMFILE="$PWD/train/Gemfile"
bundle install
sh train/fetch.sh kome
bundle exec ruby train/collect.rb base
# part-plain が似た音をまとめない木。part は、まとめる木
SPLIT=1 LEAVES=1500 bundle exec ruby train/train.rb part=base:same part-plain=base:base
bundle exec ruby train/build.rb 5k-clear part
# 抑揚だけを小さなニューラルネットに替えた版
bundle exec ruby train/tune.rb base part m-mio-net-5297=4,3
