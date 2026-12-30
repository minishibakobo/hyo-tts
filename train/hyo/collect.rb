# frozen_string_literal: true

# 教師に例文を読ませ、音素ごとに区間に分けた周期成分と息の成分、長さ、高さを集める。
# 使い方 (repo の一番上で): ruby train/hyo/collect.rb   ->  build/hyo/units.bin
require "etc"
require "fileutils"
require_relative "../lib/teacher"
require_relative "../lib/cut"
include Bands

rows = File.readlines("train/readings.tsv", chomp: true, encoding: "UTF-8").map { _1.split("\t") }.select { _1[0] == "train" }.first((ENV["SENTENCES"] || 2400).to_i)
teacher = Teacher.new("build/models/kome-voice.bin")

one = lambda do |kana|
  seq = Phones.encode(kana)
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
FileUtils.mkdir_p("build/hyo")
File.binwrite("build/hyo/units.part", Marshal.dump(units)) # 書きかけを、できた物と見なさないように
File.rename("build/hyo/units.part", "build/hyo/units.bin")
u = units.flatten(1)
puts "#{units.size} 文、音素 #{u.size}、長さのある音素 #{u.count { _1[1].positive? }}、平均 #{(u.sum { _1[1] } * 256 / 24.0 / u.size).round} ms"
