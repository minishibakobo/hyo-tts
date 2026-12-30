# frozen_string_literal: true

# 音のまとめ方。各行は [元の音, 次の音 (nil はいつでも), 先の音, 作り方]。
#   :pool  元の音と先の音の値を合わせて 1 つの音にする。前後の音への質問で、また分かれることはできる
#   :swap  先の音で代わりに鳴らす。値は、教師に先の音で読ませて集める (collect.rb)
module Merges
  # 日本語で、置き換えても別の語にならない組
  KUNREI = %w[i I].flat_map { |v| [["sh", v, "s", :pool], ["ch", v, "t", :pool], ["j", v, "z", :pool]] } +
           %w[u U].flat_map { |v| [["ts", v, "t", :pool], ["f", v, "h", :pool]] } + [["v", nil, "b", :swap]]
  VOICED = [["A", nil, "a", :swap], ["I", nil, "i", :swap], ["U", nil, "u", :swap], ["E", nil, "e", :swap], ["O", nil, "o", :swap]]
  NASAL = { "N" => [0, 1, 3, 4] } # ンは前後の音を見ない = m, n, ng などの違いを捨てる

  # 置き換えると別の語になる組。わざと壊す版
  VOICE = { "g" => "k", "z" => "s", "d" => "t", "b" => "p", "j" => "sh", "gy" => "ky", "by" => "py", "v" => "p", "dy" => "ty", "gw" => "kw" }.map { |a, b| [a, nil, b, :swap] }
  PALATAL = { "sh" => "s", "ch" => "t", "j" => "z", "ky" => "k", "gy" => "g", "hy" => "h", "by" => "b", "py" => "p", "my" => "m", "ny" => "n", "ry" => "r" }
            .flat_map { |a, b| %w[a u o].map { [a, _1, b, :swap] } }

  # ざ、ぜ、ぞ と だ、で、ど を同じ音にする。ず、じ は標準語で既に づ、ぢ と同じ
  KISHU = %w[a e o].map { ["z", _1, "d", :pool] }
  # 混ぜる元になる 2 つの読み方。教師に、同じ文を全部だ行で、全部ざ行で読ませる
  AS_D = %w[a e o].map { ["z", _1, "d", :swap] }
  AS_Z = %w[a e o].map { ["d", _1, "z", :swap] }

  SETS = {
    "base" => [[], {}],
    "kunrei" => [KUNREI, {}],
    "voiced" => [VOICED, {}],
    "nasal" => [[], NASAL],
    "same" => [KUNREI + VOICED, NASAL],
    "broken" => [VOICE.map { |a, n, b, m| [a, n, PALATAL.any? { |x,| x == a } ? b : b, m] } + PALATAL.reject { |a, *| VOICE.any? { |x,| x == a } }, {}],
    "kishu" => [KISHU, {}],
    "as-d" => [AS_D, {}],
    "as-z" => [AS_Z, {}]
  }.freeze
end
