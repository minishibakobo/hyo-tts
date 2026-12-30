# frozen_string_literal: true

# マイコン用の入り口 (nn.c と speak.c) が、player と 1 標本も違わない音を出すかを確かめる。gem は要らない。
# 使い方: ruby test/speak.rb
require "open3"
Encoding.default_external = "UTF-8"
Dir.chdir(File.expand_path("..", __dir__))
Dir.mkdir("build") unless Dir.exist?("build")
system("cc", "-O2", "-Wall", "-Wextra", "-o", "build/player", "examples/player.c", "-lm", exception: true)
texts = File.readlines("train/readings.tsv", chomp: true).map { _1.split("\t") }.select { _1[0] == "held" }.map { _1[1] }
ok = true
{ "voices/mio-nn.k2fn" => %w[-DWITH_NN src/nn.c], "voices/mio-hyo.hyo" => %w[src/speak.c] }.each do |voice, args|
  name = File.basename(voice, ".*")
  header = File.binread("voices/#{name}.h")
  system("sh", "src/rom.sh", voice, exception: true)
  ok &= same = File.binread("voices/#{name}.h") == header
  puts "voices/#{name}.h は #{voice} から作った物と#{same ? "同じ" : "違う"}"
  system("cc", "-O2", "-Wall", "-Wextra", "-o", "build/speak", "test/speak.c", *args, "-lm", exception: true)
  pcm, sizes, st = Open3.capture3("build/speak", "build/#{name}.rom", stdin_data: texts.map { "#{_1}\n" }.join, binmode: true)
  abort "speak が失敗した: #{sizes}" unless st.success?
  at = 0
  wrong = texts.zip(sizes.lines.map(&:to_i)).count do |t, n|
    wav, = Open3.capture2("build/player", voice, t, binmode: true)
    mine = n.positive? ? pcm.byteslice(at, n * 2) : ""
    at += n * 2 if n.positive?
    mine != wav.byteslice(44..).to_s
  end
  ok &= wrong.zero?
  puts "#{voice}: #{texts.size} 文、player と違う文 #{wrong}"
  # 使えない入力は、鳴らさずに負の番号で返す
  _, codes, = Open3.capture3("build/speak", "build/#{name}.rom", stdin_data: "漢字\n\n#{"ア'メ/" * 100}\nア'メ。\n")
  got = codes.lines.map(&:to_i)
  ok &= fine = got[0] == -2 && got[1] == -2 && got[2] == -3 && got[3].positive?
  puts "使えない読み、空、長すぎる文、そのあとの普通の文: #{got.join("、")} #{fine ? "よい" : "違う"}"
end
exit(ok)
