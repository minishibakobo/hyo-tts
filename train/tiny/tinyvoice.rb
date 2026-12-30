# frozen_string_literal: true
# K2FN (awa-tts) と looped-cnn (mame-tts / kome-tts) の声を読んで計算する。
# 計算方法は awa-tts, mame-tts (いずれも Apache-2.0) に基づく。
require "json"
require "numo/narray"

module TinyVoice
  F = Numo::SFloat
  SYMS = %w[<pad> <bos> <eos> <sp> <unk> _ ? ! a i u e o A I U E O k g s z t d n h b p m y r w f j v N cl
            sh ch ts ky gy hy by py my ny ry fy ty dy kw gw].freeze
  ID = SYMS.each_with_index.to_h.freeze
  BREAKS = %w[<bos> <eos> <sp> _ ? !].map { ID[_1] }.freeze
  MAJOR = %w[_ <eos> ? !].map { ID[_1] }.freeze
  VOWELS = %w[a i u e o].map { ID[_1] }.freeze
  UNVOICED_V = %w[A I U E O].map { ID[_1] }.freeze

  module_function

  def f16(v)
    s = v[15] == 1 ? -1.0 : 1.0
    e = (v >> 10) & 31
    m = v & 1023
    e.zero? ? s * m * 2.0**-24 : s * (1 + m / 1024.0) * 2.0**(e - 15)
  end

  def rms_norm(x) = x / Numo::SFloat::Math.sqrt((x**2).mean(1).reshape(x.shape[0], 1) + 1.2e-7)

  # 1ブロックを loops 回使い回す ConvNeXt。gain/bias だけが周ごとに違う
  def stack(h, blocks, loops, gain, bias)
    t, d = h.shape
    i = 0
    loops.times do |l|
      dil = 1 << (l % 3)
      blocks.each do |dw, w1, w2|
        r = rms_norm(h) * gain[i, true] + bias[i, true]
        i += 1
        k = dw.shape[1]
        c = F.zeros(t, d)
        k.times do |j|
          s = (j - k / 2) * dil
          next if s.abs >= t
          to, from = s >= 0 ? [0...(t - s), s...t] : [-s...t, 0...(t + s)]
          c[to, true] += r[from, true] * dw[true, j]
        end
        h += c.dot(w1).clip(0, nil).dot(w2)
      end
    end
    rms_norm(h)
  end

  # 長さ (log1p) と有無のロジットから、フレームの並びと位置の特徴を作る
  def regulate(ids, raw)
    dur = ids.each_with_index.map do |id, i|
      on = [1, 2, 4].include?(id) || id >= 8 || raw[i, 1] > 0
      on ? [Math.exp(raw[i, 0].clamp(0, 6)) - 1, 1].max.round : 0
    end
    ix = dur.each_with_index.flat_map { |n, i| [i] * n }
    pos = dur.flat_map do |n|
      Array.new(n) { |k| r = (k + 0.5) / n; [r, 1 - r, Math.log(1 + n) / 4, [k, n - 1 - k, 8].min / 8.0] }
    end
    [dur, ix, F[*pos]]
  end

  class Awa
    attr_reader :symbols, :sections, :arch, :phase, :prior
    ARCH = [
      { sep: false, d: 24, eh: 52, dh: 52, ek: 7, dk: 7, r: 6, ch: 24, cn: 12 },
      { sep: true,  d: 22, eh: 28, dh: 48, ek: 5, dk: 7, r: 6, ch: 24, cn: 12 },
      { sep: false, d: 22, eh: 42, dh: 42, ek: 7, dk: 7, r: 5, ch: 22, cn: 12 }
    ].freeze
    EL = 4
    DL = 8

    def initialize(bytes)
      raise "K2FN ではありません" unless bytes.start_with?("K2FN")
      @arch = a = ARCH.fetch(bytes.getbyte(4))
      at = 5
      half = -> { v = TinyVoice.f16(bytes[at, 2].unpack1("v")); at += 2; v }
      i8 = lambda do |*shape|
        s = half.call
        n = shape.inject(:*)
        v = bytes[at, n].unpack("c*").map { _1 * s }
        at += n
        F[*v].reshape(*shape)
      end
      @durb = [half.call, half.call]
      @f0_bias = half.call
      @tau = bytes[at, 2].unpack("cc").map { _1 * 4 / 127.0 }
      at += 2
      @mean = i8.(a[:ch] + a[:cn])
      @phase = i8.(16)
      @f0_lin = i8.(16, 3)
      @dur_lin = i8.(16, 2)
      head = at
      d = a[:d]
      spec = [[:base_dur, [36], nil], [:in_proj, [40, d], 0]]
      spec += if a[:sep]
                [[:edw, [d, a[:ek]], 1], [:ew1, [d, a[:eh]], nil], [:ew2, [a[:eh], d], 0],
                 [:ddw, [d, a[:dk]], 1], [:dw1, [d, a[:dh]], nil], [:dw2, [a[:dh], d], 0]]
              else
                [[:ddw, [d, a[:dk]], 1], [:dw1, [d, a[:dh]], nil], [:dw2, [a[:dh], d], 0]]
              end
      spec += [[:gb_u, [24, a[:r]], nil], [:gb_v, [a[:r], d], nil], [:pos, [4, d], nil],
               [:out_v, [d, a[:ch]], 0], [:out_n, [d, a[:cn]], 0], [:dur_w, [d, 2], 0], [:f0_h, [d, 3], 0], [:f0_d, [d, 1], nil]]
      scales = spec.map do |_, shape, axis|
        n = axis.nil? ? 1 : shape[1 - axis]
        v = bytes[at, n].unpack("c*").map { Math.exp(_1 * 0.038) }
        at += n
        axis.nil? ? v[0] : F[*v].reshape(*(axis.zero? ? [1, n] : [n, 1]))
      end
      steps = at
      @prior = bytes[at, 2].unpack("CC")
      at += 2
      total = spec.sum { _1[1].inject(:*) }
      @symbols = RangeCoder.decode(bytes.byteslice(at..), total, RangeCoder.cdf(*@prior))
      @sections = { head: head, scales: steps - head, prior: 2, coded: bytes.bytesize - at }
      p = 0
      @w = spec.each_with_index.to_h do |(name, shape, _), i|
        n = shape.inject(:*)
        v = F[*@symbols[p, n].map { _1 - 15 }].reshape(*shape) * scales[i]
        p += n
        [name, v]
      end
      @w[:edw], @w[:ew1], @w[:ew2] = @w.values_at(:ddw, :dw1, :dw2) unless a[:sep]
    end

    def run(ids, pit, forced: nil)
      w = @w
      pros = Features.prosody(ids, pit)
      x = F.hstack([Features.articulation[ids, true], pros])
      g = w[:gb_u].dot(w[:gb_v])
      gain, bias = g[0...12, true] + 1, g[12...24, true]
      h = TinyVoice.stack(TinyVoice.rms_norm(x.dot(w[:in_proj])), [w.values_at(:edw, :ew1, :ew2)], EL, gain[0...4, true], bias[0...4, true])
      raw = h.dot(w[:dur_w]) + pros.dot(@dur_lin)
      base = Features.base_duration(w[:base_dur])
      raw[true, 0] += base[ids] + @durb[0]
      raw[true, 1] += @durb[1]
      dur, ix, xp = TinyVoice.regulate(ids, raw)
      dur, ix, xp = forced if forced
      hd = TinyVoice.stack(TinyVoice.rms_norm(h[ix, true] + xp.dot(w[:pos])), [w.values_at(:ddw, :dw1, :dw2)], DL, gain[4...12, true], bias[4...12, true])
      q = (pros.dot(@f0_lin) + h.dot(w[:f0_h]))[ix, true]
      a, b = xp[true, 0], xp[true, 1]
      macro = b * b * q[true, 0] + a * b * q[true, 1] * 2 + a * a * q[true, 2]
      f0 = smooth(macro) + hd.dot(w[:f0_d])[true, 0] + @f0_bias
      sv = F[*(0...@arch[:ch]).map { _1.zero? ? 3.0 : 1.5 / (1 + 0.25 * _1) }]
      sn = F[*(0...@arch[:cn]).map { _1.zero? ? 2.5 : 1.2 / (1 + 0.28 * _1) }]
      ch = @arch[:ch]
      zv = hd.dot(w[:out_v]) * sv + @mean[0...ch]
      zn = hd.dot(w[:out_n]) * sn + @mean[ch..]
      { dur: dur, raw: raw, f0: f0, zv: zv, zn: zn, voiced: zv.dot(Mel.dct(ch, 64)), noise: zn.dot(Mel.dct(@arch[:cn], 32)) }
    end

    private

    def smooth(x)
      tf, tb = @tau.map { Math.log(1 + Math.exp(_1)).clamp(0.15, 5.0) }
      k = (1..5).map { Math.exp(-(6 - _1) / tf) } + [1.0] + (1..5).map { Math.exp(-_1 / tb) }
      s = k.sum
      n = x.size
      F[*(0...n).map { |t| k.each_with_index.sum { |c, j| i = t + j - 5; i.between?(0, n - 1) ? x[i] * c : 0.0 } / s }]
    end
  end

  # mame-tts の chibi-tts-looped-cnn.bin と kome-tts の *.bin
  class Looped
    attr_reader :cfg, :name
    def initialize(bytes)
      n = bytes.unpack1("V")
      head = JSON.parse(bytes[4, n])
      @cfg = head["cfg"]
      @name = head["name"]
      at = 4 + n
      @w = head["t"].to_h do |name, shape, bits, axis|
        size = shape.inject(1, :*)
        if bits == 16
          v = F[*bytes[at, 2 * size].unpack("v*").map { TinyVoice.f16(_1) }].reshape(*shape)
          at += 2 * size
        else
          ns = size / shape[axis]
          sc = F[*bytes[at, 2 * ns].unpack("v*").map { TinyVoice.f16(_1) }].reshape(*shape.each_with_index.map { |s, i| i == axis ? 1 : s })
          at += 2 * ns
          nb = (size * bits + 7) / 8
          bin = bytes[at, nb].unpack1("b*")
          at += nb
          mid = (2**bits - 1) / 2.0
          q = Array.new(size) { |i| (0...bits).sum { |b| bin.getbyte(i * bits + b) == 49 ? 1 << b : 0 } - mid }
          v = F[*q].reshape(*shape) * sc
        end
        [name, v]
      end
    end

    def run(ids, pit, voice:, forced: nil)
      w = @w
      c = @cfg
      blocks = ->(k, n) { (0...n).map { |b| dw = w["#{k}.dw.#{b}"]; [dw.reshape(dw.shape[0], dw.shape[-1]), w["#{k}.w1.#{b}"], w["#{k}.w2.#{b}"]] } }
      h = w["tok"][ids, true] + w["pit"][pit, true] + w["v1"][voice, true]
      h = TinyVoice.stack(TinyVoice.rms_norm(h), blocks.("enc", c["eb"]), c["el"], w["enc.g"], w["enc.b"])
      raw = h.dot(w["dur"]) + w["durb"]
      dur, ix, xp = TinyVoice.regulate(ids, raw)
      dur, ix, xp = forced if forced
      hd = h[ix, true] + xp.dot(w["pos"]) + w["v2"][voice, true]
      hd = TinyVoice.stack(TinyVoice.rms_norm(hd), blocks.("dec", c["db"]), c["dl"], w["dec.g"], w["dec.b"])
      o = (hd.dot(w["out"]) + w["outb"]) * w["std"] + w["mean"]
      { dur: dur, raw: raw, f0: o[true, 0], forced: [dur, ix, xp],
        voiced: Mel.from_cepstrum(o[true, 1..80], o[true, 97..98]) + Mel.anti(o[true, 81..96]), noise: Mel.from_cepstrum(o[true, 99..130], o[true, 131..134]) }
    end
  end

  module RangeCoder
    module_function

    TOP = 1 << 30
    HALF = 1 << 29
    QTR = 1 << 28

    def cdf(p0b, bb)
      p0 = 0.05 + p0b / 255.0 * 0.9
      beta = 0.15 + bb / 255.0 * 2.5
      e = (-15..15).map { _1.zero? ? 0.0 : Math.exp(-beta * _1.abs) }
      s = e.sum
      n = e.each_with_index.map { |x, i| pr = i == 15 ? p0 : (1 - p0) * x / s; [1, (pr * (16_384 - 31)).round(half: :even)].max }
      n[15] += 16_384 - n.sum
      n.inject([0]) { |a, x| a << a[-1] + x }
    end

    def decode(bytes, count, cdf)
      bits = bytes.unpack1("B*").each_char.map(&:to_i)
      nxt = -> { bits.shift || 0 }
      val = 30.times.inject(0) { |v, _| (v << 1) | nxt.call }
      lo = 0
      hi = TOP - 1
      Array.new(count) do
        r = hi - lo + 1
        t = ((val - lo + 1) * 16_384 - 1) / r
        s = cdf.bsearch_index { _1 > t } - 1
        hi = lo + r * cdf[s + 1] / 16_384 - 1
        lo += r * cdf[s] / 16_384
        loop do
          off = if hi < HALF then 0 elsif lo >= HALF then HALF elsif lo >= QTR && hi < 3 * QTR then QTR else break end
          lo = (lo - off) << 1
          hi = ((hi - off) << 1) | 1
          val = ((val - off) << 1) | nxt.call
        end
        s
      end
    end

    def encode(symbols, cdf)
      out = +""
      wait = 0
      put = ->(b) { out << b << (b == "1" ? "0" : "1") * wait; wait = 0 }
      lo = 0
      hi = TOP - 1
      symbols.each do |s|
        r = hi - lo + 1
        hi = lo + r * cdf[s + 1] / 16_384 - 1
        lo += r * cdf[s] / 16_384
        loop do
          if hi < HALF then put.("0"); off = 0
          elsif lo >= HALF then put.("1"); off = HALF
          elsif lo >= QTR && hi < 3 * QTR then wait += 1; off = QTR
          else break
          end
          lo = (lo - off) << 1
          hi = ((hi - off) << 1) | 1
        end
      end
      wait += 1
      put.(lo < QTR ? "0" : "1")
      [out].pack("B*")
    end
  end

  module Mel
    module_function

    MAX = Math.log(1 + 12_000 / 700.0)

    def dct(n, points) = F[*(0...n).map { |k| (0...points).map { |m| Math.cos(k * Math::PI * m / (points - 1)) } }]

    def anti(c)
      m = F[*(1..16).map { |k| (0...64).map { |j| hz = 700 * (Math.exp(MAX * j / 63) - 1); Math.cos(k * Math::PI * hz / 12_000) / (1 + k / 4.0) } }]
      c.dot(m)
    end

    # chibi 系の因果ケプストラム -> 0..12 kHz を mel 等間隔で見た対数振幅
    def from_cepstrum(c, gains)
      n = c.shape[1]
      pts = n == 80 ? 64 : 32
      lift = F[*(0...n).map { _1.zero? ? 2.0 : 1 / (1 + _1 / 4.0) }]
      cos = F[*(0...n).map { |k| (0...pts).map { |m| hz = 700 * (Math.exp(MAX * m / (pts - 1)) - 1); Math.cos(k * Math::PI * hz / 12_000) } }]
      (c * lift).dot(cos) + gains.mean(1).reshape(c.shape[0], 1)
    end
  end

  module Features
    module_function

    V = [[0, 1, 0, 0, 0], [1, 0, 1, 0, 0], [1, 0, 0, 1, 0.7], [0, 0.3, 1, 0, 0], [0, 0.3, 0, 1, 1]].freeze
    # 有声か, 調音法の列, 調音位置の列, 口蓋化
    C = { "k" => [0, 15, 22, 0], "g" => [1, 15, 22, 0], "s" => [0, 16, 21, 0], "z" => [1, 16, 21, 0], "t" => [0, 15, 21, 0],
          "d" => [1, 15, 21, 0], "n" => [1, 18, 21, 0], "h" => [0, 16, 0, 0], "b" => [1, 15, 20, 0], "p" => [0, 15, 20, 0],
          "m" => [1, 18, 20, 0], "y" => [1, 19, 22, 1], "r" => [1, 19, 21, 0], "w" => [1, 19, 20, 0.5], "f" => [0, 16, 20, 0],
          "j" => [1, 17, 22, 1], "v" => [1, 16, 20, 0], "sh" => [0, 16, 22, 1], "ch" => [0, 17, 22, 1], "ts" => [0, 17, 21, 0],
          "ky" => [0, 15, 22, 1], "gy" => [1, 15, 22, 1], "hy" => [0, 16, 22, 1], "by" => [1, 15, 20, 1], "py" => [0, 15, 20, 1],
          "my" => [1, 18, 20, 1], "ny" => [1, 18, 21, 1], "ry" => [1, 19, 21, 1], "fy" => [0, 16, 20, 1], "ty" => [0, 15, 21, 1],
          "dy" => [1, 15, 21, 1], "kw" => [0, 15, 22, 0.5], "gw" => [1, 15, 22, 0.5] }.freeze

    def articulation
      @articulation ||= begin
        m = Array.new(56) { [0.0] * 24 }
        SYMS.each_with_index do |s, i|
          r = m[i]
          case s
          when "<pad>", "<unk>" then r[0] = 1.0
          when "<bos>" then r[0] = r[1] = 1.0
          when "<eos>" then r[0] = r[2] = 1.0
          when "<sp>" then r[0] = r[3] = 1.0
          when "_" then r[3] = 1.0
          when "?" then r[3] = r[4] = 1.0
          when "!" then r[3] = r[5] = 1.0
          when /\A[aiueo]\z/i
            r[6] = 1.0
            r[s =~ /[A-Z]/ ? 7 : 14] = 1.0
            r[8, 5] = V["aiueo".index(s.downcase)].map(&:to_f)
          when "N" then r[13] = r[14] = r[18] = 1.0; r[22] = 0.5; r[23] = -1.0
          when "cl" then r[13] = r[15] = 1.0; r[23] = -0.5
          else
            v, man, pl, pal = C.fetch(s)
            r[13] = 1.0
            r[14] = v.to_f
            r[man] = 1.0
            r[pl] = 1.0 if pl.positive?
            r[23] = pal.to_f
          end
          n = Math.sqrt(r.sum { _1 * _1 })
          r.map! { _1 / n } if n > 1e-6
        end
        F[*m]
      end
    end

    CORE = %w[<bos> <eos> <sp> _ ? ! a i u e o k g s z t d n h b p m y r w f j v N cl sh ch ts].freeze

    def base_duration(b)
      F[*SYMS.map do |s|
        if (i = CORE.index(s)) then b[i]
        elsif %w[<pad> <unk>].include?(s) then b[2]
        elsif s =~ /\A[AIUEO]\z/ then b[CORE.index(s.downcase)] + b[33]
        else b[CORE.index(s[0])] + b[s[1] == "w" ? 35 : 34]
        end
      end]
    end

    FRIC = (%w[s sh h f ch ts t k p hy ky py ty].map { ID[_1] } + UNVOICED_V).freeze

    def prosody(ids, pit)
      n = ids.size
      f = Array.new(n) { [0.0] * 16 }
      q = ids.include?(ID["?"]) ? 1.0 : 0.0
      falls = 0
      i = 0
      while i < n
        (i += 1; next) if BREAKS.include?(ids[i])
        s = i
        i += 1 while i < n && !BREAKS.include?(ids[i])
        seen = false
        (s...i).each do |k|
          f[k][6] = i - s > 1 ? (k - s) / (i - s - 1.0) : 0.0
          f[k][7] = Math.exp(-(i - 1 - k) / 2.0)
          f[k][8] = [falls / 4.0, 1.0].min
          f[k][9] = 1.0 if seen && pit[k] == 1
          seen = true if pit[k] == 3
        end
        falls += 1 if seen
        falls = [0, falls - 2].max if i < n && ids[i] == ID["_"]
      end
      n.times do |k|
        r = f[k]
        t = ids[k]
        r[pit[k]] = 1.0
        r[4] = k / [n - 1.0, 1.0].max
        r[5] = Math.exp(-(n - 1 - k) / 4.0)
        r[10] = q * (0.2 + 0.8 * Math.exp(-(n - 1 - k) / 5.0))
        r[11] = if VOWELS.include?(t) then 1.0 elsif t == ID["N"] then 0.5
                elsif UNVOICED_V.include?(t) || t == ID["cl"] then -0.5 elsif BREAKS.include?(t) then -1.0 else 0.0 end
        nxt = ids[k + 1] || ID["<eos>"]
        r[12] = 1.0 if (VOWELS.include?(t) || t == ID["N"]) && MAJOR.include?(nxt)
        r[13] = 1.0 if k >= n - 3 && !MAJOR.include?(t) && t != ID["<bos>"]
        r[14] = 1.0 if MAJOR.include?(t) || t == ID["<bos>"]
        r[15] = FRIC.include?(t) ? 1.0 : (%w[z j v].include?(SYMS[t]) ? 0.5 : 0.0)
      end
      F[*f]
    end
  end

  # 片仮名 + ' / _ -> 音素番号と高さ (1低 2高 3下がり目)
  module Kana
    module_function

    ONE = {}
    { "アイウエオ" => "", "カキクケコ" => "k", "ガギグゲゴ" => "g", "サ_スセソ" => "s", "ザ_ズゼゾ" => "z", "タ__テト" => "t", "ダ__デド" => "d",
      "ナニヌネノ" => "n", "ハヒ_ヘホ" => "h", "バビブベボ" => "b", "パピプペポ" => "p", "マミムメモ" => "m", "ヤ_ユ_ヨ" => "y", "ラリルレロ" => "r",
      "ワ" => "w", "_シ" => "sh", "_ジ" => "j", "_チ" => "ch", "__ツ" => "ts", "__フ" => "f" }.each do |row, c|
      row.each_char.with_index { |k, i| ONE[k] = [c, "aiueo"[i]].reject(&:empty?) unless k == "_" }
    end
    ONE.merge!("ン" => ["N"], "ッ" => ["cl"], "ヲ" => ["o"])
    TWO = { "キ" => "ky", "ギ" => "gy", "シ" => "sh", "ジ" => "j", "チ" => "ch", "ニ" => "ny", "ヒ" => "hy", "ビ" => "by", "ピ" => "py", "ミ" => "my", "リ" => "ry" }.freeze
    VL = %w[k s t h p f sh ch ts ky hy py fy ty kw].freeze
    FR = %w[s sh h f hy fy].freeze

    def moras(s)
      out = []
      s.scan(/[^ャュョ][ャュョ]?/) do |k|
        if k[1] then out << [TWO.fetch(k[0]), { "ャ" => "a", "ュ" => "u", "ョ" => "o" }[k[1]]]
        elsif k == "ー" then out << (out[-1] == ["N"] ? ["N"] : [out.flatten.reverse.find { "aiueo".include?(_1) }])
        else out << ONE.fetch(k)
        end
      end
      out
    end

    def encode(text)
      last = { "?" => "?", "？" => "?", "!" => "!", "。" => "_" }[text[-1]]
      list = text.delete("。？?!").scan(%r{([^/_]+)([/_]?)})
      m = list.each_with_index.flat_map do |(ph, sep), pi|
        ms = moras(ph.delete("'"))
        nuc = ph.include?("'") ? moras(ph[/\A[^']*/]).size : 0
        tail = nuc == ms.size
        nuc = 0 if tail
        hi = ms.each_index.map { |j| nuc == 1 ? j.zero? : j.positive? && (nuc.zero? || j < nuc) }
        ms.each_index.map do |j|
          fin = j == ms.size - 1
          v = !hi[j] ? 1 : (!fin && !hi[j + 1] ? 3 : 2)
          v = 3 if fin && tail && ph.include?("'")
          { p: ms[j].dup, v: v, sep: fin ? (pi == list.size - 1 ? nil : (sep == "_" ? "_" : "<sp>")) : "" }
        end
      end
      m[-1][:sep] = last || "<eos>"
      devoice(m)
      ids = [1]
      pit = [0]
      m.each do |x|
        x[:p].each { ids << ID.fetch(_1); pit << x[:v] }
        (ids << ID.fetch(x[:sep]); pit << 0) unless ["", "<eos>"].include?(x[:sep])
      end
      [ids << 2, pit << 0]
    end

    def devoice(m)
      fin = ->(x) { !["", "<sp>"].include?(x[:sep]) }
      cand = ->(x) { x && x[:p].size == 2 && "iu".include?(x[:p][1]) && VL.include?(x[:p][0]) }
      can = lambda do |k|
        x, y = m[k], m[k + 1]
        next x[:p] == %w[s u] if y.nil? || fin.(x)
        x[:v] != 3 && y[:p] != ["cl"] && y[:p].size == 2 && VL.include?(y[:p][0])
      end
      done = []
      k = 0
      while k < m.size
        if cand.(m[k]) && !(k.positive? && done[k - 1]) && can.(k)
          y = m[k + 1]
          if y && !fin.(m[k]) && FR.include?(y[:p][0]) && cand.(y) && can.(k + 1) then done[k += 1] = true
          else done[k] = true
          end
        end
        k += 1
      end
      m.each_with_index { |x, i| x[:p][1] = x[:p][1].upcase if done[i] }
    end
  end
end
