# frozen_string_literal: true

# 決定木から声ファイルを作る。音色と長さは表、抑揚は小さなニューラルネットにする。
# 使い方 (repo の一番上で): ruby train/hyo/tune.rb [書き出す声=build/voices/mio-hyo.hyo]
require "fileutils"
%w[voice squeeze tune].each { require_relative "../lib/#{_1}" }

out = ARGV[0] || "build/voices/mio-hyo.hyo"
WORK = "build/hyo"
# 声ファイルの大きさの設定。項目の意味は lib/voice.rb の pack。高さの木は使わないので、葉 1 枚にする
SIZE = { tone: 1300, time: 200, pitch: 1, voiced: 64, hiss: 16, long: 48, short: 16, depth: 7, loud: 5, thrift: 0.5, keen: true, air: 3.0 }.freeze
STATES, SOUNDS, BITS = 4, 3, 6 # 前からと後ろからの状態の数、音素を表す数の数、重みのビット数
WIDE = 1.06 # 学習した抑揚は教師より 5〜10% 狭いので、その分を戻す
FileUtils.mkdir_p(File.dirname(out))
system("cc", "-O3", "-march=native", "-ffast-math", "-o", "#{WORK}/tune", "train/hyo/tune.c", "-lm", exception: true)

# 学習用と、1 割の確かめ用に分けて書き出す
lines = Marshal.load(File.binread("#{WORK}/units.bin")).shuffle(random: Random.new(1))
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
  File.binwrite("#{WORK}/tune-#{name}.bin", set.map { |us|
    [us.size].pack("l<") + us.map { |u| u[0].map(&:to_i).pack("C17x3") + [u[1], heard.(*u) / mean, *(u[1].zero? ? [0, 0, 0] : u[3].first(3))].pack("e5") }.join
  }.join)
end

v = Marshal.load(File.binread("#{WORK}/mio.trees"))
base = Squeeze.new.call(v.pack(**SIZE))
net = "#{WORK}/mio.net"
system("#{WORK}/tune", "#{WORK}/tune", STATES.to_s, SOUNDS.to_s, BITS.to_s, "160", "1", net, "1", "0", "0.006", exception: true)
body = Tune.pack(net, wide: WIDE)
File.binwrite("#{out}.part", Tune.add(base, body))
File.rename("#{out}.part", out)
puts "#{out}: 声のデータ #{File.size(out)} バイト (うち重み #{body.bytesize + 6})"
