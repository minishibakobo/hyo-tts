# frozen_string_literal: true
# Torobi (Ruby) で awa-tts と同じ形の声を学習し、voice.k2fn に書き出す。Mac では MLX、Linux では Vulkan で計算する。
# 使い方 (repo の一番上で): data.rb のあと、ruby train/tiny/train.rb [回数=6000] [出力=voice.k2fn] [上限バイト=2048]
require_relative "net"
include TinyVoice
$stdout.sync = true
T = Torobi::TensorData
steps = (ARGV[0] || 6000).to_i
out = ARGV[1] || "voice.k2fn"
target = (ARGV[2] || 2048).to_i
rng = Random.new(42)
Numo::NArray.srand(42)
clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

def load(path)
  b = File.binread(path)
  n = b.unpack1("Q<")
  JSON.parse(b[8, n]).to_h do |k, v|
    s, e = v["data_offsets"]
    raw = b[8 + n + s, e - s]
    [k.to_sym, v["dtype"] == "I32" ? raw.unpack("l<*") : F.from_binary(raw, v["shape"])]
  end
end
f32 = ->(a) { a = F.cast(a); T.new(a.shape, a.to_binary) }
i32 = ->(a, *shape) { T.new(shape, a.pack("l<*"), dtype: :i32) }

ROWS = [448, 3328].freeze   # 1組に入れる音素とフレームの行数 (0行目は空き)
# 文をつなげて、行数のそろった組にする
def pack_batches(d, f32, i32)
  p, t = ROWS
  groups = [[]]
  np = nt = 1
  (d[:p_off].size - 1).times do |u|
    a = d[:p_off][u + 1] - d[:p_off][u]
    b = d[:f_off][u + 1] - d[:f_off][u]
    (groups << []; np = nt = 1) if np + a > p || nt + b > t
    groups[-1] << u
    np += a
    nt += b
  end
  groups.reject(&:empty?).map do |us|
    x = F.zeros(p, 40); base = F.zeros(p, 36); len = F.zeros(p, 1); on = F.zeros(p, 1); pm = F.zeros(p, 1); need = F.zeros(p, 1)
    xp = []; ix = [0]; ps = Array.new(p, -1); ts = Array.new(t, -1)
    zv = F.zeros(t, 24); zn = F.zeros(t, 12); f0 = F.zeros(t, 1); fm = F.zeros(t, 1); loud = F.zeros(t, 1); breath = F.zeros(t, 1)
    a = b = 1
    xp << [0.0] * 4
    us.each_with_index do |u, k|
      p0, p1 = d[:p_off][u, 2]
      t0, t1 = d[:f_off][u, 2]
      r = a...(a + p1 - p0)
      q = b...(b + t1 - t0)
      x[r, true] = d[:x][p0...p1, true]
      base[r, true] = d[:m][d[:ids][p0...p1], true]
      len[r, 0] = d[:raw][p0...p1, 0]
      on[r, 0] = 1 / (1 + Numo::SFloat::Math.exp(-d[:raw][p0...p1, 1]))
      pm[r, 0] = 1
      r.each { ps[_1] = k }
      q.each { ts[_1] = k }
      (p0...p1).each do |i|
        n = d[:dur][i]
        need[a + i - p0, 0] = 1 if n.positive?
        n.times { |c| e = (c + 0.5) / n; ix << a + i - p0; xp << [e, 1 - e, Math.log(1 + n) / 4, [c, n - 1 - c, 8].min / 8.0] }
      end
      zv[q, true] = d[:zh][t0...t1, true]; zn[q, true] = d[:zn][t0...t1, true]; f0[q, 0] = d[:f0][t0...t1]; fm[q, 0] = 1
      loud[q, 0] = F.cast(zv[q, 0] > zv[q, 0].max - 2.4)
      breath[q, 0] = F.cast(zn[q, 0] > zn[q, 0].max - 3.5)
      a += p1 - p0
      b += t1 - t0
    end
    # 同じ文の中なら隣の行、外なら空きの0行目を指す番号表
    near = ->(own, i, s) { own[i] >= 0 && i + s >= 0 && own[i + s] == own[i] ? i + s : 0 }
    side = ->(own, k, dil) { i32.(own.each_index.flat_map { |i| (0...k).map { |j| near.(own, i, (j - k / 2) * dil) } }, own.size, k) }
    has = ->(s) { F[*ts.each_index.map { |i| near.(ts, i, -s).positive? ? 1.0 : 0.0 }].reshape(t, 1) }
    share = ->(w) { w / [w.sum, 1].max }
    lag = ->(s) { ts.each_index.map { |i| near.(ts, i, -s) } }
    both = ->(w, s) { w * w[lag.(s), true] * has.(s) }
    ix += [0] * (t - ix.size)
    xp += [[0.0] * 4] * (t - xp.size)
    fixed = { x: x, base: base, pm: pm, fm: fm, xp: F[*xp], zv: zv, zn: zn, f0: f0, len: len, on: on,
              wv: share.(fm) * 1.5 + share.(loud) * 5.2, wn: share.(fm) * 1.8 + share.(breath) * 5.2 + share.(loud) * 1.6, w_flux: share.(fm * has.(1)),
              wf: share.(loud), wf2: share.(loud), w_lag1: share.(both.(loud, 1)), w_lag4: share.(both.(loud, 4)), w_len: share.(need), w_on: share.(pm),
              w_on2: share.(pm), w_all2: share.(fm), w_all3: share.(fm), w_all4: share.(fm) }.transform_values(&f32)
    3.times { |l| fixed[:"enc#{l}"] = side.(ps, 5, 1 << l); fixed[:"dec#{l}"] = side.(ts, 7, 1 << l) }
    fixed.merge!(ix: i32.(ix, t), blur: side.(ts, 11, 1), lag1: i32.(lag.(1), t), lag4: i32.(lag.(4), t))
    { in: fixed, zv: zv, zn: zn, f0: f0, len: len, loud: loud, breath: breath, need: need }
  end
