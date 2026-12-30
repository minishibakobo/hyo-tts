# frozen_string_literal: true

require "numo/narray"

# 声の値の持ち方。周期成分は 40 点、息は 24 点のメル間隔の対数振幅で、それを DCT の係数 20 個と 10 個に縮めて比べる
module Bands
  F = Numo::SFloat
  SR = 16_000
  NV, NN = 40, 24
  CV, CN = 20, 10
  POINTS = (ENV["POINTS"] || 4).to_i # 音素を何区間に分けるか
  HISS = 8 # 息の粒は 8 標本に 1 つ
  mel = ->(n) { a, b = [120, 7_900].map { Math.log(1 + _1 / 700.0) }; (0...n).map { 700 * (Math.exp(a + (b - a) * _1 / (n - 1)) - 1) } }
  HZ_V = mel.(NV).freeze
  HZ_N = mel.(NN).freeze
  dct = ->(n, k) { F[*(0...k).map { |i| (0...n).map { |j| Math.cos(Math::PI * i * (j + 0.5) / n) * Math.sqrt((i.zero? ? 1.0 : 2.0) / n) } }] }
  DV = dct.(NV, CV)
  DN = dct.(NN, CN)
  FLOOR_V, FLOOR_N = -4.5, -6.0 # これより小さい音は同じ小ささとみなす (対数振幅。母音の山は 3 前後)

end
