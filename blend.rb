# frozen_string_literal: true

# 同じ文を「ざ行で読ませた値」と「だ行で読ませた値」から、中間の音の値を作る。
# 使い方: ruby blend.rb 混ぜ方 割合  (混ぜ方 average か timing、割合 0 = だ行、1 = ざ行)  ->  data/units-混ぜ方-割合.bin
#   average: 5 区間 (か POINTS で決めた数) の音色を、対数の大きさのまま割合で平均する
#   timing : 音色は平均しない。だ行の値 (閉じて破裂) に続けて、ざ行の値 (摩擦) を鳴らす。0.5 で両方を全部、
#            0 に近いほどざ行の分を、1 に近いほどだ行の分を短くする
require "numo/narray"
require_relative "lib/bands"
require_relative "lib/phones"
way, rate = ARGV[0], ARGV[1].to_f
load = ->(n) { Marshal.load(File.binread("data/units-#{n}.bin")) }
closed, rubbed = load.("as-d"), load.("as-z")
D_, Z_ = Phones::ID["d"], Phones::ID["z"]
W = Bands::CV + Bands::CN
count = 0
out = closed.zip(rubbed).map do |ds, zs|
  ds.zip(zs).map do |(c, d, y, f), (cz, dz, yz, fz)|
    next [c, d, y, f] unless c[2] == D_ && cz[2] == Z_ && d.positive? && dz.positive?
    count += 1
    a, b = [y, yz].map { Numo::SFloat.from_binary(_1).reshape(_1.bytesize / 4 / W, W) }
    k = a.shape[0]
    front, back = d * [2 * (1 - rate), 1].min, dz * [2 * rate, 1].min # それぞれを鳴らす長さ
    m = if way == "average" then a * (1 - rate) + b * rate
        else edge = (k * front / (front + back)).round; k.times.map { |i| (i < edge ? a : b)[i, true] }.then { Numo::SFloat.vstack(_1) }
        end
    [c, way == "average" ? d * (1 - rate) + dz * rate : front + back, m.to_binary, f.zip(fz).map { |p, q| p * (1 - rate) + q * rate }]
  end
end
File.binwrite("data/units-#{way}-#{ARGV[1]}.bin", Marshal.dump(out))
puts "#{way} #{rate}: #{count} 個の「だ行かざ行の子音」を混ぜた"
