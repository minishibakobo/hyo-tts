# frozen_string_literal: true

# 声ファイルを、学習に使っていない文で測る。聞き取りは音声認識の音素の誤り率、教師との差は MCD。
# 使い方: ruby eval/measure.rb [-n 文の数=80] [-m MCDを測る文の数=16] [-s 雑音との差 dB] teacher 声ファイル...
#   -s を付けると、大勢の話し声に似た雑音を重ねて聞かせる。静かな所では差が出ない声どうしの、聞き取りやすさの余裕を比べるため
#   ほかの TTS は、-w で書き出した読みを 0.wav, 1.wav, ... に鳴らして置いたフォルダーを渡すと、同じ耳で測る (MCD は測らない)
require "digest"
require "fileutils"
require "optparse"
%w[teacher wav ears].each { require_relative "../train/lib/#{_1}" }
%w[say mcd].each { require_relative "lib/#{_1}" }

n, k, list, snr = 80, 16, nil, nil
OptionParser.new { |o| o.on("-n N", Integer) { n = _1 }; o.on("-m N", Integer) { k = _1 }; o.on("-w FILE") { list = _1 }; o.on("-s DB", Float) { snr = _1 } }.parse!
rows = File.readlines("train/readings.tsv", chomp: true, encoding: "UTF-8").map { _1.split("\t") }
           .select { _1[0] == "held" && Phones.encode(_1[1]).size <= 150 }.shuffle(random: Random.new(5)).first(n)
File.write(list, rows.map { _1[1] + "\n" }.join) if list
FileUtils.mkdir_p("build/cache")
keep = ->(key, &b) { f = "build/cache/#{Digest::MD5.hexdigest(key)}"; File.exist?(f) ? Marshal.load(File.binread(f)) : b.call.tap { |v| File.binwrite(f, Marshal.dump(v)) } }
# 外のプログラムを待つ仕事は 4 つの糸に、Ruby の計算は子プロセスに分ける
spread = ->(list, &b) { list.each_slice((list.size / 4.0).ceil).each_with_index.map { |p, w| Thread.new { p.map { b.(_1, w) } } }.flat_map(&:value) }
split = lambda do |list, &b|
  list.each_slice((list.size / 4.0).ceil).map { |p| r, w = IO.pipe(binmode: true); fork { r.close; w.write(Marshal.dump(p.map(&b))); w.close; exit!(0) }; w.close; Thread.new { r.read } }.flat_map { Marshal.load(_1.value) }.tap { Process.waitall }
end
right = spread.(rows) { |r, w| keep.("text #{r[2]}") { Ears.phones([r[2]], "build/cache/jt#{$$}-#{w}")[0] } }
teacher = Teacher.new("build/models/kome-voice.bin")
model = split.(rows) { |r| keep.("teacher #{r[1]}") { s = Phones.encode(r[1]); Wav.to_16k(Teacher.render(teacher.run(s.map { Phones::ID[_1[0]] }, s.map(&:last))[:o])) } }

# 教師の文を 480 本ずらして重ねた、話し声と同じ高さの配分の雑音。どの声にも同じ雑音を、声の出ている所の平均の大きさとの差が snr dB になるように足す
loud = ->(w) { f = w.each_slice(320).map { |s| s.sum { _1 * _1 } / s.size }; top = f.max; l = f.select { _1 > top * 0.0025 }; Math.sqrt(l.sum / l.size) }
babble = snr && keep.("babble") do
  rng, y = Random.new(3), Numo::DFloat.zeros(400_000)
  480.times { |i| w = Numo::DFloat[*model[i % model.size]]; at = rng.rand(y.size - w.size); y[at...(at + w.size)] += w * (rng.rand(2) * 2 - 1) / loud.(w.to_a) }
  z = y[60_000...340_000].to_a
  g = Math.sqrt(z.sum { _1 * _1 } / z.size)
  z.map { _1 / g }
end

ARGV.each do |path|
  folder = File.directory?(path)
  x = if path == "teacher" then model elsif folder then rows.each_index.map { Wav.read("#{path}/#{_1}.wav") } else Say.speak(path, rows.map { _1[1] }) end
  rate = folder ? Wav.rate("#{path}/0.wav") : 16_000
  if snr
    raise "-s は 16 kHz の音だけ。先に sox で直す" unless rate == 16_000
    x = x.each_with_index.map { |w, i| g = loud.(w) * 10**(-snr / 20); at = i * 1_237; ([0.0] * 12_000 + w + [0.0] * 6_000).each_with_index.map { |v, j| v + g * babble[(at + j) % babble.size] } }
  end
  heard = keep.("heard #{path == "teacher" ? path : folder ? Dir["#{path}/*.wav"].sum { File.size(_1) }.to_s + path : Digest::MD5.hexdigest(x.flatten.pack("e*"))} #{n}#{" snr#{snr}" if snr}") do
    dir = "build/cache/w#{$$}"
    FileUtils.mkdir_p(dir)
    wavs = x.each_with_index.map { |w, i| Wav.write(f = "#{dir}/#{i}.wav", (snr ? w : [0.0] * 12_000 + w + [0.0] * 6_000), folder ? Wav.rate("#{path}/#{i}.wav") : 16_000); f }
    Ears.hear(wavs, threads: (ENV["THREADS"] || 4).to_i).tap { FileUtils.rm_r(dir) }
  end
  got = spread.(heard) { |t, w| keep.("text #{t}") { Ears.phones([t], "build/cache/jt#{$$}-#{w}")[0] } }
  err = right.zip(got).map { |a, b| Ears.distance(a, b) }
  mcd = path == "teacher" || k.zero? || folder ? 0.0 : split.(x.first(k).zip(model)) { |a, b| Mcd.distance(b, a) }.sum / k
  per = 100.0 * err.sum / right.sum(&:size)
  rng = Random.new(1)
  boot = Array.new(400) { ix = Array.new(n) { rng.rand(rows.size) }; 100.0 * ix.sum { err[_1] } / ix.sum { right[_1].size } }.sort
  puts format("%-26s %6d B  誤り %5.2f%% (%.1f〜%.1f)  MCD %.2f dB", File.basename(path) + (snr ? " (#{snr.round} dB)" : ""), path == "teacher" ? File.size("build/models/kome-voice.bin") : folder ? 0 : File.size(path), per, boot[10], boot[389], mcd)
  # ざ、ぜ、ぞ と だ、で、ど の子音が、どちらに聞こえたか
  zd = right.zip(got).flat_map { |a, b| al = Ears.align(a, b); al.each_cons(2).filter_map { |now, nxt| now if %w[z d].include?(now[0]) && %w[a e o].include?(nxt[0]) } }
  puts "    " + %w[z d].map { |c| l = zd.select { _1[0] == c }; "#{c == "z" ? "ざ行" : "だ行"} #{l.size} 個: ざ行に #{l.count { _1[1] == "z" }}、だ行に #{l.count { _1[1] == "d" }}、ほか #{l.count { !%w[z d].include?(_1[1]) }}" }.join("  ")
  $stdout.flush
  rows.each_index.max_by(ENV["SHOW"].to_i) { err[_1] }.each { puts "    #{err[_1]} #{rows[_1][2]} | #{heard[_1]}" }
end
