# frozen_string_literal: true

# mrbgems/picoruby-miotts をパソコンの PicoRuby (mruby と mruby/c) に組み込み、player と同じ音が返るかを確かめる。gem は要らない。
# 使い方: ruby test/mrbgem.rb PicoRuby のフォルダー   (submodule まで取ってあるもの)
require "open3"
require "tempfile"
Encoding.default_external = "UTF-8"
Dir.chdir(File.expand_path("..", __dir__))
pico = File.expand_path(ARGV.fetch(0) { abort "PicoRuby のフォルダーを渡してください" }, ENV["PWD"])
TEXTS = File.readlines("train/readings.tsv", chomp: true).map { _1.split("\t") }.select { _1[0] == "held" }.map { _1[1] }.first(20)
VOICES = { "nn" => ["voices/mio-nn.k2fn", 24_000], "hyo" => ["voices/mio-hyo.hyo", 16_000] }.freeze
ok = true
say = ->(what, good) { puts "#{what}: #{good ? "よい" : "違う"}"; ok &&= good }
Dir.mkdir("build") unless Dir.exist?("build")
system("cc", "-O2", "-o", "build/player", "examples/player.c", "-lm", exception: true)

# vm と、入れる声の組ごとに 1 回ずつ組む
build = lambda do |vm, only|
  out = "build/picoruby-#{only || "both"}"
  env = { "MRUBY_CONFIG" => File.expand_path("test/picoruby/#{vm}.rb"), "MRUBY_BUILD_DIR" => File.expand_path(out),
          "MIOTTS_DEFINES" => { "nn" => "MIOTTS_WITHOUT_HYO", "hyo" => "MIOTTS_WITHOUT_NN" }[only] }
  log = "#{out}-#{vm}.log"
  system(env, "rake", "all", chdir: pico, out: File.expand_path(log), err: %i[child out]) || abort("#{vm} を組めなかった。くわしくは #{log}")
  Dir["#{out}/miotts-#{vm}/bin/{picoruby,femtoruby}"].fetch(0)
end
run = lambda do |bin, code|
  Tempfile.create(["miotts", ".rb"]) { |f| f.write("require 'miotts'\n#{code}"); f.flush; Open3.capture2e(bin, f.path)[0] }
end

%w[mruby mrubyc].each do |vm|
  bin = build.(vm, nil)
  VOICES.each do |name, (file, rate)|
    # 1 回に読む数を文ごとに変え、バイトの値を並べて受け取る
    out = run.(bin, "tts = MioTTS.new(:#{name})\nputs tts.rate\n#{TEXTS.inspect}.each_with_index do |t, i|\n  tts.say(t)\n  while s = tts.read([256, 77, 1000][i % 3])\n    puts s.bytes.join(' ')\n  end\n  puts '-'\nend\n")
    head, rest = out.split("\n", 2)
    mine = rest.to_s.split("-\n").map { _1.split.map(&:to_i).pack("C*") }
    right = TEXTS.map { Open3.capture2("build/player", file, _1, binmode: true)[0].byteslice(44..) }
    say.("#{vm} :#{name} #{TEXTS.size} 文、#{head} Hz、player と 1 バイトも違わない", head.to_i == rate && mine == right)
  end
  VOICES.each_key do |only|
    one = build.(vm, only)
    other = (VOICES.keys - [only])[0]
    out = run.(one, "p MioTTS.new.rate\nbegin\n  MioTTS.new(:#{other})\nrescue ArgumentError => e\n  puts e.message\nend\n")
    say.("#{vm} :#{only} だけを入れた時", out == "#{VOICES[only][1]}\nunknown voice\n")
  end
end

# mrbgem の中の試験を、PicoRuby の試験の道具で動かす
load "#{pico}/mrbgems/picoruby-picotest/mrblib/picotest.rb"
%w[mruby mrubyc].each do |vm|
  ENV["RUBY"] = File.expand_path(Dir["build/picoruby-both/miotts-#{vm}/bin/{picoruby,femtoruby}"].fetch(0))
  gem = File.expand_path("mrbgems/picoruby-miotts")
  errors = Picotest::Runner.new("#{gem}/test", tmpdir: "/tmp", require_name: "miotts", load_path: gem).run
  say.("#{vm} mrbgem の試験", errors.zero?)
end
exit(ok)
