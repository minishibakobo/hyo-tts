# frozen_string_literal: true

# 教師の声を、表に縮めるまでの段階ごとに鳴らす。どの段で音が変わるかを、耳と measure.rb で比べるため。
# 使い方: ruby stages.rb 置き場 木の名前 葉の数 文の数 [段の名前...]      教師は kome-tts の mio
#         HTS=声.htsvoice を付けると、教師をその声にして、音は WORLD で分ける
# 段の名前は「+」でつないで重ねられる。例: average+tree
#   split    分けて組み直しただけ。周期成分と息を、フレームごと (10.7 ms) に 257 点の振幅で持ち、最小位相のフィルターで鳴らす
#   zero     位相を 0 に揃える (左右対称の波形)
#   short    波形を片側 48 標本で切る (player と同じ)
#   smooth   周波数の細かさを、メル間隔 40 点の DCT 20 個 (息は 24 点の 10 個) に減らす
#   average  音素を 4 区間に分けて平均し、間を直線でつなぐ
#   tree     区間の値を木の葉の平均に置き換える (smooth と average も含む)
#   time     長さも、木の葉の平均にする (葉の数は環境変数 TIME、無ければ 60)
#   pitch    高さも、木の葉の平均にする (PITCH、無ければ 60)
require "fileutils"
%w[teacher cut recording reading voice wav].each { require_relative "lib/#{_1}" }
include Bands
N1 = 512
BINS = (0..N1 / 2).map { _1 * 24_000.0 / N1 }.freeze
DENSE = BINS.map { _1.clamp(47, 7_950) }.freeze
FF, NM = Numo::SFloat, Numo::NMath
OUT, TREE, LEAVES, COUNT, *STAGES = ARGV
voice = Marshal.load(File.binread("trees/#{TREE}.trees"))
hts = ENV["HTS"]
teacher = hts ? nil : Teacher.new("models/kome-voice.bin")
rows = File.readlines("data/readings.tsv", chomp: true, encoding: "UTF-8").map { _1.split("\t") }
           .select { _1[0] == "held" && Phones.encode(_1[1]).size <= 150 }.shuffle(random: Random.new(5)).first(COUNT.to_i)
rows = ENV["TALK"].split("|").map { ["", *_1.split("=")] } if ENV["TALK"] # TALK=読み=文|読み=文 で、好きな文を鳴らす

# フレームごとの値 [音素の列, 長さ, log(Hz/200), 周期成分, 息]。振幅は、強さ 1 のパルス列と雑音に掛ける倍率の対数
MIO = lambda do |kana, _|
  seq = Phones.encode(kana)
  r = teacher.run(seq.map { Phones::ID[_1[0]] }, seq.map(&:last))
  v, n = Teacher.spectra(r[:o], DENSE, DENSE)
  [seq, r[:dur], r[:o][true, 0], v, n]
end
HTSV = lambda do |kana, text|
  Dir.mktmpdir do |d|
    seq = Phones.encode(kana)
    IO.popen(["open_jtalk", "-x", Reading::DIC, "-m", hts, "-ow", "#{d}/a.wav", "-ot", "#{d}/a.txt"], "w", err: File::NULL) { _1.write(text + "\n") }
    said = File.read("#{d}/a.txt", encoding: "UTF-8")[/\[Output label\]\n(.*?)(\n\n|\z)/m, 1].lines.map { |l| _, b, c = l.split; [c[/-(\w+)\+/, 1], b.to_i / 1e7] }
    k = -1
    ends = seq.map { |s, _| k += 1 unless %w[<sp> <eos>].include?(s); [k, 0].max }
    next nil unless k + 1 == said.size
    out, = Open3.capture2("tools/analyze", DENSE.join(","), DENSE.join(","), "100", "500", Recording::HOP.to_s, stdin_data: Recording.samples("#{d}/a.wav"), binmode: true)
    w = 2 + 2 * DENSE.size
    o = FF.from_binary(out, [out.bytesize / 4 / w, w])
    dur, skip = Recording.frames(ends.map { said[_1][1] }, o.shape[0])
    seq.each_index { |j| dur[j] = 1 if dur[j].zero? && !Phones::BREAKS.include?(seq[j][0]) }
    f0, on, v, n = Recording.take(dur, skip, o[true, 0], o[true, 1], o[true, 2...(2 + DENSE.size)], o[true, (2 + DENSE.size)..])
    v += 0.5 * Math.log(0.47 * 24_000 / 8_000)
    n += 0.5 * Math.log(12_000 / 8_000.0)
    v[on.eq(0).where, true] = -9.0
    [seq, dur, f0, v, n]
  end
