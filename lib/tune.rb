# frozen_string_literal: true

# tools/tune が書いた重みを、tune.h が読む整数の形に直す
module Tune
  O = 4 # 学習側の出力の数。4 つ目 (長さ) は使わない

  module_function

  # wide: 抑揚の幅に掛ける倍率
  def pack(path, wide: 1.0)
    b = File.binread(path)
    h, e, bits, reset, _, np, nseg = b.unpack("l<8")
    mu = b[32, 16].unpack("e4")
    sd = b[48, 16].unpack("e4")
    w = b[64, np * 4].unpack("e*")
    seg = b[64 + np * 4, 256].unpack("l<*").first(nseg) + [np]
    scale = b[64 + np * 4 + 256, 256].unpack("e*")
    used = b[64 + np * 4 + 512, 256].unpack("l<*")
    q = w.each_index.map { |i| s = seg.index { _1 > i } - 1; (w[i] / scale[s]).round }
    x = e + 7
    d = 2 * h + x
    tail = seg[-2]
    keep = used.each_index.select { used[_1] == 1 }.flat_map { |p| q[p * e, e] } + q[(64 * e)...tail] + q[tail, 3 * d] + q[tail + O * d, 3]
    # 倍率は m / 2^s (m は 8 ビット)
    scales = scale.first(nseg).flat_map { |v| s = (0..31).select { (v * 2**_1).round <= 255 }.max; [(v * 2**s).round, s] }
    out = (0..2).flat_map { |o| [(sd[o] * 96 / Math.log(2) * wide * 16).round, (96 * (1 + mu[o] / Math.log(2)) * 16).round] }
    body = [h, e, bits | reset << 7, 0].pack("C4") + [used.each_index.map { used[_1] }.join].pack("b*") + out.pack("s<6") + scales.pack("C*") +
           [keep.map { (_1 & (1 << bits) - 1).to_s(2).rjust(bits, "0") }.join].pack("B*") + "\0".b
    body
  end

  def add(voice, body) = voice + body + [body.bytesize].pack("v") + "HYT1"
end
