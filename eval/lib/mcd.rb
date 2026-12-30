# frozen_string_literal: true

require "numo/narray"

# メルケプストラム距離 (dB)。長さの違いは動的計画法で合わせる。16 kHz、窓 512、間隔 160、24 次 (大きさの 0 次は除く)
module Mcd
  D = Numo::DFloat
  N = 512
  k = D.new(N / 2 + 1, 1).seq.dot(D.new(1, N).seq) * (2 * Math::PI / N)
  COS, SIN = Numo::NMath.cos(k).transpose, Numo::NMath.sin(k).transpose
  WIN = 0.5 - Numo::NMath.cos(D.new(N).seq * (2 * Math::PI / N)) * 0.5
  mel = ->(f) { 1127 * Math.log(1 + f / 700.0) }
  BANK = begin
    e = (0..41).map { mel.(60) + (mel.(7_800) - mel.(60)) * _1 / 41 }
    D[*(0..N / 2).map { |b| m = mel.(b * 16_000.0 / N); (0...40).map { |i| [[(m - e[i]) / (e[i + 1] - e[i]), (e[i + 2] - m) / (e[i + 2] - e[i + 1])].min, 0].max } }]
  end
  DCT = D[*(0...40).map { |j| (1..24).map { |i| Math.cos(Math::PI * i * (j + 0.5) / 40) * 2 / 40.0 } }]

  module_function

  def cepstra(x)
    x = D[*x]
    f = (x.size - N) / 160
    m = D.zeros(f, N)
    f.times { |i| m[i, true] = x[(i * 160)...(i * 160 + N)] * WIN }
    p = (m.dot(COS)**2 + m.dot(SIN)**2).dot(BANK)
    [Numo::NMath.log(p + 1e-6).dot(DCT) / 2, p.sum(1)]
  end

  # 音の出ている所 (教師の山から 45 dB 以内) だけで平均する
  def distance(ref, x)
    a, pa = cepstra(ref)
    b, = cepstra(x)
    n, m = a.shape[0], b.shape[0]
    d = Numo::NMath.sqrt(((a**2).sum(1).reshape(n, 1) + (b**2).sum(1).reshape(1, m) - a.dot(b.transpose) * 2).clip(0, nil) * 2) * (10 / Math.log(10))
    loud = pa.gt(pa.max * 10**-4.5).to_a
    inf = 1e18
    cost = Array.new(m + 1, inf)
    cost[0] = 0.0
    from = []
    width = 60
    n.times do |i|
      row = d[i, true].to_a
      nxt = Array.new(m + 1, inf)
      mid = i * m / n
      t = Array.new(m, 0)
      ([mid - width, 0].max..[mid + width, m - 1].min).each do |j|
        x0, x1, x2 = cost[j], cost[j + 1], nxt[j]
        best, w = x0 <= x1 && x0 <= x2 ? [x0, 0] : x1 <= x2 ? [x1, 1] : [x2, 2]
        nxt[j + 1] = best + row[j]
        t[j] = w
      end
      from << t
      cost = nxt
    end
    i, j = n - 1, m - 1
    s = c = 0
    while i >= 0 && j >= 0
      (s += d[i, j]; c += 1) if loud[i] == 1
      case from[i][j] when 0 then i -= 1; j -= 1 when 1 then i -= 1 else j -= 1 end
    end
    s / c
  end
end
