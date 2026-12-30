# frozen_string_literal: true

# 録音から、教師の声と同じ形の値を集める。使い方: ruby train/recorded.rb 名前 録音の一覧.tsv [最低の高さ=70] [最高の高さ=400]  ->  build/units-名前.bin
#   一覧は 1 行に「音のファイル<TAB>読んだ文」。音は sox が読める形なら何でもよい。
#   文の読みは Open JTalk で付け、音素の境目は Julius (BSD) と同梱の音響モデル (MIT) で探す。
#   先に sh train/tools.sh で道具を作る。集めた値からは train.rb と build.rb で声にする (tohoku.sh と同じ)。
#   例: sh train/fetch.sh librivox; KEEP=0.15 ruby train/recorded.rb librivox build/models/librivox.tsv 60 300
#   KEEP=0.15 のように渡すと、音声認識で聞いた読みが文の読みと 15% を超えて違う録音を外す (読み違いや切り出しのずれを除くため)。
require "fileutils"
require_relative "lib/recording"
require_relative "lib/reading"
require_relative "lib/ears"
require_relative "lib/wav"
include Bands

name, list, low, high = ARGV
low, high = (low || 70).to_f, (high || 400).to_f
rows = File.readlines(list, chomp: true, encoding: "UTF-8").map { _1.split("\t") }
DULL = %w[k s t h p f sh ch ts ky hy py fy ty kw cl].freeze
KIT = ENV.fetch("SEGKIT", "#{Recording::TOOLS}/segmentation-kit")
TO = { "cl" => "q", "kw" => "k w", "gw" => "g w", "fy" => "hy", "ty" => "ch", "v" => "b", "N" => "N" }.freeze

# 読みの通りに音素を並べた文法を作って Julius に当てはめさせ、音素ごとの終わりの秒を得る。
# 句の切れ目では休みがあってもなくてもよいことにし、休んでいれば「_」に直す
def align(seq, wav, dir)
  words = seq.map { |s, _| { "<bos>" => "silB", "<eos>" => "silE", "_" => "sp", "?" => "sp", "!" => "sp", "<sp>" => "sp" }[s] || TO[s] || s.downcase.then { s == "N" ? "N" : _1 } }
  free = seq.map { |s, _| s == "<sp>" || %w[_ ? !].include?(s) }
  n = words.size
  dfa = n.times.flat_map do |i|
    w = n - 1 - i
    skip = free[w] ? ["#{i} #{w - 1} #{i + 2} 0 0"] : []
    ["#{i} #{w} #{i + 1} 0 #{i.zero? ? 1 : 0}"] + skip
  end
  File.write("#{dir}/a.dfa", (dfa + ["#{n} -1 -1 1 0"]).join("\n") + "\n")
  File.write("#{dir}/a.dict", words.each_with_index.map { |w, i| "#{i} [w_#{i}] #{w}" }.join("\n") + "\n")
  log, = Open3.capture2e("#{Recording::TOOLS}/julius", "-h", "#{KIT}/models/hmmdefs_monof_mix16_gid.binhmm", "-dfa", "#{dir}/a.dfa", "-v", "#{dir}/a.dict", "-walign", "-input", "file", "-b", "0", "-1pass", "-nostrip", stdin_data: wav + "\n")
  got = log[/begin forced alignment(.*?)end forced alignment/m, 1] or return
  # 1 フレームは 10 ms。合成した声の本当の境目と比べて、ずれの中央が 0 に近くなる足し方にしている
  ends = got.scan(/^\[\s*(\d+)\s+(\d+)\]\s+\S+\s+\d+\s+\[w_(\d+)/).to_h { |_, b, i| [i.to_i, (b.to_i + 1) * 0.01] }
  last = 0.0
  seq.each_index.map { |i| last = ends[i] || last }
end

Dir.mktmpdir do |top|
  got = Cut.spread(rows.each_with_index.to_a) do |(file, text), i|
    dir = "#{top}/#{i}"
    FileUtils.mkdir_p(dir)
    pcm = Recording.samples(file)
    Wav.write("#{dir}/a.wav", ([0.0] * 1600 + pcm.unpack("s<*") + [0.0] * 1600).map { _1 + rand(-4.0..4.0) }, 16_000) # 無音が続くと Julius の計算が割り切れないので、ごく小さい雑音を足す
    kana, = Reading.read(text, "#{dir}/t")
    seq = Phones.encode(kana)
    ends = align(seq, "#{dir}/a.wav", dir) or next
    f0, _, v, n = Recording.analyze([0].pack("s<") * 1600 + pcm + [0].pack("s<") * 1600, low, high)
    dur, skip = Recording.frames(ends, f0.size)
    seq = seq.each_with_index.map { |(s, p), k| s == "<sp>" && dur[k] >= 5 ? ["_", 0] : [s, p] }
    dur = dur.each_with_index.map { |d, k| seq[k][0] == "<sp>" ? 0 : d }
    seq.each_index { |k| dur[k] = 1 if dur[k].zero? && !Phones::BREAKS.include?(seq[k][0]) }
    f0, v, n = Recording.take(dur, skip, f0, v, n)
    # 境目のずれと部屋の響きで、隣の母音の声が無声子音に混ざる。無声子音に声は無いと決まっているので、取り除く
    at = 0
    seq.each_with_index { |(s, _), k| v[at...(at + dur[k]), true] = FLOOR_V if dur[k].positive? && DULL.include?(s); at += dur[k] }
    # 録音ごとの音量の違いは、声の違いではないので揃える
    up = 2.0 - Recording.level(Cut.units(seq, dur, v, n, f0, power: true))
    [file, kana, Cut.units(seq, dur, v + up, n + up, f0, power: true), dur.sum]
  rescue KeyError, RuntimeError => e
    warn "#{file} を使えない: #{e.message[0, 80]}"
    nil
  end.compact
  limit = ENV["KEEP"]&.to_f
  if limit
    n = rows.size
    heard = Ears.phones(Ears.hear(got.map { |file, *| Wav.write(f = "#{top}/#{File.basename(file, ".*")}.wav", [0.0] * 12_000 + Recording.samples(file).unpack("s<*") + [0.0] * 6_000, 16_000); f }), "#{top}/h")
    right = Ears.phones(got.map { |file, *| rows.find { _1[0] == file }[1] }, "#{top}/r")
    err = right.zip(heard).map { |a, b| Ears.distance(a, b).to_f / a.size }
    puts format("元の録音を同じ耳で聞いた誤り %.2f%%", 100.0 * right.zip(heard).sum { |a, b| Ears.distance(a, b) } / right.sum(&:size))
    got = got.zip(err).select { |_, e| e <= limit }.map(&:first)
    puts "#{n} 本のうち、聞いた読みが合う #{got.size} 本を使う"
  end
  lines = got.map { _1[2] }
  File.binwrite("build/units-#{name}.bin", Marshal.dump(lines))
  u = lines.flatten(1)
  f = u.select { _1[1].positive? && _1[3][3] > 0 }.map { 200 * Math.exp(_1[3][1]) }.sort
  puts "#{lines.size} 本、#{(got.sum { _1[3] } * Recording::HOP / 60_000).round(1)} 分、音素 #{u.size}、平均 #{(u.sum { _1[1] } * Recording::HOP / u.size).round} ms、高さの下から 5/50/95%: #{[0.05, 0.5, 0.95].map { f[(_1 * f.size).to_i].round }.join("/")} Hz"
end
