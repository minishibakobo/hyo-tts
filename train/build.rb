# frozen_string_literal: true

# 育てた木から声ファイル (算術符号で詰めた HYO3) を作る。使い方: ruby train/build.rb 大きさ 木の名前...   ->  voices/大きさ-木の名前.hyo (voices/ に置く声は lib/sizes.rb の NAMES の名前)
# 大きさ 1k から 5k は、区間ごとに分ける木 (SPLIT=1 で育てた木) 用。x から s は、まとめ方を比べた時の、音素ごとに分ける木用。
# x から s の葉の数は、基準の木 (base) を決めた数で止めた時の「ばらつきの減り」を求め、ほかの木も同じ減りで止めて決める。
# まとめて要らなくなった枝は、その分だけ減る。
require "fileutils"
%w[voice squeeze sizes].each { require_relative "lib/#{_1}" }
# 設定を変えて試す時は、PACK=air=3,lift=-2 のように渡す
size, *names = ARGV
load = ->(n) { Marshal.load(File.binread("build/trees/#{n}.trees")) }
opt = SPLITS[size] || WHOLES.fetch(size)
if WHOLES[size]
  base = load.("base")
  stop = %i[tone time pitch].to_h { |t| [t, base.trees[t].log.first(opt[t] - 1).min] }
end
FileUtils.mkdir_p(ENV["OUT"] || "voices")
puts "版\t詰める前\t詰めた後\t葉 音色/長さ/高さ\t内訳"
names.each do |n|
  v = load.(opt[:keen] ? "#{n}-plain" : n)
  leaves = stop && n != "base" ? stop.to_h { |t, g| [t, v.trees[t].size_for(g)] } : opt.slice(:tone, :time, :pitch)
  s = Squeeze.new
  raw = v.pack(**opt, **leaves, air: opt[:keen] ? AIR.fetch(n, 0.0) : 0.0, **(ENV["PACK"] || "").split(",").to_h { |a| k, x = a.split("="); [k.to_sym, x == "true" || (x.include?(".") ? x.to_f : x.to_i)] })
  bytes = s.call(raw)
  File.binwrite("#{ENV["OUT"] || "voices"}/#{NAMES.fetch("#{size}-#{n}", "#{size}-#{n}")}#{ENV["TAG"]}.hyo", bytes)
  puts [NAMES.fetch("#{size}-#{n}", "#{size}-#{n}"), raw.bytesize, bytes.bytesize, leaves.values.join("/"), s.cost.map { |k, b| "#{k} #{b.round}" }.join("、")].join("\t")
end
