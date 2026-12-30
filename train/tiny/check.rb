# frozen_string_literal: true
# .k2fn を Ruby の読み取り器で開き、確認用の文 (学習に使っていない語) で教師と比べて、1文を鳴らす。
# 使い方 (repo の一番上で): ruby train/tiny/check.rb voice.k2fn [出力の頭=out]
require_relative "vocoder"
include TinyVoice
path, tag = ARGV
tag ||= "out"
bytes = File.binread(path)
v = Awa.new(bytes)
puts "#{path}: #{bytes.bytesize} B = #{v.sections}  重み #{v.symbols.size} 個, 0 の割合 #{(100.0 * v.symbols.count(15) / v.symbols.size).round(1)}%"
teacher = Looped.new(File.binread("build/models/kome-voice.bin"))
r = File.readlines("build/tiny/val.txt", chomp: true, encoding: "UTF-8").first(24).map do |s|
  ids, pit = Kana.encode(s)
  t = teacher.run(ids, pit, voice: 1)
  o = v.run(ids, pit, forced: t[:forced])
  free = v.run(ids, pit)
  z = t[:voiced].mean(1)
  loud = (z > z.max - 2.4).where
  db = ->(a, b) { Numo::NMath.sqrt(((a - b)**2).mean(1)) }
  [db.(o[:voiced], t[:voiced])[loud].mean * 8.686, db.(o[:noise], t[:noise]).mean * 8.686, (o[:f0] - t[:f0])[loud].abs.mean * 1200 / Math.log(2), (free[:dur].sum - t[:dur].sum).abs / t[:dur].sum.to_f * 100]
end
puts format("教師との差 (本物の教師のスペクトルと比較): 有声 %.2f dB, 息 %.2f dB, 高さ %.0f セント, 文の長さ %.1f%%", *r.transpose.map { _1.sum / _1.size })
{ "a" => "オハヨウゴザイマ'ス", "b" => "アタラシ'ー/コ'エオ/ソダ'テテイマス。" }.each do |k, s|
  o = v.run(*Kana.encode(s))
  Vocoder.wav("#{tag}_#{k}.wav", Vocoder.render(o[:f0], o[:zv], o[:zn], phase: v.phase.to_a))
end
