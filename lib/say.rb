# frozen_string_literal: true

require "open3"
require_relative "phones"

# 声ファイルと読みを player に渡し、文ごとの標本 (16 kHz, -1..1) を返す
module Say
  PLAYER = File.expand_path("../player", __dir__)
  # player が無いか、C の元より古い時は作る
  sources = %w[player.c hyo.h kana.h tune.h unpack.h].map { File.expand_path("../#{_1}", __dir__) }
  unless File.exist?(PLAYER) && sources.all? { File.mtime(_1) <= File.mtime(PLAYER) }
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