end

t0 = clock.()
src = load("build/tiny/train.safetensors")
train = pack_batches(src, f32, i32)
val = pack_batches(load("build/tiny/val.safetensors"), f32, i32)
BH = src[:bh]
BN = src[:bn]
constant = { sv: F[(0...24).map { _1.zero? ? 3.0 : 1.5 / (1 + 0.25 * _1) }], sn: F[(0...12).map { _1.zero? ? 2.5 : 1.2 / (1 + 0.28 * _1) }], bh: BH, bn: BN,
             far: F[*(-5..5).map { [_1.abs] }], side: F[*(-5..5).map { _1 <= 0 ? [1, 0] : [0, 1] }] }.transform_values(&f32)
puts "組の準備 #{(clock.() - t0).round(1)} 秒: 学習 #{train.size} 組, 確認 #{val.size} 組"

M = K2FN::MATS
loudest = train.map { |b| [(b[:f0] * b[:loud]).sum, b[:loud].sum] }.transpose.map(&:sum)
lens = train.map { |b| [(b[:len] * b[:need]).sum, b[:need].sum] }.transpose.map(&:sum)
P = { dur_b: F[[lens[0] / lens[1], 0]], f0_b: F[[loudest[0] / loudest[1]]], tau: F[[1.8], [1.8]], mean: F.hstack([src[:zh].mean(0), src[:zn].mean(0)]).reshape(1, 36),
      f0_lin: F.zeros(16, 3), dur_lin: F.zeros(16, 2), log_p0: F[[-0.2]], log_beta: F[[0.6]] }
M.each do |m|
  w = P[m.name] = F.new(*m.shape).rand_norm * m.init
  P[:"#{m.name}_s"] = Numo::SFloat::Math.log(K2FN.widest(w, m.axis).clip(0.05, nil) / 8)
end
puts "重み #{M.sum { _1.shape.inject(:*) }} 個"

