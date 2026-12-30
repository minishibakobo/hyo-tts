# frozen_string_literal: true

# ざ行とだ行だけが違う語を 1 語ずつ鳴らし、認識器がどちらに聞くかを数える。文だと前後から言葉を補ってしまうので、語だけで測る。
# 使い方: ruby pairs.rb teacher 声ファイル...
require "fileutils"
%w[teacher say wav ears].each { require_relative "lib/#{_1}" }

PAIRS = [%w[ナ'ゼ。 ナ'デ。], %w[ゾ'ー。 ド'ー。], %w[ザ'イ。 ダ'イ。], %w[ゼ'ンキ。 デ'ンキ。], %w[ゾ'ク。 ド'ク。], %w[ジゾー。 ジドー。],
         %w[ゼンシャ。 デンシャ。], %w[カイゾー。 カイドー。], %w[ゼンチ。 デンチ。], %w[ザンゲン。 ダンゲン。], %w[ゼンゴ。 デンゴ。], %w[コーゾー。 コードー。]].freeze
words = PAIRS.transpose.flatten
teacher = Teacher.new("models/kome-voice.bin")
FileUtils.mkdir_p("cache/pairs")
ARGV.each do |v|
  x = if v == "teacher" then words.map { |t| s = Phones.encode(t); Wav.to_16k(Teacher.render(teacher.run(s.map { Phones::ID[_1[0]] }, s.map(&:last))[:o])) }
      else Say.speak(v, words)
      end
  fs = x.each_with_index.map { |w, i| Wav.write(f = "cache/pairs/#{i}.wav", [0.0] * 12_000 + w + [0.0] * 8_000, 16_000); f }
  heard = Ears.hear(fs, threads: 4)
  got = Ears.phones(heard, "cache/pairs/jt").map { |p| c = p.find { %w[z d].include?(_1) }; { "z" => "ざ", "d" => "だ" }.fetch(c, "他") }
  z, d = got.each_slice(PAIRS.size).to_a
  puts format("%-20s ざ行の語 %d 個 → ざ %d、だ %d、他 %d   だ行の語 %d 個 → ざ %d、だ %d、他 %d", File.basename(v), PAIRS.size, *%w[ざ だ 他].map { z.count(_1) }, PAIRS.size, *%w[ざ だ 他].map { d.count(_1) })
  puts "   #{heard.join(" ")}"
end
