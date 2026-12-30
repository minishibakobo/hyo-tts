#!/bin/sh
# 教師の値を集める所から声ファイルまで、全部やり直す (Linux の 4 コアで 20 分ほど)。
# 声ファイルは voices/ に同梱しているので、鳴らすだけなら要らない。
set -eu
cd "$(dirname "$0")"
bundle install
sh fetch.sh
bundle exec ruby collect.rb base
# いちばん小さい声: 区間ごとに分ける木
SPLIT=1 LEAVES=1500 bundle exec ruby train.rb part=base:same part-plain=base:base
for s in 1k 1.4k 2k 3k 5k 2k-clear 5k-clear; do bundle exec ruby build.rb $s part; done
# 抑揚の幅を戻さない版。聴き比べにだけ使う
OUT=cache TAG=-flat PACK=wide=1.0 bundle exec ruby build.rb 5k-clear part
# 抑揚だけを小さなニューラルネットに替えた版 (mio の標準)
bundle exec ruby tune.rb base part m-mio-net-5297=4,3 n-mio-net-5800=8,4 o-mio-net-7132=16,4
# まとめ方と、ざ行とだ行の中間の比べ
for s in voiced broken as-d as-z; do bundle exec ruby collect.rb $s; done
for a in "average 0.5" "average 0.75" "timing 0.5" "timing 0.25"; do bundle exec ruby blend.rb $a; done
bundle exec ruby train.rb base kunrei nasal voiced same=voiced broken
bundle exec ruby train.rb kishu-d=as-d kishu-z=as-z kishu-average=average-0.5 kishu-average75=average-0.75 kishu-timing=timing-0.5 kishu-timing25=timing-0.25
for s in l f m s; do bundle exec ruby build.rb $s base same kunrei nasal voiced broken; done
bundle exec ruby build.rb x base kishu-d kishu-timing25 kishu-average75 kishu-z kishu-average kishu-timing
# 聴き比べの音。教師から表までの段階ごとの音も作る
TALK="オハヨウゴザイマ'ス。=おはようございます。|キョ'ーワ/イ'イ/テ'ンキデスネ。=今日はいい天気ですね。|チーサ'ナ/ヒョ'ーダケデ/ハナシテイマ'ス。=小さな表だけで話しています。|シャシンオ/ト'ッテ_ガッコーニ/カサオ/ワスレマ'シタ。=写真を撮って、学校に傘を忘れました。" \
  bundle exec ruby stages.rb cache/steps part-plain 1500 4 average+zero+short tree+zero+short tree+time+pitch+zero+short
STEPS=cache/steps bundle exec ruby samples.rb
