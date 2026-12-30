# frozen_string_literal: true
# hyo-tts の聴き比べと同じ4文を、教師、約 2 KB の声、.hyo の声で WAV にする。鳴らしはしない。
# 使い方 (repo の一番上で): ruby train/sounds.rb 出す場所 2KBの声.k2fn 声.hyo...
require "fileutils"
require "open3"
require "tmpdir"
require_relative "tiny/vocoder"
dir, small, *voices = ARGV
require_relative "lib/teacher"
require_relative "lib/phones"
FileUtils.mkdir_p(dir)
# 「おはようございます。今日はいい天気ですね。小さな表だけで話しています。写真を撮って、学校に傘を忘れました。」
# hyo-tts の見本と同じく、4文を短い休み (_) でつないで一度に読ませる
TEXT = "オハヨーゴザイマ'ス_キョ'ーワ/イ'イ/テ'ンキデスネ_チーサ'ナ/ヒョ'ーダケデ/ハナシテイマ'ス_シャシンオ/ト'ッテ_ガッコーニ/カサオ/ワスレマ'シタ。"

# いちばん大きい所を 0.7 にそろえて書く
def write(path, rate, x)
  x = x.to_a
  k = 0.7 * 32_767 / x.map(&:abs).max
  data = x.map { (_1 * k).round }.pack("s<*")
  File.binwrite(path, ["RIFF", 36 + data.bytesize, "WAVEfmt ", 16, 1, 1, rate, rate * 2, 2, 16, "data", data.bytesize].pack("a4Va8VvvVVvva4V") + data)
  puts "#{path}: #{(x.size / rate.to_f).round(1)} 秒"
end

q = Phones.encode(TEXT)
t = Teacher.new("build/models/kome-voice.bin")
write("#{dir}/teacher.wav", 24_000, Teacher.render(t.run(q.map { Phones::ID[_1[0]] }, q.map(&:last))[:o]))
v = TinyVoice::Awa.new(File.binread(small))
o = v.run(*TinyVoice::Kana.encode(TEXT))
write("#{dir}/#{File.basename(small, ".k2fn")}.wav", 24_000, TinyVoice::Vocoder.render(o[:f0], o[:zv], o[:zn], phase: v.phase.to_a))
Dir.mktmpdir do |tmp|
  player = "#{tmp}/player"
  system("cc", "-O2", "-o", player, "examples/player.c", exception: true)
  voices.each do |f|
    wav, err, st = Open3.capture3(player, f, TEXT, binmode: true)
    st.success? ? write("#{dir}/#{File.basename(f, ".hyo")}.wav", 16_000, wav[44..].unpack("s<*")) : abort("#{f}: #{err}")
  end
end
