# frozen_string_literal: true

require "fileutils"
require "open3"
require_relative "../../train/lib/phones"

# 声ファイルと読みを player に渡し、文ごとの標本 (16 kHz, -1..1) を返す
module Say
  ROOT = File.expand_path("../..", __dir__)
  PLAYER = "#{ROOT}/build/player"
  # player が無いか、C の元より古い時は作る
  sources = %w[examples/player.c src/hyo.h src/kana.h src/tune.h src/unpack.h].map { "#{ROOT}/#{_1}" }
  unless File.exist?(PLAYER) && sources.all? { File.mtime(_1) <= File.mtime(PLAYER) }
    FileUtils.mkdir_p("#{ROOT}/build")
    system("cc", "-O2", "-o", PLAYER, sources[0], exception: true)
  end

  module_function

  def speak(voice, readings)
    input = readings.map { |r| Phones.encode(r).flat_map { |s, v| [Phones::ID[s], v] }.pack("C*") + "\xFF\xFF".b }.join
    out, err, st = Open3.capture3(PLAYER, voice, stdin_data: input, binmode: true)
    raise err unless st.success?
    x = out.unpack("s<*").map { _1 / 32_768.0 }
    err.lines.map(&:to_i).map { x.shift(_1) }
  end
end
