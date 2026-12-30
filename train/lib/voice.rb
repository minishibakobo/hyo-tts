# frozen_string_literal: true

require_relative "tree"
require_relative "bands"

# 集めた値から決定木 3 本 (音色、長さ、高さ) と波形の表 2 つを作り、1 つの声ファイルに詰める。
class Voice
  F = Numo::SFloat
  D = Numo::DFloat
  W = Bands::CV + Bands::CN
  S = Phones::ID
  C = Context::CLASSES.each_with_index.to_h { |(n, _), i| [n, i] }

  phone_q = ->(slots, names = C.keys) { slots.flat_map { |s| names.map { [s, C.fetch(_1)] } } }
  upto = ->(slots, vals) { slots.flat_map { |s| vals.map { [s, _1] } } }
  FAR = [0, 1, 2, 3, 4, 5, 6, 8, 10, 13, 17, 22].freeze
  Q_TONE = phone_q.([0, 1, 2, 3, 4]) + upto.([5, 6, 7], [0, 1, 2]) + upto.([11, 12, 13], [0, 1, 2, 3, 5])
  Q_PART = upto.([Context::PART], (0...Bands::POINTS - 1).to_a)
  Q_TIME = phone_q.([0, 1, 2, 3, 4]) + upto.([5, 6, 7], [0, 1, 2]) + upto.([10, 11, 12, 13], [0, 1, 2, 3, 5, 8])
  Q_PITCH = phone_q.([1, 2, 3], %w[休み 母音 母音すべて 無声子音 有声の破裂 有声の摩擦と破擦 鼻音 はじき 半母音 ン ッ 狭い母音 広い母音]) +
            upto.([5, 6, 7], [0, 1, 2]) + upto.([8, 9, 10, 11, 12, 13], FAR) + upto.([14], [0, 1, 2, 3, 4]) + upto.([15], [0, 1, 2, 3, 4, 6, 9]) + upto.([16], [0])

  # rules: まとめ方 [[元の音, 次の音 or nil, 先の音, :pool or :swap], ...]。
  #   :pool は両方の値を合わせて平均する。:swap は、集める時に教師が先の音で読んでいればそのまま、元の音で読んだ値なら捨てる。
  # blind: { 音 => [見ない欄, ...] } その音について、前後を見て分けることを禁じる
  def self.train(path, rules: [], blind: {}, tone: 900, time: 300, pitch: 300, power: 1.0, first: nil, split: false)
    lines = Marshal.load(File.binread(path))
    lines = lines.first(first) if first
    ctx, live, y, dur, f0, drop = [], [], [], [], [], []
    lines.each do |us|
      ids = us.map { _1[0][2] }
      to = relabel(ids, rules)
      us.each_with_index do |(c, d, bin, pit), i|
        v = c.dup
        (-2..2).each { |k| v[k + 2] = to[(i + k).clamp(0, ids.size - 1)] }
        (blind[Phones::SYMS[v[2]]] || []).each { v[_1] = S["<unk>"] }
        ctx << v
        dur << d
        drop << (ids[i] != to[i] && rules.any? { |r| r[3] == :swap && S[r[0]] == ids[i] })
        next if d.zero?
        live << ctx.size - 1
        y << bin
        f0 << pit
      end
    end
    keep = drop.map { _1 ? 1e-6 : 1.0 }
    x = F.from_binary(y.join, [y.size, y[0].bytesize / 4])
    lw = F[*live.map { |i| dur[i]**power * keep[i] }]
    lctx = live.map { ctx[_1] }
    log = F[*dur.map { Math.log(1 + _1) }].reshape(dur.size, 1)
    fw = F[*f0.each_with_index.map { |f, i| lw[i] * (f[3] > 0.5 ? 1.0 : 0.02) }]
    fx = F[*f0.map { _1.first(3) }]
    # split なら、音素の中の区間も質問にして、区間ごとに別の葉へ分ける。前の音に引かれる始めの区間と、後の音に引かれる終わりの区間で、違う質問を使えるようになる
    tx, tw, tctx = x, lw, lctx
    if split
      k = x.shape[1] / W
      tx = x.reshape(x.shape[0] * k, W)
      tw = F[*lw.to_a.flat_map { [_1] * k }]
      tctx = lctx.flat_map { |c| (0...k).map { c + [_1] } }
    end
    jobs = { tone: -> { Tree.new(tx, tw, tctx, split ? Q_TONE + Q_PART : Q_TONE, max_leaves: tone) },
             time: -> { Tree.new(log, F[*keep], ctx, Q_TIME, max_leaves: time) },
             pitch: -> { Tree.new(fx, fw, lctx, Q_PITCH, max_leaves: pitch) } }
    got = jobs.map do |k, job|
      r, w = IO.pipe(binmode: true)
      fork { r.close; w.write(Marshal.dump(job.call)); w.close }
      w.close
      [k, Thread.new { r.read }]
    end.to_h { |k, t| [k, Marshal.load(t.value)] }
    Process.waitall
    new(got, rules, blind, split)
  end

  def self.relabel(ids, rules)
    ids.each_with_index.map do |s, i|
      r = rules.find { |from, nxt, _, _| S[from] == s && (nxt.nil? || S[nxt] == ids[i + 1]) }
      r ? S[r[2]] : s
    end
  end

  attr_reader :trees, :rules, :blind, :split

  def initialize(trees, rules, blind, split = false) = (@trees, @rules, @blind, @split = trees, rules, blind, split)

  # 値の列を木に通し、[木に渡す 17 個の値, 長さ, 音色の値, 高さの値] に直す
  def contexts(lines)
    lines.flat_map do |us|
      ids = us.map { _1[0][2] }
      to = Voice.relabel(ids, @rules)
      us.each_with_index.map do |(c, *rest), i|
        c = c.dup
        (-2..2).each { |k| c[k + 2] = to[(i + k).clamp(0, ids.size - 1)] }
        (@blind[Phones::SYMS[c[2]]] || []).each { |k| c[k] = S["<unk>"] }
        [c, *rest]
      end
    end
  end

  # 声ファイルを作る。tone/time/pitch は葉の数、voiced/hiss は波形の種類 (2 の累乗)、long/short は波形の片側の標本数、
  # keen を真にすると、標本の間に波形を置く時の直線の補間で弱まる高い音を、先に強めておく。
  # air は、声の無い子音の高い息を何 dB 強めるか。区間や葉の平均で弱まった分を戻す。lift は声の高さを半音で何個ずらすか、slow は長さを何倍にするか。
  # depth は波形 1 標本のビット数、loud は大きさのビット数 (5 なら 2 dB 刻み、4 なら 3 dB 刻み)。
  # thrift を上げると、詰めた時に短く書ける値 (直前と同じ番号や大きさ) を、音色の差が少ない範囲で選ぶ
  def pack(tone: 900, time: 200, pitch: 200, voiced: 128, hiss: 16, long: 48, short: 24, depth: 8, loud: 5, thrift: 0.0, keen: false, air: 0.0, lift: 0, slow: 1.0, wide: 1.0)
    @dry = keen
    leaves = @trees[:tone].leaves_at(tone)
    k = leaves[0].mean.size / W
    m = F[*leaves.map { _1.mean.to_a }].reshape(leaves.size * k, W)
    mass = F[*leaves.flat_map { [_1.mass] * k }]
    m = hissier(m, air) if air.positive?
    most = (1 << loud) - 1
    unit = Math.log(2) / (loud == 5 ? 3 : 2)
    voices = waves(m[true, 0...Bands::CV], Bands::DV, Bands::HZ_V, mass, voiced, long, Bands::FLOOR_V, depth, keen)
    hisses = waves(m[true, Bands::CV...W], Bands::DN, Bands::HZ_N, mass, hiss, short, Bands::FLOOR_N, depth)
    pb, ab = (voiced - 1).bit_length, (hiss - 1).bit_length
    mean = mass.mean
    top = nil
    pick = lambda do |v, t, list|
      center, loud_of = t[:centers], t[:loud]
      picks = Array.new(v.shape[0]) { |i| g = t[:on][i] && v[i, 0] / Math.sqrt(list) + loud_of[t[:label][i]]; [t[:label][i], g ? (most + (g - top) / unit).round.clamp(0, most) : 0] }
      return picks if thrift.zero?
      last = Array.new(k) { [0, 0] }
      picks.each_slice(k).with_index.flat_map do |now, i|
        now.each_with_index do |(q, g), j|
          next if g.zero?
          at = i * k + j
          ref = j.zero? ? last[0] : now[j - 1]
          near = ref[1].zero? ? 5.0 : nil
          want = v[at, 0] / Math.sqrt(list)
          w = Math.sqrt(mass[at] / mean) # まれな音ほど粗くなりすぎないよう、出る量の平方根で重みを付ける
          best = [q, ref[0], last[j][0]].uniq.flat_map do |c|
            d = ((v[at, 1..] - center[c, true])**2).sum
            exact = most + (want + loud_of[c] - top) / unit
            [exact.round, exact.floor, exact.ceil, ref[1]].uniq.filter_map do |h|
              next unless h.between?(1, most) && (h - exact).abs <= 2.5
              e = (h - exact) * unit
              bits = (c == ref[0] ? 1.0 : c == last[j][0] ? 2.5 : 2.5 + Math.log2(center.shape[0])) + (near || (h == ref[1] ? 1.0 : 2.0 + (h - ref[1]).abs))
              [w * (d + list * e * e) + thrift * bits, c, h]
            end
          end
          now[j] = best.min[1..] if best.any?
        end
        last = now.each_with_index.map { |x, j| x[1].zero? ? [last[j][0], 0] : x }
        now
      end
    end
    top = [[voices, 0], [hisses, Bands::CV]].map { |t, c| t[:on].each_index.select { t[:on][_1] }.map { |i| m[i, c] / Math.sqrt(t[:hz].size) + t[:loud][t[:label][i]] }.max }.max
    voiced_at = pick.(m[true, 0...Bands::CV], voices, Bands::NV)
    hissed_at = pick.(m[true, Bands::CV...W], hisses, Bands::NN)
    pv, av = voices[:waves], hisses[:waves]
    tones = leaves.each_index.to_h do |i|
      [leaves[i].object_id, (0...k).map { |j| (q, g), (r, h) = voiced_at[i * k + j], hissed_at[i * k + j]; bits(g.zero? ? 0 : q, pb) + bits(h.zero? ? 0 : r, ab) + bits(g, loud) + bits(h, loud) }.join]
    end
    sizes = { tone:, time:, pitch: }
    ends = @trees[:pitch].leaves_at(pitch)
    middle = ends.sum { _1.mass * _1.mean.mean } / ends.sum(&:mass)
    code = { tone: ->(n) { tones[n.object_id] },
             time: ->(n) { bits(((Math.exp(n.mean[0]) - 1) * slow * 256 / 24.0 / 4).round.clamp(0, 127), 7) },
             pitch: ->(n) { n.mean.to_a.map { |v| v = middle + (v - middle) * wide; bits((24 * (Math.log2(200 / 100.0) + v / Math.log(2)) + lift * 2).round.clamp(0, 63), 6) }.join } }
    @flat = {}.compare_by_identity
    sizes.each { |t, n| flatten(@trees[t].root, @trees[t], n, code[t]) }
    all = sizes.flat_map { |t, n| questions(t, n) }
    cls = all.uniq.sort.select { _1[0] < Context::PHONE_SLOTS }.map(&:last).uniq
    number = ->(q) { q[0] << 6 | arg(q, cls) } # 質問は [欄 5 ビット, 種類かしきい値 6 ビット]
    trees = sizes.map { |t, n| write(@trees[t].root, @trees[t], n, number, 11, code[t]) }
    head = ["HYO2", cls.size, @split ? 1 : 0, @rules.size, @blind.size, pv.size, av.size, long, short, (@split ? Bands::POINTS : k) | loud << 4, pb << 4 | ab, depth, *trees.map { (_1.size + 7) / 8 }].pack("a4C11v3")
    masks = cls.map { |c| [Context::MASKS[c]].pack("Q<")[0, 7] }.join
    rules = @rules.map { |f, n, t, _| [S[f], n ? S[n] : 255, S[t]].pack("C3") }.join
    blind = @blind.map { |p, s| [S[p], s.sum { 1 << _1 }].pack("CC") }.join
    bodies = trees.map { [_1].pack("B*") }
    tables = [pv, av].map { |t| [t.map { |w| w.map { |v| bits(v & (1 << depth) - 1, depth) }.join }.join].pack("B*") }
    @parts = { "見出し" => head.bytesize, "質問" => masks.bytesize, "まとめの規則" => rules.bytesize + blind.bytesize,
               "音色の木" => bodies[0].bytesize, "長さの木" => bodies[1].bytesize, "高さの木" => bodies[2].bytesize,
               "周期の波形" => tables[0].bytesize, "息の波形" => tables[1].bytesize }
    head + masks + rules + blind + bodies.join + tables.join
  end

  attr_reader :parts

  private

  def bits(v, n) = v.to_s(2).rjust(n, "0")

  def arg(q, cls) = q[0] < Context::PHONE_SLOTS ? cls.index(q[1]) : q[1]

  def questions(t, k)
    walk = ->(n) { @flat[n] ? [] : [n.question] + walk.(n.yes) + walk.(n.no) }
    walk.(@trees[t].root)
  end

  # 決めた値が同じになった葉どうしは、分ける質問ごと 1 つにまとめる
  def flatten(n, tree, k, leaf)
    return @flat[n] = leaf.(n) if tree.leaf?(n, k)
    a, b = flatten(n.yes, tree, k, leaf), flatten(n.no, tree, k, leaf)
    @flat[n] = a if a && a == b
  end

  # 前順のビット列。分かれ目は 0 と質問の番号、葉は 1 と中身。「いいえ」側へは「はい」側を読み飛ばして進むので、距離は要らない
  def write(n, tree, k, number, qb, leaf)
    return "1" + @flat[n] if @flat[n]
    "0" + bits(number.(n.question), qb) + write(n.yes, tree, k, number, qb, leaf) + write(n.no, tree, k, number, qb, leaf)
  end

  # 声の無い子音の息を、3 kHz から上で強め、6 kHz より上で air dB にする。声の強い葉は変えない
  def hissier(m, air)
    dull = F.cast(m[true, 0...Bands::CV].dot(Bands::DV).max(1).lt(Bands::FLOOR_V + 1.0)).reshape(m.shape[0], 1)
    up = F[*Bands::HZ_N.map { air * Math.log(10) / 20 * Math.log2(_1.clamp(3_000, 6_000) / 3_000.0) }].reshape(1, Bands::NN)
    F.hstack([m[true, 0...Bands::CV], m[true, Bands::CV...W] + (dull * up).dot(Bands::DN.transpose)])
  end

  # 葉の音色を、大きさを除いた形の近さで代表にまとめ、左右対称の短い波形 (片側) にする
  def waves(c, dct, hz, mass, count, len, floor, depth, keen = false)
    peak = c.dot(dct).max(1)
    use = (0...c.shape[0]).select { peak[_1] > floor + 1.0 }
    centers, label = cluster(c[use, 1..], mass[use] * (peak[use] - floor), [count, use.size].min)
    t = { on: Array.new(c.shape[0], false), label: Array.new(c.shape[0], 0), dct:, hz:, len:, depth: }
    use.each_with_index { |j, i| t[:on][j] = true; t[:label][j] = label[i] }
    t[:centers] = centers
    t[:loud] = []
    # 2 標本に分けて置くと、平均で 1 - (1 - cos) / 3 の力に弱まる。その逆を掛けておく
    tilt = F[*hz.map { |f| keen ? -0.5 * Math.log(1 - (1 - Math.cos(2 * Math::PI * f / Bands::SR)) / 3) : 0.0 }]
    t[:waves] = centers.shape[0].times.map do |i|
      r = response(F.hstack([F[0.0], centers[i, true]]).dot(t[:dct]).then { (_1 + tilt).to_a }, t[:hz], t[:len])
      top = r.map(&:abs).max
      t[:loud] << Math.log(top)
      r.map { (_1 / top * ((1 << t[:depth] - 1) - 1)).round }
    end
    t
  end

  def cluster(x, w, k)
    rng = Random.new(1)
    n = x.shape[0]
    pick = [w.max_index]
    near = ((x - x[pick[0], true])**2).sum(1)
    while pick.size < k
      p = (near * w).to_a
      r = rng.rand * p.sum
      i = p.index { (r -= _1) <= 0 } || n - 1
      pick << i
      near = Numo::SFloat.minimum(near, ((x - x[i, true])**2).sum(1))
    end
    c = x[pick, true].dup
    label = nil
    12.times do
      d = (c**2).sum(1).reshape(1, k) - x.dot(c.transpose) * 2
      label = d.min_index(1).to_a.each_with_index.map { |v, i| v - i * k }
      label.each_with_index.group_by(&:first).each { |l, g| ix = g.map(&:last); s = w[ix]; c[l, true] = (x[ix, true] * s.reshape(ix.size, 1)).sum(0) / s.sum }
    end
    [c, label]
  end

  N = 512
  COS = D.new(N / 2 + 1, 1).seq.dot(D.new(1, 256).seq) * (2 * Math::PI / N)

  # 対数振幅 -> 位相 0 の応答の片側 len 標本。端は窓で 0 に寄せる
  def response(log, hz, len)
    amp = (0..N / 2).map do |b|
      f = b * Bands::SR / N.to_f
      j = hz.bsearch_index { _1 >= f } || hz.size - 1
      next Math.exp(log[0]) * (f / hz[0])**2 if j.zero?
      a = ((f - hz[j - 1]) / (hz[j] - hz[j - 1])).clamp(0, 1)
      Math.exp(log[j - 1] * (1 - a) + log[j] * a)
    end
    r = (D[*amp.each_with_index.map { |a, b| b.zero? || b == N / 2 ? a : 2 * a }].dot(Numo::NMath.cos(COS[true, 0...len])) / N).to_a
    w = (0...len).map { |i| 0.5 + 0.5 * Math.cos(Math::PI * i / len) }
    r = r.each_with_index.map { |v, i| v * w[i] }
    return r unless @dry
    # 短く切ると、手本には無い 200 Hz より下の低い音が漏れる。左右を足した合計を 0 にして消す
    whole = ->(x) { 2 * x.sum - x[0] }
    off = whole.(r) / whole.(w)
    r.each_with_index.map { |v, i| v - off * w[i] }
  end
end
