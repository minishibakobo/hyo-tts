# frozen_string_literal: true

require "json"
require "open3"
require_relative "phones"

# 音声認識に音を聞かせ、正しい読みと音素で比べる。認識器は漢字かな文を返すので、
# 正しい文と同じ Open JTalk で読みに直し、書き方の違い (漢字かひらがなか) が誤りに数えられないようにする。
module Ears
  BIN = ENV.fetch("SHERPA_BIN", "sherpa-onnx-offline")
  MODEL = ENV.fetch("SHERPA_MODEL", "build/models/sherpa-onnx-zipformer-ja-reazonspeech-2024-08-01")
  DIC = ENV.fetch("OPENJTALK_DIC", "/var/lib/mecab/dic/open-jtalk/naist-jdic")
  HTS = ENV.fetch("OPENJTALK_VOICE", "/usr/share/hts-voice/nitech-jp-atr503-m001/nitech_jp_atr503_m001.htsvoice")

  module_function

  # 一度に渡すとメモリを使いすぎるので 20 本ずつ聞かせる
  def hear(wavs, threads: 1) = wavs.each_slice(20).flat_map { batch(_1, threads) }

  def batch(wavs, threads)
    m = MODEL
    out, err, st = Open3.capture3(BIN, "--tokens=#{m}/tokens.txt", "--encoder=#{m}/encoder-epoch-99-avg-1.int8.onnx",
                              "--decoder=#{m}/decoder-epoch-99-avg-1.onnx", "--joiner=#{m}/joiner-epoch-99-avg-1.int8.onnx",
                              "--num-threads=#{threads}", *wavs)
    raise err[-2000..] unless st.success?
    out.scan(/^\{.*"text".*\}$/).map { JSON.parse(_1)["text"] }.tap { raise out unless _1.size == wavs.size }
  end

  # 文の列 -> 音素の列。1回の起動で済むよう「。」でつなぎ、戻りも「。」で分ける
  def phones(texts, tmp)
    texts.flat_map do |t|
      t = t.gsub(/[。、，．？！?!\s]/, "")
      next [[]] if t.empty?
      IO.popen(["open_jtalk", "-x", DIC, "-m", HTS, "-r", "20", "-ot", tmp, "-ow", File::NULL], "w", err: File::NULL) { _1.write(t + "\n") }
      w = File.read(tmp, encoding: "UTF-8")[/\[Text analysis result\]\n(.*?)\n\n/m, 1].to_s.lines(chomp: true).map { |l| l.split(",")[9].to_s.delete("’'") }
      [Phones.moras(w.grep(/\A[ァ-ヴー]+\z/).join.sub(/\Aー+/, "")).flatten]
    end
  end

  # a (正しい列) の各音素が、b のどれに当たるか。[正しい音素, 聞こえた音素 or nil] の列
  def align(a, b)
    t = Array.new(a.size + 1) { |i| Array.new(b.size + 1) { |j| i.zero? ? j : (j.zero? ? i : 0) } }
    a.each_index { |i| b.each_index { |j| t[i + 1][j + 1] = [t[i][j] + (a[i] == b[j] ? 0 : 1), t[i][j + 1] + 1, t[i + 1][j] + 1].min } }
    i, j, out = a.size, b.size, []
    while i.positive?
      if j.positive? && t[i][j] == t[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1) then out << [a[i -= 1], b[j -= 1]]
      elsif t[i][j] == t[i - 1][j] + 1 then out << [a[i -= 1], nil]
      else j -= 1
      end
    end
    out.reverse
  end

  def distance(a, b)
    row = (0..b.size).to_a
    a.each_with_index do |x, i|
      diag, row[0] = row[0], i + 1
      b.each_with_index { |y, j| diag, row[j + 1] = row[j + 1], [row[j + 1] + 1, row[j] + 1, diag + (x == y ? 0 : 1)].min }
    end
    row[-1]
  end
end
