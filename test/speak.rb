# frozen_string_literal: true

# マイコン用の入り口 (speak.c) が、player と 1 標本も違わない音を出すかを確かめる。gem は要らない。
# 使い方: ruby test/speak.rb [声ファイル ...]
require "open3"
Encoding.default_external = "UTF-8"
Dir.chdir(File.expand_path("..", __dir__))
voices = ARGV.empty? ? %w[m-mio-net-5297 h-mio-5k-wide i-tohoku-2k-low-off].map { "voices/#{_1}.hyo" } : ARGV
Dir.mkdir("build") unless Dir.exist?("build")
system("cc", "-O2", "-o", "build/player", "examples/player.c", exception: true)
system("cc", "-O2", "-Wall", "-Wextra", "-o", "build/speak", "test/speak.c", "src/speak.c", exception: true)
texts = File.readlines("train/readings.tsv", chomp: true).map { _1.split("\t") }.select { _1[0] == "held" }.map { _1[1] }
bad = 0
voices.each do |voice|
  system("sh", "src/rom.sh", voice, exception: true)
  pcm, sizes, st = Open3.capture3("build/speak", "build/#{File.basename(voice, ".hyo")}.rom", stdin_data: texts.map { "#{_1}\n" }.join, binmode: true)
  abort "speak が失敗した: #{sizes}" unless st.success?
  at = 0
  wrong = texts.zip(sizes.lines.map(&:to_i)).count do |t, n|
    wav, = Open3.capture2("build/player", voice, t, binmode: true)
    mine = n.positive? ? pcm.byteslice(at, n * 2) : ""
    at += n * 2 if n.positive?
    mine != wav.byteslice(44..).to_s
  end
  bad += wrong
  puts "#{voice}: #{texts.size} 文、player と違う文 #{wrong}"
end
# 使えない入力は、鳴らさずに負の番号で返す
long = "ア'メ/" * 100
_, codes, = Open3.capture3("build/speak", "build/#{File.basename(voices[0], ".hyo")}.rom", stdin_data: "漢字\n\n#{long}\nア'メ。\n")
got = codes.lines.map(&:to_i)
ok = got[0] == -2 && got[1] == -2 && got[2] == -3 && got[3].positive?
puts "使えない読み、空、長すぎる文、そのあとの普通の文: #{got.join("、")} #{ok ? "よい" : "違う"}"
exit(bad.zero? && ok)