end

# 周波数の点 from の値を、点 to に直線で引き直す行列
def bend(from, to)
  m = FF.zeros(from.size, to.size)
  to.each_with_index do |f, i|
    j = (from.bsearch_index { _1 >= f } || from.size - 1).clamp(1, from.size - 1)
    a = ((f - from[j - 1]) / (from[j] - from[j - 1])).clamp(0, 1)
    m[j - 1, i] = 1 - a
    m[j, i] = a
  end
  m
end
DOWN_V, DOWN_N, UP_V, UP_N = bend(BINS, HZ_V), bend(BINS, HZ_N), bend(HZ_V, DENSE), bend(HZ_N, DENSE)
IC = Teacher.basis(N1)[0]

# 対数振幅 -> ケプストラム。最小位相か、位相 0 か。len を渡すと、応答を窓で短く切った振幅に直してから
def cepstrum(log, zero:, len: nil)
  w = Numo::DFloat.ones(N1 / 2 + 1) * 2
  w[0] = w[-1] = 1
  if len
    r = (NM.exp(log) * w).dot(IC) / N1
    win = Numo::DFloat[*(0...N1).map { |i| k = [i, N1 - i].min; k < len ? 0.5 + 0.5 * Math.cos(Math::PI * k / len) : 0.0 }]
    log = NM.log((r * win).dot(IC[true, true].transpose).abs + 1e-6)
  end
  c = (Numo::DFloat.cast(log) * w).dot(IC) / N1
  return c if zero
  c[true, 1...N1 / 2] = c[true, 1...N1 / 2] * 2
  c[true, (N1 / 2 + 1)..] = 0
  c
end

def sound(f0, v, n, zero:, len:)
  t = v.shape[0]
  o = FF.zeros(t, 1)
  o[true, 0] = f0
  hz = f0.to_a.map { (200 * Math.exp(_1)).clamp(50, 1100) }
  c = 0.0
  pulse = Numo::DFloat[*Array.new(t * 256) do |i|
    k, r = i.divmod(256)
    q = hz[k] * (hz[[k + 1, t - 1].min] / hz[k])**(r / 256.0)
    c = (c + q / 24_000) % 1.0
    th = 2 * Math::PI * c
    h = [0.47 * 24_000 / q, 1.0].max
    m = h.floor
    d = 2 * Math.sin(th / 2)
    ((d.abs < 1e-6 ? m : Math.sin((m + 0.5) * th) / d - 0.5) + (h - m) * Math.cos((m + 1) * th)) * Math.sqrt(2 / h)
  end]
  two = (0...(2 * t + 3)).map { [_1, 2 * t - 1].min }
  mid = ->(x) { p, q = two.map { _1 / 2 }, two.map { [(_1 + 1) / 2, t - 1].min }; NM.log((NM.exp(x[p, true]) + NM.exp(x[q, true])) * 0.5) }
  Numo::NArray.srand(1)
  Wav.to_16k(Teacher.filter(pulse, cepstrum(mid.(v), zero:, len: len && len * 3 / 2), N1, 128) +
             Teacher.filter(Numo::DFloat.new(t * 256).rand_norm, cepstrum(mid.(n), zero: true, len: len && 24), N1, 128))
end

# 区間ごとの振幅 (対数) を、区間の中心から中心へ直線でつないでフレームに戻す。player.c と同じつなぎ方
def spread_out(parts, dur)
  spans, at = [], 0
  dur.each { |d| POINTS.times { |j| spans << at + d * (j + 0.5) / POINTS } if d.positive?; at += d }
  amp = NM.exp(parts)
  m = FF.zeros(at, spans.size)
  at.times do |f|
    x = f + 0.5
    j = spans.bsearch_index { _1 >= x }
    if j.nil? then m[f, -1] = 1 elsif j.zero? then m[f, 0] = 1
    else a = (x - spans[j - 1]) / (spans[j] - spans[j - 1]); m[f, j - 1] = 1 - a; m[f, j] = a end
  end
  NM.log(m.dot(amp) + 1e-6)
end

