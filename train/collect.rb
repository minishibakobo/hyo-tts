# frozen_string_literal: true

# 教師に例文を読ませ、音素ごとに区間に分けた周期成分と息の成分、長さ、高さを集める。
# 使い方: ruby train/collect.rb [まとめ方=base]  ->  build/units-まとめ方.bin
# まとめ方 (lib/merges.rb) のうち :swap の組は、教師に読ませる前に置き換える。置き換えた音の前後の音も、
# 教師が実際にそう発音した時の値になるので、つなぎ目に元の音の癖が残らない。
require "etc"
require_relative "lib/teacher"
require_relative "lib/cut"
require_relative "lib/merges"
include Bands

name = ARGV[0] || "base"
swap = Merges::SETS.fetch(name)[0].select { _1[3] == :swap }
rows = File.readlines("train/readings.tsv", chomp: true, encoding: "UTF-8").map { _1.split("\t") }.select { _1[0] == "train" }.first((ENV["SENTENCES"] || 2400).to_i)
teacher = Teacher.new("build/models/kome-voice.bin")

one = lambda do |kana|
  seq = Phones.encode(kana)
  seq = seq.each_with_index.map { |(s, v), i| [swap.find { |a, n, *| a == s && (n.nil? || n == seq[i + 1]&.first) }&.at(2) || s, v] }
  r = teacher.run(seq.map { Phones::ID[_1[0]] }, seq.map(&:last))
  o, dur = r[:o], r[:dur]
  v, n = Teacher.spectra(o, HZ_V, HZ_N)
  hz = Numo::NMath.exp(o[true, 0]) * 200
  # パルス 1 つ、雑音の粒 1 つあたりの大きさに直す (eval/notes.md の「大きさの換算」)
  v += Math.log(SR / 2 * Math.sqrt(2 / (0.47 * 24_000))) - Numo::NMath.log(hz).reshape(o.shape[0], 1) * 0.5
  n += 0.5 * Math.log(HISS * 8_000 / 12_000.0)
  Cut.units(seq, dur, v, n, o[true, 0])
end

units = Cut.spread(rows) { one.(_1[1]) }
File.binwrite("build/units-#{name}.part", Marshal.dump(units)) # 書きかけを、できた物と見なさないように
File.rename("build/units-#{name}.part", "build/units-#{name}.bin")
u = units.flatten(1)
puts "#{units.size} 文、音素 #{u.size}、長さのある音素 #{u.count { _1[1].positive? }}、平均 #{(u.sum { _1[1] } * 256 / 24.0 / u.size).round} ms"
