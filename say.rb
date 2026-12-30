# frozen_string_literal: true

# 読みを声にする。使い方: ruby say.rb voices/2k-tohoku.hyo "キョ'ーワ/イ'イ/テ'ンキデスネ。" out.wav
# 読みは片仮名で、' が下がり目、/ が句の切れ目、_ が休み、最後が 。 か ？
require_relative "lib/say"
require_relative "lib/wav"

voice, text, out = ARGV
abort File.readlines(__FILE__, encoding: "UTF-8")[2..3].join unless voice && text
Wav.write(out || "out.wav", Say.speak(voice, [text])[0], 16_000)
