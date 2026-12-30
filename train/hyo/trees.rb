# frozen_string_literal: true

# 集めた値から決定木を育てて保存する。
# 使い方 (repo の一番上で): ruby train/hyo/trees.rb   ->  build/hyo/mio.trees
require "fileutils"
require_relative "../lib/voice"
t = Time.now
# 似た音をまとめずに育てる。まとめると、「です」「した」の声を出さない母音まで普通の母音になる
v = Voice.train("build/hyo/units.bin", tone: 1500, time: 250, pitch: 250, power: 0.5, split: true)
File.binwrite("build/hyo/mio.trees.part", Marshal.dump(v)) # 書きかけを、できた物と見なさないように
File.rename("build/hyo/mio.trees.part", "build/hyo/mio.trees")
puts "決定木: #{(Time.now - t).round} 秒"
