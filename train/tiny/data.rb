# frozen_string_literal: true
# 教師データを作る: kome-tts の声に、乱数で作った語と sentences.txt の語を読ませ、K2FN が学ぶ量に直して保存する。
# 使い方 (repo の一番上で): ruby train/tiny/data.rb [文の数=1200]  ->  build/tiny/train.safetensors, build/tiny/val.safetensors
require_relative "tinyvoice"
require "etc"
require "fileutils"
include TinyVoice

rng = Random.new(7)
teacher = Looped.new(File.binread("build/models/kome-voice.bin"))
pool = File.readlines(File.join(__dir__, "sentences.txt"), chomp: true, encoding: "UTF-8").flat_map { _1.delete("。？").split(%r{[/_]}) }.uniq
held, words = pool.partition.with_index { |_, i| i % 6 == 0 }
MORA = %w[ア イ ウ エ オ カ キ ク ケ コ サ シ ス セ ソ タ チ ツ テ ト ナ ニ ヌ ネ ノ ハ ヒ フ ヘ ホ マ ミ ム メ モ ヤ ユ ヨ ラ リ ル レ ロ ワ
          ガ ギ グ ゲ ゴ ザ ジ ズ ゼ ゾ ダ デ ド バ ビ ブ ベ ボ パ ピ プ ペ ポ キャ キュ キョ シャ シュ ショ チャ チュ チョ ニャ ニョ ヒャ ヒョ ミャ リャ リュ リョ ギャ ギョ ジャ ジュ ジョ ビャ ピョ].freeze
random_word = lambda do
  n = rng.rand(2..5)
  m = Array.new(n) { |i| i.positive? && i < n - 1 && rng.rand < 0.12 ? %w[ン ー ッ].sample(random: rng) : MORA.sample(random: rng) }
  a = rng.rand(0..n)
  m.insert(a, "'") if a.positive?
  m.join
end
tail = -> { rng.rand < 0.2 ? "？" : "。" }
make = lambda do |list, mix|
  Array.new(rng.rand(1..4)) { mix && rng.rand < 0.6 ? random_word.() : list.sample(random: rng) }.inject { |s, x| s + (rng.rand < 0.2 ? "_" : "/") + x } + tail.()
end

def inverse(m)
  n = m.shape[0]
  a = m.to_a.map.with_index { |r, i| r.map(&:to_f) + Array.new(n) { |j| i == j ? 1.0 : 0.0 } }
  n.times do |c|
    pv = (c...n).max_by { a[_1][c].abs }
    a[c], a[pv] = a[pv], a[c]
    q = a[c][c]
    a[c].map! { _1 / q }
    n.times { |r| next if r == c; f = a[r][c]; a[r] = a[r].zip(a[c]).map { |x, y| x - f * y } }
  end
  F[*a.map { _1[n..] }]
end
BH = Mel.dct(24, 64)
BN = Mel.dct(12, 32)
PH = BH.transpose.dot(inverse(BH.dot(BH.transpose)))
PN = BN.transpose.dot(inverse(BN.dot(BN.transpose)))

def save(path, tensors)
  at = 0
  head = tensors.to_h { |k, (type, shape, bin)| r = [at, at += bin.bytesize]; [k, { dtype: type, shape: shape, data_offsets: r }] }.to_json
  head = (head + " " * (-head.bytesize % 8)).b
  File.binwrite("#{path}.part", [head.bytesize].pack("Q<") + head + tensors.values.map { _1.last.b }.join)
  File.rename("#{path}.part", path)
end
f32 = ->(a) { ["F32", a.shape, a.to_binary] }
i32 = ->(a) { ["I32", [a.size], a.pack("l<*")] }

# 教師の計算は重いので、CPU の数だけ子プロセスに分ける
spoken = lambda do |texts|
  parts = texts.each_slice((texts.size / Etc.nprocessors.to_f).ceil)
  parts.map do |part|
    r, w = IO.pipe(binmode: true)
    fork do
      r.close
      w.write(Marshal.dump(part.map { |s| id, pit = Kana.encode(s); [id, pit, teacher.run(id, pit, voice: 1).slice(:dur, :raw, :f0, :voiced, :noise)] }))
      w.close
    end
    w.close
    Thread.new { r.read }
  end.flat_map { Marshal.load(_1.value) }.tap { Process.waitall }
end

build = lambda do |texts, path|
  ids, dur, poff, foff = [], [], [0], [0]
  x, raw, f0, zh, zn = [], [], [], [], []
  spoken.(texts).each do |id, pit, t|
    ids.concat(id)
    dur.concat(t[:dur])
    x << F.hstack([Features.articulation[id, true], Features.prosody(id, pit)])
    r = t[:raw].dup
    t[:dur].each_with_index { |n, i| r[i, 0] = Math.log(1 + n) }
    raw << r
    f0 << t[:f0]
    zh << t[:voiced].dot(PH)
    zn << t[:noise].dot(PN)
    poff << ids.size
    foff << foff[-1] + t[:f0].size
  end
  # 音素の長さを、36個の値の和で表す表
  m = F.zeros(SYMS.size, 36)
  36.times { |j| b = F.zeros(36); b[j] = 1; m[true, j] = Features.base_duration(b) }
  save(path, { "ids" => i32.(ids), "dur" => i32.(dur), "p_off" => i32.(poff), "f_off" => i32.(foff), "x" => f32.(F.vstack(x)), "raw" => f32.(F.vstack(raw)),
               "f0" => f32.(F.hstack(f0)), "zh" => f32.(F.vstack(zh)), "zn" => f32.(F.vstack(zn)), "m" => f32.(m), "bh" => f32.(BH), "bn" => f32.(BN) })
  puts "#{path}: #{texts.size} 文, 音素 #{ids.size}, フレーム #{foff[-1]} (#{(foff[-1] * 256 / 24_000.0 / 60).round(1)} 分)"
end

FileUtils.mkdir_p("build/tiny")
n = (ARGV[0] || 1200).to_i
build.(Array.new(n) { make.(words, true) }, "build/tiny/train.safetensors")
val = Array.new(48) { make.(held, false) }
File.write("build/tiny/val.txt", val.join("\n") + "\n")
build.(val, "build/tiny/val.safetensors")
