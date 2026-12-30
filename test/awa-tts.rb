# frozen_string_literal: true

# mio-nn の音が、形の元になった awa-tts の音と合うかを確かめる。gem は要らない。
# 使い方: ruby test/awa-tts.rb awa-tts のプログラム [文の数=20]
#   awa-tts は https://github.com/sizumita/awa-tts を make awa-tts CXX=clang++ で組む
require "open3"
require "tmpdir"
Encoding.default_external = "UTF-8"
Dir.chdir(File.expand_path("..", __dir__))
VOICE = "voices/mio-nn.k2fn"
awa = ARGV.fetch(0) { abort "awa-tts のプログラムの場所を渡してください" }
texts = File.readlines("train/readings.tsv", chomp: true).map { _1.split("\t") }.select { _1[0] == "held" }.map { _1[1] }.first((ARGV[1] || 20).to_i)
pcm = ->(wav) { wav.byteslice(44..).to_s.unpack("s<*") }
dot = ->(a, b) { a.each_index.sum { a[_1] * b[_1] } }

long, close = 0, []
Dir.mktmpdir do |dir|
  system("cc", "-O2", "-o", "#{dir}/player", "examples/player.c", "-lm", exception: true)
  texts.each do |t|
    system(awa, VOICE, t, "#{dir}/awa.wav", out: File::NULL, err: File::NULL, exception: true)
    a = pcm.(File.binread("#{dir}/awa.wav"))
    b = pcm.(Open3.capture2("#{dir}/player", VOICE, t, binmode: true)[0])
    next long += 1 if a.size != b.size
    close << dot.(a, b) / Math.sqrt(dot.(a, a) * dot.(b, b).to_f)
  end
end
# 同じ形の波なら 1。awa-tts は文ごとに大きさをそろえるので、大きさの違いは数えない
puts "#{texts.size} 文、長さが違う文 #{long}、波形の相関 いちばん低い文 #{close.min&.round(4)}、まん中 #{close.sort[close.size / 2]&.round(4)}"
exit(long.zero? && close.min > 0.97)
