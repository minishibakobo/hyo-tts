# frozen_string_literal: true

# まとめ方ごとに木を育てて保存する。
# 使い方: ruby train/train.rb まとめ方... (lib/merges.rb の名前。名前=値のファイル名:まとめ方 で別の値から育てる)  ->  build/trees/名前.trees
require "fileutils"
require_relative "lib/voice"
require_relative "lib/merges"
FileUtils.mkdir_p("build/trees")
ARGV.each do |a|
  name, data, set = a.split(/[=:]/)
  rules, blind = Merges::SETS.fetch(set || name) { Merges::SETS["kishu"] }
  t = Time.now
  data ||= File.exist?("build/units-#{name}.bin") ? name : "base"
  v = Voice.train("build/units-#{data}.bin", rules:, blind:, tone: (ENV["LEAVES"] || 1800).to_i, time: 250, pitch: 250, power: 0.5, first: ENV["SENTENCES"]&.to_i, split: ENV["SPLIT"] == "1")
  File.binwrite("build/trees/#{name}.part", Marshal.dump(v)) # 書きかけを、できた物と見なさないように
  File.rename("build/trees/#{name}.part", "build/trees/#{name}.trees")
  puts "#{name}: #{(Time.now - t).round} 秒"
end
