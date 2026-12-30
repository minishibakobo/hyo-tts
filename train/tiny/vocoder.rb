# frozen_string_literal: true
# パルス列と雑音をフレームごとのフィルタに通す合成器。方式は chibi-tts / tiny-voca (Apache-2.0)。
require_relative "tinyvoice"
module TinyVoice
  module Vocoder
    module_function
    SR = 24_000
    HOP = 256
    D = Numo::DFloat
    def basis(n) = (@basis ||= {})[n] ||= begin
      k = D.new(n / 2 + 1, 1).seq * D.new(1, n).seq * (2 * Math::PI / n)
      [Numo::NMath.cos(k), Numo::NMath.sin(k)]
    end

    # log振幅 (フレーム×周波数) -> 最小位相の周波数応答
    def minimum_phase(log, n, phase)
      c, s = basis(n)
      w = D.ones(n / 2 + 1)
      w[1...-1] = 2
      cep = (log * w).dot(c) / n
      lift = D.zeros(n)
      lift[0] = lift[n / 2] = 1
      lift[1...n / 2] = 2
      cep *= lift
      phase&.each_with_index { |v, i| a = v / (1 + (i + 1) / 4.0); cep[true, 1 + i] -= a; cep[true, n - 1 - i] += a }
      m = Numo::NMath.exp(cep.dot(c.transpose).clip(-14, 6))
      t = -cep.dot(s.transpose)
      [m * Numo::NMath.cos(t), m * Numo::NMath.sin(t)]
    end

    def filter(src, log, n, hop, phase = nil)
      c, s = basis(n)
      win = 0.5 - Numo::NMath.cos(D.new(n).seq * (2 * Math::PI / n)) * 0.5
      f = log.shape[0]
      pad = D.zeros((f + 4) * hop + 2 * n)
      pad[(n / 2)...(n / 2 + src.size)] = src
      x = D.zeros(f, n)
      f.times { |j| x[j, true] = pad[(j * hop)...(j * hop + n)] * win }
      re = x.dot(c.transpose)
      im = -x.dot(s.transpose)
      hr, hi = minimum_phase(log, n, phase)
      a = re * hr - im * hi
      b = re * hi + im * hr
      w = D.ones(n / 2 + 1)
      w[1...-1] = 2
      y = ((a * w).dot(c) - (b * w).dot(s)) / n
      acc = D.zeros(pad.size)
      sum = D.zeros(pad.size) + 1e-12
      f.times { |j| r = (j * hop)...(j * hop + n); acc[r] += y[j, true] * win; sum[r] += win**2 }
      (acc / sum)[(n / 2)...(n / 2 + src.size)]
    end

    # f0: log(Hz/200)、voiced / noise: Mel-DCT の係数
    def render(f0, voiced, noise, phase: nil, seed: 0)
      t = f0.size
      hz = f0.to_a.map { (200 * Math.exp(_1)).clamp(50, 1100) }
      c = 0.0
      pulse = D[*Array.new(t * HOP) do |i|
        k, r = i.divmod(HOP)
        q = hz[k] * (hz[[k + 1, t - 1].min] / hz[k])**(r / HOP.to_f)
        c = (c + q / SR) % 1.0
        th = 2 * Math::PI * c
        h = [0.47 * SR / q, 1.0].max
        n = h.floor
        d = 2 * Math.sin(th / 2)
        ((d.abs < 1e-6 ? n : Math.sin((n + 0.5) * th) / d - 0.5) + (h - n) * Math.cos((n + 1) * th)) * Math.sqrt(2 / h)
      end]
      sub = ->(n, step) { Array.new(step * t + 3) { |j| [j, step * t - 1].min } }
      j2 = sub.(0, 2)
      sv = D.cast(voiced.dot(bins(voiced.shape[1], 257)))
      sv = (sv[j2.map { _1 / 2 }, true] + sv[j2.map { [(_1 + 1) / 2, t - 1].min }, true]) * 0.5
      sn = D.cast(noise.dot(bins(noise.shape[1], 129)))[sub.(0, 4).map { _1 / 4 }, true]
      Numo::NArray.srand(seed)
      filter(pulse, sv, 512, 128, phase) + filter(D.new(t * HOP).rand_norm, sn, 256, 64)
    end

    def bins(k, n) = (@bins ||= {})[[k, n]] ||= F[*(0...k).map { |c| (0...n).map { |b| Math.cos(c * Math::PI * Math.log(1 + 12_000.0 * b / (n - 1) / 700) / Mel::MAX) } }]

    def wav(path, x, peak: 0.7)
      s = (x * (peak / x.abs.max) * 32_767).round.to_a.map(&:to_i)
      data = s.pack("s<*")
      File.binwrite(path, ["RIFF", 36 + data.bytesize, "WAVEfmt ", 16, 1, 1, SR, SR * 2, 2, 16, "data", data.bytesize].pack("a4Va8VvvVVvva4V") + data)
    end
  end
end
