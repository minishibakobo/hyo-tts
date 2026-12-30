# frozen_string_literal: true

require "json"
require "numo/narray"

# 教師の声 (kome-tts の kome-voice.bin, Apache-2.0) を読み、フレームごとの高さ、周期成分、息の成分を出す。
# 計算の順序は mame-tts / kome-tts / chibi-tts (いずれも Apache-2.0) に合わせた Ruby 版。
class Teacher
  F = Numo::SFloat
  D = Numo::DFloat
  SR = 24_000
  HOP = 256

  def initialize(path)
    b = File.binread(path)
    n = b.unpack1("V")
    head = JSON.parse(b[4, n])
    @cfg = head["cfg"]
    at = 4 + n
    @w = head["t"].to_h do |name, shape, bits, axis|
      size = shape.inject(1, :*)
      if bits == 16
        v = half(b[at, 2 * size]).reshape(*shape)
        at += 2 * size
      else
        ns = size / shape[axis]
        sc = half(b[at, 2 * ns]).reshape(*shape.each_with_index.map { |s, i| i == axis ? 1 : s })
        at += 2 * ns
        nb = (size * bits + 7) / 8
        bin = b[at, nb].unpack1("b*")
        at += nb
        v = (F[*Array.new(size) { |i| bin[i * bits, bits].reverse.to_i(2) }] - (2**bits - 1) / 2.0).reshape(*shape) * sc
      end
      [name, v]
    end
  end

  # ids, pit: 音素と高さの段。返り値 { dur: 音素ごとのフレーム数, o: フレーム×135 }。o の列は 0 が log(Hz/200)、
  # 1..80 と 81..96 が周期成分のケプストラム、97..98 がその強さ、99..130 と 131..134 が息の成分
  def run(ids, pit, voice: 1, dur: nil)
    w = @w
    h = w["tok"][ids, true] + w["pit"][pit, true] + w["v1"][voice, true]
    h = stack(norm(h), "enc", @cfg["eb"], @cfg["el"])
    raw = h.dot(w["dur"]) + w["durb"]
    dur ||= ids.each_with_index.map do |id, i|
      [1, 2, 4].include?(id) || id >= 8 || raw[i, 1] > 0 ? [Math.exp(raw[i, 0].clamp(0, 6)) - 1, 1].max.round : 0
    end
    ix = dur.each_with_index.flat_map { |n, i| [i] * n }
    pos = F[*dur.flat_map { |n| Array.new(n) { |k| r = (k + 0.5) / n; [r, 1 - r, Math.log(1 + n) / 4, [k, n - 1 - k, 8].min / 8.0] } }]
    hd = stack(norm(h[ix, true] + pos.dot(w["pos"]) + w["v2"][voice, true]), "dec", @cfg["db"], @cfg["dl"])
    { dur:, o: (hd.dot(w["out"]) + w["outb"]) * w["std"] + w["mean"] }
  end

  # 対数振幅。周波数の列 hz での値 (フレーム×周波数) を、周期成分と息の成分について返す
  def self.spectra(o, hz_v, hz_n)
    lift = ->(n) { F[*(0...n).map { _1.zero? ? 2.0 : 1 / (1 + _1 / 4.0) }] }
    cos = ->(n, hz, from) { F[*(from...from + n).map { |k| hz.map { |f| Math.cos(2 * Math::PI * k * f / SR) } }] }
    t = o.shape[0]
    anti = F[*(1..16).map { 1 / (1 + _1 / 4.0) }]
    v = (o[true, 1..80] * lift.(80)).dot(cos.(80, hz_v, 0)) + (o[true, 81..96] * anti).dot(cos.(16, hz_v, 1)) + o[true, 97..98].mean(1).reshape(t, 1)
    n = (o[true, 99..130] * lift.(32)).dot(cos.(32, hz_n, 0)) + o[true, 131..134].mean(1).reshape(t, 1)
    [v, n]
  end

  # 教師の音 (24 kHz)。パルス列と雑音を、フレームごとのフィルタに通して足す
  def self.render(o, seed: 1)
    t = o.shape[0]
    hz = o[true, 0].to_a.map { (200 * Math.exp(_1)).clamp(50, 1100) }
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
    lift = ->(n) { F[*(0...n).map { _1.zero? ? 2.0 : 1 / (1 + _1 / 4.0) }] }
    j2 = (0...(2 * t + 3)).map { [_1, 2 * t - 1].min }
    p, q = j2.map { _1 / 2 }, j2.map { [(_1 + 1) / 2, t - 1].min }
    cv = D.zeros(j2.size, 512)
    cv[true, 0...80] = (o[p, 1..80] + o[q, 1..80]) * 0.5 * lift.(80)
    back = (o[p, 81..96] + o[q, 81..96]) * 0.5 * F[*(1..16).map { 1 / (1 + _1 / 4.0) }]
    16.times { |i| cv[true, 511 - i] = back[true, i] }
    cv[true, 0] += F[*j2.each_with_index.map { |s, i| o[p[i], 97 + s % 2] }]
    j4 = (0...(4 * t + 3)).map { [_1, 4 * t - 1].min }
    cn = D.zeros(j4.size, 256)
    cn[true, 0...32] = o[j4.map { _1 / 4 }, 99..130] * lift.(32)
    cn[true, 0] += F[*j4.map { o[_1 / 4, 131 + _1 % 4] }]
    Numo::NArray.srand(seed)
    filter(pulse, cv, 512, 128) + filter(D.new(t * HOP).rand_norm, cn, 256, 64)
  end

  def self.basis(n) = (@basis ||= {})[n] ||= begin
    k = D.new(n / 2 + 1, 1).seq * D.new(1, n).seq * (2 * Math::PI / n)
    [Numo::NMath.cos(k), Numo::NMath.sin(k)]
  end

  def self.filter(src, cep, n, hop)
    c, s = basis(n)
    win = 0.5 - Numo::NMath.cos(D.new(n).seq * (2 * Math::PI / n)) * 0.5
    f = cep.shape[0]
    pad = D.zeros((f + 4) * hop + 2 * n)
    pad[(n / 2)...(n / 2 + src.size)] = src
    x = D.zeros(f, n)
    f.times { |j| x[j, true] = pad[(j * hop)...(j * hop + n)] * win }
    re = x.dot(c.transpose)
    im = -x.dot(s.transpose)
    m = Numo::NMath.exp(cep.dot(c.transpose).clip(-14, 6))
    a = -cep.dot(s.transpose)
    hr, hi = m * Numo::NMath.cos(a), m * Numo::NMath.sin(a)
    p, q = re * hr - im * hi, re * hi + im * hr
    w = D.ones(n / 2 + 1)
    w[1...-1] = 2
    y = ((p * w).dot(c) - (q * w).dot(s)) / n
    acc = D.zeros(pad.size)
    sum = D.zeros(pad.size) + 1e-12
    f.times { |j| r = (j * hop)...(j * hop + n); acc[r] += y[j, true] * win; sum[r] += win**2 }
    (acc / sum)[(n / 2)...(n / 2 + src.size)]
  end

  private

  def half(bin)
    F[*bin.unpack("v*").map do |v|
      s = v[15] == 1 ? -1.0 : 1.0
      e = (v >> 10) & 31
      m = v & 1023
      e.zero? ? s * m * 2.0**-24 : s * (1 + m / 1024.0) * 2.0**(e - 15)
    end]
  end

  def norm(x) = x / Numo::SFloat::Math.sqrt((x**2).mean(1).reshape(x.shape[0], 1) + 1.2e-7)

  # 同じ重みのかたまりを loops 回使い回す畳み込みの網
  def stack(h, side, blocks, loops)
    t, d = h.shape
    i = -1
    loops.times do |l|
      dil = 1 << (l % 3)
      blocks.times do |b|
        r = norm(h) * @w["#{side}.g"][i += 1, true] + @w["#{side}.b"][i, true]
        dw = @w["#{side}.dw.#{b}"]
        k = dw.shape[-1]
        dw = dw.reshape(d, k)
        c = F.zeros(t, d)
        k.times do |j|
          s = (j - k / 2) * dil
          next if s.abs >= t
          to, from = s >= 0 ? [0...(t - s), s...t] : [-s...t, 0...(t + s)]
          c[to, true] += r[from, true] * dw[true, j]
        end
        h += c.dot(@w["#{side}.w1.#{b}"]).clip(0, nil).dot(@w["#{side}.w2.#{b}"])
      end
    end
    norm(h)
  end
end
