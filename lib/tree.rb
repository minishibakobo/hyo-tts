# frozen_string_literal: true

require "numo/narray"
require_relative "context"

# 前後関係への質問で分けていく木。分けた後の (重み付きの) ばらつきが最も減る質問を選び、減りの大きい葉から順に分ける。
# HMM 音声合成の決定木 (Yoshimura et al. 1999) と同じ考え方。
class Tree
  D = Numo::DFloat
  Node = Struct.new(:idx, :mean, :mass, :count, :best, :question, :yes, :no, :rank)
  attr_reader :root, :log

  # x: N×次元、w: N、ctx: N 個の整数の列。questions: 使ってよい質問 [[欄, 種類 or しきい値], ...]
  def initialize(x, w, ctx, questions, max_leaves:, min_gain: 0.0, min_count: 6)
    @x, @w, @min = x, w, min_count
    @xw = x * w.reshape(w.size, 1)
    @slots = questions.group_by(&:first).transform_values { |qs| qs.map(&:last) }
    @col = @slots.keys.to_h { |s| [s, ctx.map { _1[s] }] }
    @root = node((0...w.size).to_a)
    @leaves = [@root]
    @log = []
    while @leaves.size < max_leaves
      n = @leaves.max_by { _1.best ? _1.best[0] : -1.0 }
      break if n.best.nil? || n.best[0] < min_gain
      split(n)
    end
    @leaves.each { _1.idx = nil }
    @x = @xw = @w = @col = @leaves = nil # 保存する時に要らないもの
  end

  # 最初の k-1 回の分け方だけを使った木の葉。1 回育てれば、どの大きさの木も取り出せる
  def leaf?(n, k) = n.question.nil? || n.rank > k - 1

  def leaves_at(k)
    out = []
    walk = ->(n) { leaf?(n, k) ? out << n : (walk.(n.yes); walk.(n.no)) }
    walk.(@root)
    out
  end

  # ばらつきの減りが gain より小さくなる所で止めた時の葉の数
  def size_for(gain) = (@log.index { _1 < gain } || @log.size) + 1

  def find(ctx, k)
    n = @root
    n = Tree.yes?(n.question, ctx) ? n.yes : n.no until leaf?(n, k)
    n
  end

  def self.yes?((slot, arg), ctx) = slot < Context::PHONE_SLOTS ? Context::MASKS[arg][ctx[slot]] == 1 : ctx[slot] <= arg

  private

  def node(idx)
    mass = @w[idx].sum
    sum = @xw[idx, true].sum(0)
    Node.new(idx, sum / [mass, 1e-9].max, mass, idx.size).tap { _1.best = search(_1, sum) if idx.size >= 2 * @min }
  end

  def split(n)
    n.question = n.best[1]
    n.rank = @log.size + 1
    @log << n.best[0]
    slot, arg = n.question
    c = @col[slot]
    a, b = n.idx.partition { |i| slot < Context::PHONE_SLOTS ? Context::MASKS[arg][c[i]] == 1 : c[i] <= arg }
    n.idx = nil
    n.yes, n.no = node(a), node(b)
    @leaves.delete(n)
    @leaves.push(n.yes, n.no)
  end

  def search(n, total)
    base = (total**2).sum / [n.mass, 1e-9].max
    best = nil
    @slots.each do |slot, args|
      c = @col[slot]
      groups = n.idx.group_by { c[_1] }
      next if groups.size < 2
      vals = groups.keys
      g = D.zeros(vals.size, @x.shape[1])
      m = D.zeros(vals.size)
      vals.each_with_index { |v, i| ix = groups[v]; g[i, true] = @xw[ix, true].sum(0); m[i] = @w[ix].sum }
      cnt = vals.map { groups[_1].size }
      picks = args.filter_map do |a|
        r = vals.map { |v| (slot < Context::PHONE_SLOTS ? Context::MASKS[a][v] == 1 : v <= a) ? 1.0 : 0.0 }
        k = r.each_index.sum { r[_1] > 0 ? cnt[_1] : 0 }
        [a, r] if k >= @min && n.count - k >= @min
      end
      next if picks.empty?
      sel = D[*picks.map(&:last)]
      ys = sel.dot(g)
      ym = sel.dot(m)
      ns = total - ys
      gain = (ys**2).sum(1) / (ym + 1e-9) + (ns**2).sum(1) / (n.mass - ym + 1e-9) - base
      i = gain.max_index
      best = [gain[i], [slot, picks[i][0]]] if best.nil? || gain[i] > best[0]
    end
    best
  end
end
