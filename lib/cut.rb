# frozen_string_literal: true

require_relative "context"
require_relative "bands"

# フレームごとの値を音素の境目で切り、音素 1 つを POINTS 個の区間の平均にまとめる。教師の声でも録音でも同じ形にする。
module Cut
  include Bands
  F = Numo::SFloat

  module_function

  # seq: [[音素, 段], ...]、dur: 音素ごとのフレーム数、v/n: 周期成分と息の対数振幅 (フレーム×点)、f0: log(Hz/200)。
  # power を真にすると、対数のままではなく大きさで平均する。録音では声のない所の周期成分が 0 に近く、対数の平均が下がりすぎるため
  def units(seq, dur, v, n, f0, power: false)
    v, n = v.clip(FLOOR_V, nil), n.clip(FLOOR_N, nil)
    at = dur.each_with_object([0]) { |d, a| a << a[-1] + d }
    us = Context.units(seq)
    live = us.select { dur[_1[2]].positive? }
    m = weights(live.map { [at[_1[2]], dur[_1[2]]] }, f0.size)
    mean = ->(x) { power ? Numo::NMath.log(m.dot(Numo::NMath.exp(x * 2))) * 0.5 : m.dot(x) }
    y = F.hstack([mean.(v).dot(DV.transpose), mean.(n).dot(DN.transpose)]).reshape(live.size, POINTS * (CV + CN))
    loud = v.max(1)
    i = -1
    us.map do |_, _, k, ctx|
      d = dur[k]
      next [ctx, 0, nil, nil] if d.zero?
      a = at[k]
      edge = ->(j) { (f0[[a + j - 1, 0].max] + f0[[a + j, f0.size - 1].min]) / 2 }
      [ctx, d, y[i += 1, true].to_binary, [edge.(0), f0[a + d / 2], edge.(d), loud[a...(a + d)].max]]
    end
  end

  # 音素の長さを分けた区間ごとに平均するための重み (音素×区間の行、フレームの列)
  def weights(spans, frames)
    m = F.zeros(spans.size * POINTS, frames)
    spans.each_with_index do |(from, n), i|
      POINTS.times do |s|
        a, b = n * s / POINTS.to_f, n * (s + 1) / POINTS.to_f
        (a.floor...b.ceil).each { |k| m[i * POINTS + s, from + k] = ([b, k + 1].min - [a, k].max) / (b - a) if from + k < frames }
      end
    end
    m
  end

  # 仕事を CPU の数だけの子プロセスに分ける
  def spread(list, np = Etc.nprocessors)
    return [] if list.empty?
    list.each_slice((list.size / np.to_f).ceil).map do |part|
      rd, wr = IO.pipe(binmode: true)
      fork { rd.close; wr.write(Marshal.dump(part.map { yield _1 })); wr.close; exit!(0) }
      wr.close
      Thread.new { rd.read }
    end.flat_map { Marshal.load(_1.value) }.tap { Process.waitall }
  end
end
