# frozen_string_literal: true

# 抑揚だけを小さなニューラルネットに替えた声を作る。音色と長さは表のまま。
# 使い方: ruby train/tune.rb 値の名前 木の名前 書き出す名前=状態の数,音素を表す数の数 ...
#   例: ruby train/tune.rb base part m-mio-net-5297=4,3 n-mio-net-5800=8,4 o-mio-net-7132=16,4   ->  voices/m-mio-net-5297.hyo ...
require "fileutils"
%w[voice squeeze sizes tune].each { require_relative "lib/#{_1}" }

data, tree, *sizes = ARGV
BITS = 6
WIDE = 1.06 # 学習した抑揚は教師より 5〜10% 狭いので、その分を戻す
FileUtils.mkdir_p("build/cache")
FileUtils.mkdir_p("voices")
system("cc", "-O3", "-march=native", "-ffast-math", "-o", "build/cache/tune", "train/tune.c", "-lm", exception: true)

# 学習用と、1 割の確かめ用に分けて書き出す
lines = Marshal.load(File.binread("build/units-#{data}.bin")).shuffle(random: Random.new(1))
held = lines.pop(lines.size / 10)
# 聞こえる重み: 声の出ている音素だけ、長さ x 声の大きさの 0.6 乗
heard = lambda do |_, dur, bin, pit|
  next 0.0 if dur.zero? || pit[3] <= 0.5
  b = bin.unpack("f*")
  dur * Math.exp(0.6 * (0...b.size / Voice::W).map { b[_1 * Voice::W] / Math.sqrt(Bands::NV) }.max)
end
all = lines.flatten(1)
mean = all.sum { heard.(*_1) } / all.size
{ "train" => lines, "held" => held }.each do |name, set|
  File.binwrite("build/cache/tune-#{data}-#{name}.bin", set.map { |us|
    [us.size].pack("l<") + us.map { |u| u[0].map(&:to_i).pack("C17x3") + [u[1], heard.(*u) / mean, *(u[1].zero? ? [0, 0, 0] : u[3].first(3))].pack("e5") }.join
  }.join)
end

# 高さの木は使わないので、葉 1 枚にする
v = Marshal.load(File.binread("build/trees/#{tree}-plain.trees"))
base = Squeeze.new.call(v.pack(**SPLITS["5k-clear"], pitch: 1, wide: 1.0, air: AIR.fetch(tree, 0.0)))
sizes.map { _1.split(/[=,]/) }.each do |name, h, e|
  net = "build/cache/#{name}-#{data}.net"
  system("build/cache/tune", "build/cache/tune-#{data}", h, e, BITS.to_s, "160", "1", net, "1", "0", "0.006", exception: true)
  body = Tune.pack(net, wide: WIDE)
  File.binwrite("voices/#{name}.hyo", Tune.add(base, body))
  puts "#{name}: 声のデータ #{File.size("voices/#{name}.hyo")} バイト (うち重み #{body.bytesize + 6})"
end
