# frozen_string_literal: true
# awa-tts の 2 KB の声 (K2FN, 分離型) の形と、その書き出し。形と量子化は awa-tts の train/ (Apache-2.0) に基づく。
require_relative "tinyvoice"

module K2FN
  F = Numo::SFloat
  D = 22
  EL = 4
  DL = 8
  CH = 24
  CN = 12
  STEP = 0.038
  PHASE = [5.64694, 2.44553, -2.26767, -1.73410, 0, 0.66696, -1.33392, -1.02267, -0.26678, 0.17786, -0.40018, -0.08893, -0.88928, 0.17786, 0.26678, -1.245].freeze
  # 5ビットに丸める行列。axis は倍率を共有する向き (nil は全体で1つ)、rate は圧縮の効かせ方
  Mat = Data.define(:name, :shape, :axis, :init, :rate) do
    def scale_shape = axis.nil? ? [1, 1] : shape.each_with_index.map { |n, i| i == axis ? 1 : n }
  end
  root = ->(n) { 1 / Math.sqrt(n) }
  MATS = [
    [:base_dur, [36, 1], nil, 0, 0.30], [:in_proj, [40, D], 0, root[40], 0.65],
    [:enc_dw, [D, 5], 1, 0.25, 0.45], [:enc_w1, [D, 28], nil, root[D], 1.0], [:enc_w2, [28, D], 0, 0.35 * root[28], 1.0],
    [:dec_dw, [D, 7], 1, 0.25, 0.45], [:dec_w1, [D, 48], nil, root[D], 1.0], [:dec_w2, [48, D], 0, 0.35 * root[48], 1.0],
    [:gb_u, [24, 6], nil, 0.25, 0.55], [:gb_v, [6, D], nil, 0.25, 0.55], [:pos, [4, D], nil, 0.30, 0.55],
    [:out_v, [D, CH], 0, 0.4 * root[D], 0.55], [:out_n, [D, CN], 0, 0.4 * root[D], 0.35],
    [:dur_w, [D, 2], 0, 0, 0.15], [:f0_h, [D, 3], 0, 0, 0.15], [:f0_d, [D, 1], nil, 0, 0.15]
  ].map { Mat.new(*_1) }.freeze
  TABLES = %i[mean f0_lin dur_lin].freeze      # 8ビットで持つ小さな表

  module_function

  def snap(log) = (log / STEP).round.clip(-127, 127) * STEP
  def codes(w, log, mask = nil) = (mask ? w * mask : w).then { |x| (x / Numo::SFloat::Math.exp(snap(log))).round.clip(-15, 15) }.then { mask ? _1 * mask : _1 }
  def unit8(w) = [w.abs.max, 1e-5].max / 127.0
  def widest(w, axis) = axis.nil? ? F[[w.abs.max]] : w.abs.max(axis: axis, keepdims: true)

  def symbols(p, masks = nil) = MATS.flat_map { |m| (codes(p[m.name], p[:"#{m.name}_s"], masks&.fetch(m.name)) + 15).to_a.flatten.map(&:to_i) }

  def bits(count, prior)
    c = (@cdf ||= {})[prior] ||= TinyVoice::RangeCoder.cdf(*prior).each_cons(2).map { |a, b| -Math.log2((b - a) / 16_384.0) }
    count.each_with_index.sum { |n, i| n * c[i] }
  end

  # 分布の2つの値を、粗く探してから細かく合わせる
  def prior(sym)
    count = Array.new(31, 0)
    sym.each { count[_1] += 1 }
    best = (0..255).step(15).to_a.product((0..255).step(15).to_a).min_by { bits(count, _1) }
    [5, 2, 1].each { |d| best = [-2, -1, 0, 1, 2].product([-2, -1, 0, 1, 2]).map { |a, b| [(best[0] + a * d).clamp(0, 255), (best[1] + b * d).clamp(0, 255)] }.min_by { bits(count, _1) } }
    [best, bits(count, best)]
  end

  HEAD = 5 + 6 + 2 + 2 + 36 + 2 + 16 + 2 + 48 + 2 + 32
  def size(p, masks = nil) = HEAD + MATS.sum { _1.scale_shape.inject(:*) } + 2 + (prior(symbols(p, masks))[1] / 8).ceil + 2

  def half(v)
    return [0].pack("v") if v.zero?
    e = Math.log2(v.abs).floor.clamp(-14, 15)
    m = (v.abs / 2.0**e * 1024).round
    (e += 1; m = 1024) if m == 2048
    [(v.negative? ? 32_768 : 0) | (m < 1024 ? m : ((e + 15) << 10) + m - 1024)].pack("v")
  end

  def dump(p, masks = nil)
    byte = ->(a) { a.to_a.flatten.map { _1.round.clamp(-127, 127) }.pack("c*") }
    table = ->(a) { u = unit8(a); half(u) + byte.(a / u) }
    sym = symbols(p, masks)
    pr, = prior(sym)
    ["K2FN\x01".b, half(p[:dur_b][0]), half(p[:dur_b][1]), half(p[:f0_b][0]), byte.(p[:tau] / (4 / 127.0)), table.(p[:mean]), table.(F[*PHASE]), table.(p[:f0_lin]), table.(p[:dur_lin]),
     *MATS.map { byte.(p[:"#{_1.name}_s"] / STEP) }, pr.pack("CC"), TinyVoice::RangeCoder.encode(sym, TinyVoice::RangeCoder.cdf(*pr))].join
  end
end
