# frozen_string_literal: true
# 声の網と損失を Torobi の Graph DSL で書く。文は1列につなげ、畳み込みは「隣の行の番号表」と take で表す。
require "torobi"
require_relative "k2fn"

module Net
  include K2FN
  M = K2FN::MATS

  module_function

  def norm(g, h) = h * (1.0 / (g.mean(h.square, axes: [-1], keepdims: true) + 1.2e-7).sqrt)
  def least(x, v) = x - (x - v).relu
  def most(x, v) = (x - v).relu + v
  def softplus(x) = (x.exp + 1.0).log
  def row(x, i) = x.slice(axis: 0, start: i, length: 1)
  def col(x, i) = x.slice(axis: 1, start: i, length: 1)

  # p は音素の行数、t はフレームの行数
  def graph(p, t)
    Torobi.graph do |g|
      one = { "type" => "zeros" }
      par = ->(name, shape) { g.param(name.to_s, shape, init: one) }
      inp = ->(name, *shape) { g.input(name, shape) }
      idx = ->(name, *shape) { g.input(name, shape, dtype: :i32) }

      # 丸めた値 = 元の値 + 端数。端数は毎回 Ruby が計算して渡す (DSL に round が無いため)
      bits = nil
      c1 = g.sum(inp.(:c1, 1))
      c2 = g.sum(inp.(:c2, 1))
      extra = nil
      p0 = least(most(par.(:log_p0, [1, 1]).sigmoid, 0.05), 0.95)
      beta = least(most(softplus(par.(:log_beta, [1, 1])), 0.15), 2.65)
      z = (beta * -1.0).exp * 2.0 * (1.0 - (beta * -15.0).exp) / (1.0 - (beta * -1.0).exp)
      w = M.to_h do |m|
        raw = par.(m.name, m.shape) * inp.(:"#{m.name}_mask", *m.shape)
        s = (par.(:"#{m.name}_s", m.scale_shape) + inp.(:"#{m.name}_ds", *m.scale_shape)).exp
        a = (raw / s).abs
        near = p0 * (least(a, 4.0).square * -8.0).exp
        far = (1.0 - p0) * (beta * least(most(a, 0.5), 25.0) * -1.0).exp / z
        b = g.sum(most(near + far, 1e-12).log) * (-m.rate / Math.log(2)) * c1 + g.sum(a) * m.rate * c2
        o = g.sum((a - 13.0).relu.square)
        bits = bits ? bits + b : b
        extra = extra ? extra + o : o
        [m.name, raw + inp.(:"#{m.name}_r", *m.shape) * s]
      end
      small = K2FN::TABLES.zip([[1, 36], [16, 3], [16, 2]]).to_h { |n, s| [n, par.(n, s) + inp.(:"#{n}_r", *s)] }

      gb = g.matmul(w[:gb_u], w[:gb_v])
      stack = lambda do |h, mask, side, k, loops, at, dw, w1, w2|
        loops.times do |l|
          r = (norm(g, h) * (row(gb, at + l) + 1.0) + row(gb, 12 + at + l)) * mask
          near = g.emit("take", inputs: [r, side[l % 3]])                       # [行, k, D]
          c = g.sum(near * dw.transpose(axes: [1, 0]), axes: [1])
          h += g.matmul(g.matmul(c, w1).relu, w2)
        end
        norm(g, h)
      end
      x = inp.(:x, p, 40)
      pros = x.slice(axis: 1, start: 24, length: 16)
      pm = inp.(:pm, p, 1)
      fm = inp.(:fm, t, 1)
      es = Array.new(3) { idx.(:"enc#{_1}", p, 5) }
      ds = Array.new(3) { idx.(:"dec#{_1}", t, 7) }
      h = stack.(norm(g, g.matmul(x, w[:in_proj])), pm, es, 5, 4, 0, w[:enc_dw], w[:enc_w1], w[:enc_w2])
      dur = g.matmul(h, w[:dur_w]) + g.matmul(pros, small[:dur_lin]) + par.(:dur_b, [1, 2])
      length = col(dur, 0) + g.matmul(inp.(:base, p, 36), w[:base_dur])
      on = col(dur, 1)

      ix = idx.(:ix, t)
      xp = inp.(:xp, t, 4)
      hd = stack.(norm(g, g.emit("take", inputs: [h, ix]) + g.matmul(xp, w[:pos])), fm, ds, 7, 8, 4, w[:dec_dw], w[:dec_w1], w[:dec_w2])
      q = g.emit("take", inputs: [g.matmul(pros, small[:f0_lin]) + g.matmul(h, w[:f0_h]), ix])
      a = col(xp, 0)
      b = col(xp, 1)
      macro = (b * b * col(q, 0) + a * b * col(q, 1) * 2.0 + a * a * col(q, 2)) * fm
      tau = least(most(softplus(par.(:tau, [2, 1])), 0.15), 5.0)
      kernel = (inp.(:far, 11, 1) * -1.0 / g.matmul(inp.(:side, 11, 2), tau)).exp
      kernel /= g.sum(kernel)
      f0 = g.sum(g.emit("take", inputs: [macro, idx.(:blur, t, 11)]) * kernel, axes: [1]) + g.matmul(hd, w[:f0_d]) + par.(:f0_b, [1, 1])
      zv = g.matmul(hd, w[:out_v]) * inp.(:sv, 1, 24) + small[:mean].slice(axis: 1, start: 0, length: 24)
      zn = g.matmul(hd, w[:out_n]) * inp.(:sn, 1, 12) + small[:mean].slice(axis: 1, start: 24, length: 12)

      # 損失。重み (w_*) は合計が1になるよう Ruby で用意してある
      bh = inp.(:bh, 24, 64)
      bn = inp.(:bn, 12, 32)
      rms = ->(e) { (g.mean(e.square, axes: [-1], keepdims: true) + 1e-5).sqrt }
      sum = ->(e, *names) { names.map { |n, c| g.sum(e * inp.(n, *e.shape)) * c }.inject(:+) }
      ev = g.matmul(zv - inp.(:zv, t, 24), bh)
      en = g.matmul(zn - inp.(:zn, t, 12), bn)
      df = f0 - inp.(:f0, t, 1)
      back = ->(e, i) { e - g.emit("take", inputs: [e, i]) }
      lag1 = idx.(:lag1, t)
      loss = sum.(rms.(ev), [:wv, 1.0]) + sum.(rms.(en), [:wn, 1.0]) + sum.(rms.(back.(ev, lag1)), [:w_flux, 0.6])
      loss += sum.(df.abs, [:wf, 20.0]) + sum.(df.square, [:wf2, 18.0]) + sum.(back.(df, lag1).abs, [:w_lag1, 10.0]) + sum.(back.(df, idx.(:lag4, t)).abs, [:w_lag4, 10.0])
      loss += sum.((length - inp.(:len, p, 1)).abs, [:w_len, 3.5]) + sum.(softplus(on) - on * inp.(:on, p, 1), [:w_on, 0.5])
      # 二段目から: 一段目の自分を手本にする (蒸留)
      mean = ->(e) { g.mean(e.square, axes: [-1], keepdims: true) }
      self_loss = sum.(mean.(h - inp.(:t_h, p, 22)), [:w_on2, 1.0]) + sum.(mean.(hd - inp.(:t_hd, t, 22)), [:w_all2, 1.8]) +
                  sum.(mean.(g.matmul(zv - inp.(:t_zv, t, 24), bh)), [:w_all3, 0.8]) + sum.(mean.(g.matmul(zn - inp.(:t_zn, t, 12), bn)), [:w_all4, 1.5])
      go = g.sum(inp.(:quant, 1))
      { h: h, hd: hd, zv: zv, zn: zn, f0: f0, length: length }.each { |n, v| g.output(n, v) }
      g.output(:loss, loss + go * (self_loss + extra * 0.08) + bits)
    end
  end
end
