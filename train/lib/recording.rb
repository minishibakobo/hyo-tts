# frozen_string_literal: true

require "etc"
require "open3"
require "tmpdir"
require_relative "cut"

# 録音 (16 kHz の標本) を WORLD で分け、音素の境目で切る。教師の声の代わりに、人の録音や合成用の声の音を使うための入り口
module Recording
  include Bands
  F = Numo::SFloat
  HOP = 256 / 24.0 # 1 フレームのミリ秒。player.c と同じ刻み
  TOOLS = File.expand_path("../../build/tools", __dir__)

  module_function

  # -R は、sox が最後の丸めに足す小さな雑音を毎回同じにする。付けないと、同じ録音から作り直すたびに声ファイルが少し変わる
  def samples(path) = IO.popen(["sox", "-R", path, "-t", "raw", "-r", "16000", "-b", "16", "-e", "signed", "-c", "1", "-"], "rb", err: File::NULL, &:read)

  # [高さ, 声の有無, 周期成分, 息] を返す。式は、教師の「パルス 1 つ、雑音の粒 1 つあたりの大きさ」に WORLD のパワーを直すもの
  def analyze(pcm, low, high)
    out, = Open3.capture2("#{TOOLS}/analyze", HZ_V.join(","), HZ_N.join(","), low.to_s, high.to_s, HOP.to_s, stdin_data: pcm, binmode: true)
    o = F.from_binary(out, [out.bytesize / 4 / (2 + NV + NN), 2 + NV + NN])
    hz = Numo::NMath.exp(o[true, 0]) * 200
    v = o[true, 2...(2 + NV)] + 0.5 * Math.log(0.47 * 24_000 / 8_000) + Math.log(SR / 2 * Math.sqrt(2 / (0.47 * 24_000))) - Numo::NMath.log(hz).reshape(hz.size, 1) * 0.5
    n = o[true, (2 + NV)..] + 0.5 * Math.log(12_000 / 8_000.0) + 0.5 * Math.log(HISS * 8_000 / 12_000.0)
    v[o[true, 1].eq(0).where, true] = FLOOR_V
    [o[true, 0], o[true, 1], v, n]
  end

  # 秒の境目 [[音素の番号, 終わり], ...] をフレーム数に直す。前後の無音は 10 フレームまで残す。返り値 [フレーム数の列, 最初のフレーム]
  def frames(ends, count)
    at = ends.map { (_1 * 1000 / HOP).round.clamp(0, count) }
    dur = at.each_with_index.map { |e, i| e - (i.zero? ? 0 : at[i - 1]) }
    skip = [dur[0] - 10, 0].max
    dur[0] -= skip
    dur[-1], dur[-2] = [dur[-1], 10].min, [dur[-2], 20].min
    [dur, skip]
  end

  # 音素の長さの合計が録音の長さと少し違っても使えるよう、足りない所は最後のフレームを繰り返して、使う範囲を取り出す
  def take(dur, skip, *all)
    ix = (skip...(skip + dur.sum)).map { [_1, all[0].shape[0] - 1].min }
    all.map { _1.ndim == 1 ? _1[ix] : _1[ix, true] }
  end

  # 母音の周期成分の山 (対数振幅) の平均。声の大きさの目安にする
  def level(units)
    vowels = "aiueo".chars.map { Phones::ID[_1] }
    all = units.select { _1[1].positive? && vowels.include?(_1[0][2]) && _1[3][3] > -1 }
    all.sum { _1[3][3] } / all.size
  end
end
