# frozen_string_literal: true

# 聴き比べの音を作る。使い方: ruby samples.rb  ->  samples/*.wav
require "fileutils"
%w[teacher say wav].each { require_relative "lib/#{_1}" }

TALK = ["オハヨウゴザイマ'ス。", "キョ'ーワ/イ'イ/テ'ンキデスネ。", "チーサ'ナ/ヒョ'ーダケデ/ハナシテイマ'ス。", "シャシンオ/ト'ッテ_ガッコーニ/カサオ/ワスレマ'シタ。"].freeze
ZADA = ["ゼンゼン/カゼガ/フカナイ。", "ザブトンニ/スワッテ_ゾ'ーノ/エ'オ/カ'ク。", "デンワニ/デ'テ_カラダオ/ノバ'ス。"].freeze
WORDS = ["カゼガ/フカナイ。", "ゾ'ーノ/エ。", "カラダオ/ノバ'ス。"].freeze
GAP = [0.0] * 6_400

teacher = Teacher.new("models/kome-voice.bin")
model = lambda do |list|
  list.map { |t| s = Phones.encode(t); Wav.to_16k(Teacher.render(teacher.run(s.map { Phones::ID[_1[0]] }, s.map(&:last))[:o])) }
end
FileUtils.mkdir_p("samples")
# 大きい音ほど良く聞こえてしまうので、音の出ている所の平均の大きさを全部同じにする
save = lambda do |name, parts|
  even = parts.map { |w| f = w.each_slice(320).map { |s| s.sum { _1 * _1 } / s.size }; l = f.select { _1 > f.max * 0.0025 }; 0.12 / Math.sqrt(l.sum / l.size) }
  x = parts.zip(even).flat_map { |w, g| w.map { _1 * g } + GAP }
  warn "#{name}: 大きすぎて切れる" if x.any? { _1.abs > 1 }
  Wav.write("samples/#{name}.wav", x, 16_000, peak: nil)
end

save.("1-teacher", model.(TALK))
# 段階ごとの音は stages.rb で作り、置き場を STEPS で渡す (all.sh)
steps = ENV["STEPS"]
{ "c-tree-only" => "tree+zero+short", "steps/average" => "average+zero+short", "steps/tree-and-prosody" => "tree+time+pitch+zero+short" }.each do |name, dir|
  next unless steps
  FileUtils.mkdir_p("samples/steps")
  save.(name, TALK.each_index.map { Wav.read("#{steps}/#{dir}/#{_1}.wav") })
end
{ "3-mio-5k-before" => "5k-part", "g-mio-5k-low-off" => "../cache/h-mio-5k-wide-flat", "h-mio-5k-wide" => "h-mio-5k-wide", "i-tohoku-2k-low-off" => "i-tohoku-2k-low-off", "j-tohoku-5k-wide" => "j-tohoku-5k-wide", "m-mio-net-5297" => "m-mio-net-5297", "n-mio-net-5800" => "n-mio-net-5800", "o-mio-net-7132" => "o-mio-net-7132", "7-tohoku-2k-before" => "2k-tohoku", "8-tohoku-5k-before" => "5k-tohoku" }.each do |name, v|
  save.(name, Say.speak("voices/#{v}.hyo", TALK)) if File.exist?("voices/#{v}.hyo")
end
# 混ぜ方の聴き比べ。違いが分かるように、表の大きい x の版で鳴らす
order = { "1-da" => "kishu-d", "2-timing25" => "kishu-timing25", "3-average75" => "kishu-average75", "4-za" => "kishu-z", "5-separate" => "base",
          "6-average50" => "kishu-average", "7-timing50" => "kishu-timing" }
order.each { |name, v| save.("zada-#{name}", Say.speak("voices/x-#{v}.hyo", ZADA)) }
save.("zada-8-teacher", model.(ZADA))
# 1 語ずつ、だ行 → 時間 25% → 平均 75% → ざ行 の順に続けて鳴らす
save.("zada-0-in-order", WORDS.flat_map { |t| order.values.first(4).map { |v| Say.speak("voices/x-#{v}.hyo", [t])[0] } })
puts Dir["samples/*.wav"].sort
