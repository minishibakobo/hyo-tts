# frozen_string_literal: true

# 約 2 KB の声 (mio-tiny) が、awa-tts で鳴るかを確かめる。gem は要らない。
# 使い方: ruby test/mio-tiny.rb [awa-tts のプログラム=../awa-tts/awa-tts]   無ければ、鳴らす所は飛ばしてそう書く
require "open3"
require "tmpdir"
Encoding.default_external = "UTF-8"
Dir.chdir(File.expand_path("..", __dir__))
VOICE = "voices/mio-tiny.k2fn"
awa = ARGV[0] || "../awa-tts/awa-tts"
ok = true
check = ->(what, good) { puts "#{what}: #{good ? "よい" : "違う"}"; ok &&= good }

b = File.binread(VOICE)
check.("#{b.bytesize} バイト、2,048 以下で K2FN の形", b.bytesize <= 2048 && b.start_with?("K2FN\x01".b))

Dir.mktmpdir do |dir|
  # player には読めない形なので、鳴らさずに断る
  system("cc", "-O2", "-o", "#{dir}/player", "examples/player.c", exception: true)
  out, _, st = Open3.capture3("#{dir}/player", VOICE, "ア'メ。", binmode: true)
  check.("player は断る", !st.success? && out.empty?)

  next puts("awa-tts が #{awa} に無いので、鳴らす所は飛ばした") unless File.executable?(awa)
  ["キョ'ーワ/イ'イ/テ'ンキデスネ。", "ハ'イ_ソーデ'ス。", "イ'イデスカ？"].each do |text|
    _, _, st = Open3.capture3(awa, VOICE, text, "#{dir}/out.wav")
    pcm = st.success? ? File.binread("#{dir}/out.wav").byteslice(44..).unpack("s<*") : []
    loud = pcm.map(&:abs).max.to_i
    check.("#{text} #{(pcm.size / 24_000.0).round(1)} 秒、いちばん大きい所 #{loud}", pcm.size > 12_000 && loud > 3_000)
  end
end
exit(ok)
