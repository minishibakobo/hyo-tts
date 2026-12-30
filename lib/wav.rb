# frozen_string_literal: true

module Wav
  module_function

  def write(path, x, rate, peak: 0.7)
    x = x.to_a
    g = peak && peak / x.map(&:abs).max
    data = x.map { (_1 * (g || 1) * 32_767).round.clamp(-32_768, 32_767) }.pack("s<*")
    File.binwrite(path, ["RIFF", 36 + data.bytesize, "WAVEfmt ", 16, 1, 1, rate, rate * 2, 2, 16, "data", data.bytesize].pack("a4Va8VvvVVvva4V") + data)
  end

  # 16 ビット 1 チャンネルの WAV の中身と標本化周波数
  def read(path)
    b = File.binread(path)
    at = b.index("data") + 8
    b[at, b[at - 4, 4].unpack1("V")].unpack("s<*").map { _1 / 32_768.0 }
  end

  def rate(path) = File.binread(path, 28)[24, 4].unpack1("V")

  # 24 kHz -> 16 kHz。間を 0 で埋めて 48 kHz にし、7.8 kHz より上を落としてから 3 つに 1 つを取る
  def to_16k(x)
    require "numo/narray"
    taps = 90
    n = x.size * 2 / 3
    src = Numo::DFloat.zeros(x.size + 2 * taps)
    src[taps...(taps + x.size)] = x
    y = Numo::DFloat.zeros(n)
    at = Numo::Int32.new(n).seq * 3
    (0..1).each do |p| # 出力の偶数番目と奇数番目で、入力との位置のずれが違う
      j = Numo::Int32.new((n - p + 1) / 2).seq * 2 + p
      base = at[j] / 2
      acc = Numo::DFloat.zeros(j.size)
      (-taps / 2..taps / 2).each do |k|
        u = k - p * 0.5
        h = (u.zero? ? 0.65 : Math.sin(Math::PI * 0.65 * u) / (Math::PI * u)) * (0.5 + 0.5 * Math.cos(Math::PI * u / (taps / 2 + 1)))
        acc += src[base + k + taps] * h
      end
      y[j] = acc
    end
    y.to_a
  end
end