TIME, PITCH = %w[TIME PITCH].map { (ENV[_1] || 60).to_i }
STAGES.each { |s| FileUtils.mkdir_p("#{OUT}/#{s}") }
COEF = Bands::CV + Bands::CN
Cut.spread(rows.each_with_index.to_a) do |r, i|
  seq, dur, f0, v, n = (hts ? HTSV : MIO).(r[1], r[2])
  next warn("#{i} を飛ばす") unless seq
  low = ->(x, down, d, up, floor) { x.dot(down).clip(floor, nil).dot(d.transpose).dot(d).dot(up) }
  us = Context.units(seq)
  ids = us.map { _1[3][2] }
  to = Voice.relabel(ids, voice.rules)
  ctx = us.each_with_index.map { |u, j| c = u[3].dup; (-2..2).each { |k| c[k + 2] = to[(j + k).clamp(0, ids.size - 1)] }; (voice.blind[Phones::SYMS[c[2]]] || []).each { |k| c[k] = Phones::ID["<unk>"] }; c }
  STAGES.each do |s|
    on = s.split("+")
    a, b, d, p = v, n, dur, f0
    if on.include?("smooth") || on.include?("tree")
      a, b = low.(a, DOWN_V, DV, UP_V, FLOOR_V - 2.0), low.(b, DOWN_N, DN, UP_N, FLOOR_N - 0.8) # 下限は、集めた値の側の下限を倍率に直したもの
    end
    if on.include?("time")
      d = Array.new(seq.size, 0)
      us.each_with_index { |u, j| d[u[2]] = [(Math.exp(voice.trees[:time].find(ctx[j], TIME).mean[0]) - 1).round, 0].max }
      us.each { |u| d[u[2]] = 1 if d[u[2]].zero? && dur[u[2]].positive? }
      us.each { |u| d[u[2]] = 0 if dur[u[2]].zero? }
    end
    if on.include?("pitch")
      p = FF[*us.each_with_index.flat_map { |u, j| m = d[u[2]]; q = voice.trees[:pitch].find(ctx[j], PITCH).mean.to_a; (0...m).map { |f| x = (f + 0.5) / m * 2; x < 1 ? q[0] + (q[1] - q[0]) * x : q[1] + (q[2] - q[1]) * (x - 1) } }]
    end
    if on.include?("time") && !on.include?("pitch") # 高さは教師のものを、新しい長さに伸び縮みさせる
      at = dur.each_with_object([0]) { |x, l| l << l[-1] + x }
      p = FF[*d.each_with_index.flat_map { |m, j| (0...m).map { |f| f0[[at[j] + ((f + 0.5) * dur[j] / m).floor, f0.size - 1].min] } }]
    end
    if on.include?("tree")
      live = us.each_index.select { dur[us[_1][2]].positive? }
      leaf = FF[*live.flat_map { |j| (0...POINTS).map { |q| voice.trees[:tone].find(ctx[j] + [q], LEAVES.to_i).mean.to_a } }]
      hz = FF[*live.flat_map { |j| u = us[j]; at = d[0...u[2]].sum; (0...POINTS).map { |q| p[[at + (d[u[2]] * (q + 0.5) / POINTS).floor, p.size - 1].min] } }]
      # 葉の値は「パルス 1 つ、雑音の粒 1 つあたり」なので、強さ 1 の列に掛ける倍率へ戻す
      a = leaf[true, 0...CV].dot(DV).dot(UP_V) - Math.log(SR / 2 * Math.sqrt(2 / (0.47 * 24_000))) + (hz + Math.log(200)).reshape(hz.size, 1) * 0.5
      b = leaf[true, CV...COEF].dot(DN).dot(UP_N) - 0.5 * Math.log(HISS * 8_000 / 12_000.0)
      a, b = spread_out(a, d), spread_out(b, d)
    elsif on.include?("average")
      at = dur.each_with_object([0]) { |x, l| l << l[-1] + x }
      w = Cut.weights(us.select { dur[_1[2]].positive? }.map { [at[_1[2]], dur[_1[2]]] }, f0.size)
      mean = ->(x) { NM.log(w.dot(NM.exp(x * 2))) * 0.5 }
      a, b = spread_out(mean.(a), dur), spread_out(mean.(b), dur)
    end
    x = sound(p, a, b, zero: on.include?("zero"), len: on.include?("short") ? 48 : nil)
    Wav.write("#{OUT}/#{s}/#{i}.wav", x, 16_000)
  end
  nil
end
