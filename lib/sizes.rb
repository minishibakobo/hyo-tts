# frozen_string_literal: true

# 声ファイルの大きさごとの設定。項目の意味は lib/voice.rb の pack
small = { time: 20, pitch: 20, voiced: 32, hiss: 8, depth: 7, loud: 5, long: 48, short: 16, thrift: 0.5 }
# 名前に clear が付くのは、抑揚とリズムの葉を増やし、弱まった高い音を戻した、聞き取りやすさ優先の版。
# 似た音をまとめずに育てた木 (名前-plain) を使う。まとめると、「です」「した」の声を出さない母音まで普通の母音になる
SPLITS = {
  "1k" => small.merge(tone: 200, voiced: 16, hiss: 4),
  "1.4k" => small.merge(tone: 300, voiced: 24),
  "2k" => small.merge(tone: 490),
  "3k" => small.merge(tone: 850, time: 40, pitch: 40),
  "5k" => small.merge(tone: 1500, time: 60, pitch: 60, voiced: 64, hiss: 16),
  "2k-clear" => small.merge(tone: 490, time: 80, pitch: 80, keen: true),
  "5k-clear" => small.merge(tone: 1300, time: 200, pitch: 250, voiced: 64, hiss: 16, keen: true, wide: 1.15)
}.freeze
# 声の無い子音の高い息を何 dB 強めるか。鳴らした音の 6 kHz より上が、教師より弱い分だけ足す (clear の版だけ)
AIR = { "tohoku" => 6.0, "part" => 3.0 }.freeze
WHOLES = {
  "x" => { tone: 1800, time: 150, pitch: 150, voiced: 128, hiss: 32, long: 64, short: 24, depth: 6, loud: 5 },
  "l" => { tone: 900, time: 80, pitch: 80, voiced: 64, hiss: 16, long: 32, short: 12, depth: 5, loud: 5 },
  "f" => { tone: 600, time: 50, pitch: 50, voiced: 64, hiss: 8, long: 24, short: 10, depth: 5, loud: 5 },
  "m" => { tone: 350, time: 50, pitch: 50, voiced: 32, hiss: 8, long: 24, short: 10, depth: 5, loud: 5 },
  "s" => { tone: 160, time: 40, pitch: 40, voiced: 32, hiss: 8, long: 24, short: 10, depth: 5, loud: 4 }
}.freeze

# 聴き比べに出した声の名前。声ファイルと samples/ の音声で同じ名前にする。ここに無い組は「大きさ-木の名前」のまま
NAMES = {
  "5k-clear-part" => "h-mio-5k-wide", "2k-clear-tohoku" => "i-tohoku-2k-low-off", "5k-clear-tohoku" => "j-tohoku-5k-wide"
}.freeze