masks = nil
quant = false
lam = 3e-4
lam3 = 0.0
# 丸めの端数を、今の値から計算する
rest = lambda do |p|
  h = { quant: F[quant ? 1 : 0], c1: F[quant && !masks ? lam : 0], c2: F[masks ? lam3 : 0] }
  M.each do |m|
    k = :"#{m.name}_s"
    h[:"#{m.name}_mask"] = masks ? masks[m.name] : F.ones(*m.shape)
    next h.merge!("#{m.name}_r": F.zeros(*m.shape), "#{m.name}_ds": F.zeros(*m.scale_shape)) unless quant
    s = K2FN.snap(p[k])
    u = p[m.name] * h[:"#{m.name}_mask"] / Numo::SFloat::Math.exp(s)
    h[:"#{m.name}_r"] = u.round.clip(-15, 15) - u
    h[:"#{m.name}_ds"] = s - p[k]
  end
  K2FN::TABLES.each { |n| u = K2FN.unit8(p[n]); h[:"#{n}_r"] = quant ? (p[n] / u).round.clip(-127, 127) * u - p[n] : F.zeros(*p[n].shape) }
  h.transform_values(&f32)
end
blank = { t_h: F.zeros(ROWS[0], 22), t_hd: F.zeros(ROWS[1], 22), t_zv: F.zeros(ROWS[1], 24), t_zn: F.zeros(ROWS[1], 12) }.transform_values(&f32)
feed = ->(b, p) { b[:in].merge(constant, b[:self] || blank, rest.(p)) }

voice = Net.graph(*ROWS)
config = Torobi::GraphConfig.new(models: { v: voice }, objective: Torobi.objective(v: voice) { |g| g.output(:loss, g.from_model(:v, :loss) * 1.0) })
session = Torobi::Session.open(config, weights: { params: P.to_h { |k, v| ["v.#{k}", { shape: v.shape, data: v.to_a.flatten }] } },
                               optimizer: { kind: :adamw, lr: 1e-3, beta1: 0.9, beta2: 0.98, weight_decay: 0.0, clip: 1.5 }, seed: 1)
puts "計算の場所: #{Torobi::Native.build_info}"
pull = -> { P.each_key { |k| t = session.fetch("v.#{k}"); P[k] = F.from_binary(t.bytes, t.shape) } }
push = ->(p) { p.each { |k, v| session.put("v.#{k}", f32.(v)) } }
measure = lambda do |set, p|
  set.map do |b|
    o = session.forward(feed.(b, p), outputs: %w[v.zv v.zn v.f0 v.length]).to_h { |k, t| [k[2..].to_sym, F.from_binary(t.bytes, t.shape)] }
    db = ->(a, c, basis, w) { (Numo::SFloat::Math.sqrt(((a - c).dot(basis)**2).mean(1)).reshape(w.size, 1) * w).sum / w.sum * 8.686 }
    [db.(o[:zv], b[:zv], BH, b[:loud]), db.(o[:zn], b[:zn], BN, b[:breath]), ((o[:f0] - b[:f0]).abs * b[:loud]).sum / b[:loud].sum * 1200 / Math.log(2), ((o[:length] - b[:len]).abs * b[:need]).sum / b[:need].sum]
  end.transpose.map { _1.sum / _1.size }
end
report = ->(p) { format("有声 %.2f dB  息 %.2f dB  高さ %.0f セント  長さ %.3f", *measure.(val, p)) }

# 上限を少し超えていたら、0 に近い重みから 4 個ずつ消して収める。返り値は 0 の場所
fit = lambda do |p, m0|
  m1 = m0.transform_values(&:dup)
  weak = M.flat_map do |m|
    a = (p[m.name] * m1[m.name] / Numo::SFloat::Math.exp(K2FN.snap(p[:"#{m.name}_s"]))).abs.to_a.flatten
    a.each_index.select { a[_1] >= 0.5 }.map { [a[_1], m.name, _1] }
  end.sort_by(&:first)
  weak.shift(4).each { |_, n, i| m1[n][i] = 0 } while K2FN.size(p, m1) > target
  m1
end
# 大きさを抑える罰は、強くなったり弱くなったりを最後まで繰り返す。GPU の計算は毎回わずかに違うので、
# どの波の所で終わるかも毎回変わる。悪い所で終わらないよう、終わりの 2 割で何度か候補を取り、
# 学習用の文でいちばん良い物を残す (確認用の文は、選ぶのには使わない)
best = nil
keep = lambda do |p|
  whole = masks
  masks = fit.(p, whole)
  push.(p)
  v = measure.(train.first(8), p)
  score = v[0] / 5 + v[1] / 5 + v[2] / 120 + v[3] / 0.1
  best = [score, p, masks] if best.nil? || score < best[0]
  masks = whole
  push.(P)
  score
