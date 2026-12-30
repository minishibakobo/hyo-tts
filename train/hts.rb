# frozen_string_literal: true

# HTS 形式の合成用の声 (.htsvoice) に Open JTalk で例文を読ませ、その音から、教師の声と同じ形の値を集める。
# 使い方: ruby train/hts.rb 名前 声.htsvoice [最低の高さ=100] [最高の高さ=500]  ->  build/units-名前.bin
#         ruby train/hts.rb -s 置き場 声.htsvoice 読みの一覧の行数  ->  測る文を鳴らして 0.wav, 1.wav, ... に置く (measure.rb で教師そのものを測る時)
# 音素の境目は Open JTalk が鳴らした時の値がそのまま分かるので、探さなくてよい。
require "fileutils"
require_relative "lib/recording"
require_relative "lib/reading"
include Bands

def speak(text, voice, wav, trace)
  IO.popen(["open_jtalk", "-x", Reading::DIC, "-m", voice, "-ow", wav, "-ot", trace], "w", err: File::NULL) { _1.write(text + "\n") }
end

rows = File.readlines("train/readings.tsv", chomp: true, encoding: "UTF-8").map { _1.split("\t") }
if ARGV[0] == "-s"
  _, dir, voice, n = ARGV
  FileUtils.mkdir_p(dir)
  held = rows.select { _1[0] == "held" && Phones.encode(_1[1]).size <= 150 }.shuffle(random: Random.new(5)).first(n.to_i)
  Cut.spread(held.each_with_index.to_a) { |r, i| speak(r[2], voice, "#{dir}/#{i}.wav", File::NULL) }
  exit
end

name, voice, low, high = ARGV
rows = rows.select { _1[0] == "train" }.first((ENV["SENTENCES"] || 2400).to_i)
SAME = { "sil" => "_", "pau" => "_" }.freeze
got = Dir.mktmpdir do |top|
  Cut.spread(rows.each_with_index.to_a) do |r, i|
    wav, trace = "#{top}/#{i}.wav", "#{top}/#{i}.txt"
    speak(r[2], voice, wav, trace)
    said = File.read(trace, encoding: "UTF-8")[/\[Output label\]\n(.*?)(\n\n|\z)/m, 1].lines.map { |l| _, b, c = l.split; [c[/-(\w+)\+/, 1], b.to_i / 1e7] }
    seq = Phones.encode(r[1])
    # 句の切れ目 <sp> は Open JTalk には無いので、長さ 0 として読み飛ばす。読みが食い違う文は使わない
    k = -1
    ends = seq.map { |s, _| k += 1 unless %w[<sp> <eos>].include?(s); [k, 0].max } # 文末の <eos> も長さ 0 にする
    kind = ->(s) { Phones::BREAKS.include?(s) ? "_" : s.downcase }
    next unless k + 1 == said.size && seq.each_with_index.all? { |(s, _), j| %w[<sp> <eos>].include?(s) || kind.(s) == (SAME[said[ends[j]][0]] || said[ends[j]][0]).downcase }
    seq = seq.each_with_index.map { |(s, p), j| %w[A I U E O a i u e o].include?(s) ? [said[ends[j]][0], p] : [s, p] }
    f0, _, v, n = Recording.analyze(Recording.samples(wav), (low || 100).to_f, (high || 500).to_f)
    dur, skip = Recording.frames(ends.map { said[_1][1] }, f0.size)
    seq.each_index { |j| dur[j] = 1 if dur[j].zero? && !Phones::BREAKS.include?(seq[j][0]) }
    f0, v, n = Recording.take(dur, skip, f0, v, n)
    [Cut.units(seq, dur, v, n, f0, power: true), dur.sum]
  ensure
    [wav, trace].each { FileUtils.rm_f(_1) }
  end.compact
end
File.binwrite("build/units-#{name}.bin", Marshal.dump(got.map(&:first)))
u = got.flat_map(&:first)
f = u.select { _1[1].positive? && _1[3][3] > 0 }.map { 200 * Math.exp(_1[3][1]) }.sort
puts "#{rows.size} 文のうち #{got.size} 文、#{(got.sum { _1[1] } * Recording::HOP / 60_000).round(1)} 分、音素 #{u.size}、平均 #{(u.sum { _1[1] } * Recording::HOP / u.size).round} ms、高さの下から 5/50/95%: #{[0.05, 0.5, 0.95].map { f[(_1 * f.size).to_i].round }.join("/")} Hz"
