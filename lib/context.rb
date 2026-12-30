# frozen_string_literal: true

require_relative "phones"

# 決定木が見る前後関係。音素の列から、句の切れ目 <sp> を除いた単位ごとに 17 個の整数を作る。player.c と同じ計算。
module Context
  SLOTS = 17
  PART = 17 # 音素の中の何番目の区間か。音色の木だけが使う 18 個目の欄
  PHONE_SLOTS = 5
  CAPS = [nil] * 5 + [3, 3, 3, 31, 31, 15, 15, 31, 31, 7, 15, 1]
  PAUSES = %w[<bos> <eos> _ ? !].freeze

  module_function

  # seq: [[音素, 段], ...]。返り値は [音素, 段, 元の位置, 17個の値]
  def units(seq)
    keep = seq.each_index.reject { seq[_1][0] == "<sp>" }
    n = keep.size
    sym = keep.map { seq[_1][0] }
    pit = keep.map { seq[_1][1] }
    pause = sym.map { PAUSES.include?(_1) }
    ask = sym.include?("?") ? 1 : 0
    from = Array.new(n, 0)
    to = Array.new(n, 0)
    pfrom = Array.new(n, 0)
    pto = Array.new(n, 0)
    fell = Array.new(n, 0)
    core = Array.new(n, 0)
    n.times do |i|
      next if i.zero?
      cut = pause[i] || pause[i - 1] || keep[i] - keep[i - 1] > 1
      from[i] = cut ? 0 : from[i - 1] + 1
      pfrom[i] = pause[i] || pause[i - 1] ? 0 : pfrom[i - 1] + 1
      down = pit[i - 1] == 3 && pit[i] != 3
      fell[i] = pause[i] ? 0 : fell[i - 1] + (down ? 1 : 0)
      core[i] = if cut then 0 elsif down then 1 elsif core[i - 1].positive? then core[i - 1] + 1 else 0 end
    end
    (n - 2).downto(0) do |i|
      to[i] = pause[i] || pause[i + 1] || keep[i + 1] - keep[i] > 1 ? 0 : to[i + 1] + 1
      pto[i] = pause[i] || pause[i + 1] ? 0 : pto[i + 1] + 1
    end
    at = ->(a, i) { a[i.clamp(0, n - 1)] }
    keep.each_index.map do |i|
      v = (-2..2).map { Phones::ID[at.(sym, i + _1)] } +
          [pit[i], at.(pit, i - 1), at.(pit, i + 1), i, n - 1 - i, from[i], to[i], pfrom[i], pto[i], fell[i], core[i], ask]
      [sym[i], pit[i], keep[i], v.each_with_index.map { |x, s| CAPS[s] ? [x, CAPS[s]].min : x }]
    end
  end

  # 音素の仲間分け。木の質問はこの集まりに入るかどうかで聞く
  CLASSES = begin
    pal = %w[y sh ch j ky gy hy by py my ny ry fy ty dy]
    {
      "休み" => %w[<bos> <eos> _ ? !], "文頭" => %w[<bos>], "文末" => %w[<eos>],
      "母音" => %w[a i u e o], "無声の母音" => %w[A I U E O], "母音すべて" => %w[a i u e o A I U E O],
      "a" => %w[a A], "i" => %w[i I], "u" => %w[u U], "e" => %w[e E], "o" => %w[o O],
      "前の母音" => %w[i e I E], "狭い母音" => %w[i u I U], "丸い母音" => %w[u o U O], "広い母音" => %w[a e o A E O],
      "無声子音" => %w[k s t h p f sh ch ts ky hy py fy ty kw cl], "無声の破裂" => %w[k t p ky py ty kw], "有声の破裂" => %w[g d b gy by dy gw v],
      "無声の摩擦" => %w[s sh h hy f fy], "破擦" => %w[ch ts], "有声の摩擦と破擦" => %w[z j], "鼻音" => %w[m n my ny N], "はじき" => %w[r ry],
      "半母音" => %w[y w], "口蓋化" => pal, "唇" => %w[p b m f v w py by my fy], "歯茎" => %w[t d s z n r ts ty dy], "奥" => %w[k g kw gw],
      "ン" => %w[N], "ッ" => %w[cl], "k" => %w[k ky kw], "g" => %w[g gy gw], "s" => %w[s], "sh" => %w[sh], "z" => %w[z], "j" => %w[j], "t" => %w[t ty],
      "ts" => %w[ts], "ch" => %w[ch], "d" => %w[d dy], "n" => %w[n ny], "h" => %w[h], "hy" => %w[hy], "f" => %w[f fy], "b" => %w[b by v],
      "p" => %w[p py], "m" => %w[m my], "y" => %w[y], "w" => %w[w], "拗音" => %w[ky gy hy by py my ny ry fy ty dy], "問い" => %w[?]
    }.to_a.freeze
  end
  MASKS = CLASSES.map { |_, l| l.sum { 1 << Phones::ID.fetch(_1) } }.freeze
end
