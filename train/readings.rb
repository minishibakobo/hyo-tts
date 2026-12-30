# frozen_string_literal: true

# chibi-tts の例文集 (CC0) の mio 用の文に、Open JTalk で読みとアクセントを付ける。
# 使い方: ruby train/readings.rb texts.jsonl [学習文の数=4000]  ->  train/readings.tsv (分け方, 読み, 元の文, 語の読み)
# 結果は同梱しているので、別の文を使う時だけ動かせばよい。
require "json"
require "fileutils"
require "tmpdir"
require_relative "lib/phones"
require_relative "lib/reading"
rows = File.readlines(ARGV.fetch(0), encoding: "UTF-8").map { JSON.parse(_1) }.select { _1["voices"] == ["mio"] }
train = rows.select { _1["split"] == "train" && _1["morae"] <= 45 }.shuffle(random: Random.new(1)).first((ARGV[1] || 4000).to_i)
picked = train + rows.reject { _1["split"] == "train" }

out = Dir.mktmpdir do |dir|
  picked.each_slice((picked.size / 4.0).ceil).each_with_index.map do |part, i|
    Thread.new do
      part.filter_map do |r|
        kana, words = Reading.read(r["text"], "#{dir}/#{i}.txt")
        Phones.encode(kana)
        [r["split"] == "train" ? "train" : "held", kana, r["text"], words].join("\t")
      rescue KeyError, RuntimeError => e
        warn "読みを使えない: #{r["text"]} (#{e.message[0, 60]})"
      end
    end
  end.flat_map(&:value)
end
FileUtils.mkdir_p("build")
File.write("train/readings.tsv", out.join("\n") + "\n")
puts "#{out.size} 文, 音素 #{out.sum { Phones.encode(_1.split("\t")[1]).size }}"
puts out.first(5)