end

s1 = (steps * 0.24).to_i
s2 = (steps * 0.54).to_i
every = [10, steps / 250].max
peak = 4.5e-3
ema = nil
t0 = clock.()
puts "0 | #{report.(P)}"
order = []
(1..steps).each do |st|
  order = train.shuffle(random: rng) if order.empty?
  i = st - 1
  lr = if i < s1 then peak * [1, (i + 1) / 300.0].min * (0.7 + 0.3 * Math.cos(Math::PI * i / s1))
       elsif i < s2 then peak * 0.38
       else peak * 0.3 * (0.5 + 0.5 * Math.cos(Math::PI * (i - s2) / (steps - s2))) + 2e-5
       end
  session.adjust(lr: lr)
  session.step!(feed.(order.shift, P))
  if quant || st >= s1
    pull.()
    k = [0.9985, st / (st + 100.0)].min
    ema = ema ? ema.to_h { |n, v| [n, v * k + P[n] * (1 - k)] } : P.dup
  end
  if st == s1                       # 二段目へ: 今の出力を手本に取り、丸めと圧縮を始める
    puts "#{st} 自由に学習 (#{(clock.() - t0).round} 秒) | #{report.(P)}"
    train.each { |b| o = session.forward(feed.(b, P), outputs: %w[v.h v.hd v.zv v.zn]); b[:self] = o.transform_keys { :"t_#{_1[2..]}" } }
    M.each { |m| P[:"#{m.name}_s"] = Numo::SFloat::Math.log(K2FN.widest(P[m.name], m.axis).clip(0.02, nil) / 10) }
    push.(P)
    ema = P.dup
    quant = true
  elsif st > s1 && st < s2 && (st % every).zero?   # 大きさを見て、圧縮の強さを変える
    now = K2FN.size(ema)
    goal = target - 36 + (1 - [1, (st - s1) / ((s2 - s1) * 0.72)].min) * 380
    if now > goal + 6 then lam = [0.08, lam * (1.05 + 0.0006 * (now - goal))].min
    elsif now < goal - 10 then lam = [1e-5, lam * 0.94].max
    end
  elsif st == s2                    # 三段目へ: 0 になった場所を固定して、残りを整える
    P.replace(ema)
    M.each { |m| P[:"#{m.name}_s"] += 0.025 } while K2FN.size(P) > target - 22
    masks = M.to_h { |m| [m.name, F.cast(K2FN.codes(P[m.name], P[:"#{m.name}_s"]).ne(0))] }
    M.each { |m| k = :"#{m.name}_s"; need = Numo::SFloat::Math.log(K2FN.widest(P[m.name] * masks[m.name], m.axis).clip(0.015, nil) / 11.5); P[k] = F.maximum(P[k], need) }
    push.(P)
    ema = P.dup
    puts "#{st} 圧縮 (#{(clock.() - t0).round} 秒) | #{report.(P)} | #{K2FN.size(P, masks)} B"
  elsif st > s2 && (st % every).zero?
    now = K2FN.size(ema, masks)
    lam3 = if now > target - 8 then [4e-5, lam3 * 1.4].max elsif now <= target - 18 then 0.0 else lam3 end
  end
  if st > steps * 0.8 && (st % [1, steps / 50].max).zero?
    x = keep.(ema)
    puts format("%d 候補 %.3f%s", st, x, best[0] == x ? " いちばん良い" : "")
  end
  puts "#{st} (#{(clock.() - t0).round} 秒) | 損失 #{session.loss.round(2)}#{" | #{K2FN.size(ema, masks)} B" if quant}" if (st % [1, steps / 10].max).zero?
end
_, ema, masks = best
push.(ema)
bin = K2FN.dump(ema, masks)
File.binwrite(out, bin)
puts "#{out} に #{bin.bytesize} B を書きました (#{(clock.() - t0).round} 秒) | #{report.(ema)}"
session.close
