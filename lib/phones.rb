# frozen_string_literal: true

# 片仮名の読みを、音素の番号と高さの段 (0 休み, 1 低, 2 高, 3 この後で下がる) に直す。
# 音素の並びと無声化の規則は chibi-tts (Apache-2.0) に合わせている。教師に同じ番号で渡すため。
module Phones
  SYMS = %w[<pad> <bos> <eos> <sp> <unk> _ ? ! a i u e o A I U E O k g s z t d n h b p m y r w f j v N cl
            sh ch ts ky gy hy by py my ny ry fy ty dy kw gw].freeze
  ID = SYMS.each_with_index.to_h.freeze
  BREAKS = %w[<bos> <eos> <sp> _ ? !].freeze

  KANA = {}
  { "アイウエオ" => "", "カキクケコ" => "k", "ガギグゲゴ" => "g", "サ-スセソ" => "s", "ザ-ズゼゾ" => "z", "タ--テト" => "t",
    "ダ--デド" => "d", "ナニヌネノ" => "n", "ハヒ-ヘホ" => "h", "バビブベボ" => "b", "パピプペポ" => "p", "マミムメモ" => "m",
    "ヤ-ユ-ヨ" => "y", "ラリルレロ" => "r", "ワ" => "w", "-シ" => "sh", "-ジヅ" => "j", "-チ" => "ch", "--ツ" => "ts", "--フ" => "f",
    "--ヴ" => "v" }.each do |row, c|
    row.each_char.with_index { |k, i| KANA[k] = [c, "aiueo"[i]].reject(&:empty?) unless k == "-" }
  end
  KANA.merge!("ン" => %w[N], "ッ" => %w[cl], "ヲ" => %w[o], "ヂ" => %w[j i], "ヅ" => %w[z u], "ヰ" => %w[i], "ヱ" => %w[e])
  { "キ" => "ky", "ギ" => "gy", "シ" => "sh", "ジ" => "j", "ヂ" => "j", "チ" => "ch", "ニ" => "ny", "ヒ" => "hy", "ビ" => "by", "ピ" => "py",
    "ミ" => "my", "リ" => "ry" }.each { |k, c| { "ャ" => "a", "ュ" => "u", "ョ" => "o", "ェ" => "e" }.each { |s, v| KANA[k + s] = [c, v] } }
  { "フ" => "f", "ヴ" => "v", "ツ" => "ts", "ウ" => "w", "ク" => "kw", "グ" => "gw" }.each { |k, c| { "ァ" => "a", "ィ" => "i", "ェ" => "e", "ォ" => "o" }.each { |s, v| KANA[k + s] = [c, v] } }
  KANA.merge!("ティ" => %w[t i], "ディ" => %w[d i], "トゥ" => %w[t u], "ドゥ" => %w[d u], "テュ" => %w[ty u], "デュ" => %w[dy u],
              "フュ" => %w[fy u], "スィ" => %w[s i], "ズィ" => %w[z i], "イェ" => %w[y e], "ウィ" => %w[w i])
  VOICELESS = %w[k s t h p f sh ch ts ky hy py fy ty kw].freeze
  FRICATIVE = %w[s sh h f hy fy].freeze

  module_function

  # 拍の列。長音は前の母音の繰り返し、「ンー」はンの繰り返し
  def moras(s)
    s.scan(/[^ァィゥェォャュョ][ァィゥェォャュョ]?/).each_with_object([]) do |k, out|
      if k == "ー" then out << (out[-1] == %w[N] ? %w[N] : [out.flatten.reverse.find { _1 =~ /\A[aiueo]\z/ } || raise("長音の前に母音がない: #{s}")])
      elsif KANA[k] then out << KANA[k].dup
      else k.each_char { out << KANA.fetch({ "ァ" => "ア", "ィ" => "イ", "ゥ" => "ウ", "ェ" => "エ", "ォ" => "オ" }.fetch(_1, _1)).dup }
      end
    end
  end

  # "キョ'ーワ/イ'イ/テ'ンキデスネ。": ' は下がり目、/ は句の切れ目、_ は休み。文末は 。 か ？
  def encode(text)
    last = { "？" => "?", "?" => "?", "!" => "!" }[text[-1]] || "_"
    list = text.delete("。？?!").scan(%r{([^/_]+)([/_]?)})
    m = list.each_with_index.flat_map do |(ph, sep), pi|
      ms = moras(ph.delete("'"))
      core = ph.include?("'") ? moras(ph[/\A[^']*/]).size : 0
      flat = core.zero? || core == ms.size
      high = ms.each_index.map { |j| core == 1 && !flat ? j.zero? : j.positive? && (flat || j < core) }
      high[0] = true if core == 1 && ms.size == 1
      ms.each_index.map do |j|
        fin = j == ms.size - 1
        v = high[j] ? (!fin && !high[j + 1] ? 3 : 2) : 1
        v = 3 if fin && core == ms.size
        { p: ms[j], v:, sep: fin ? (pi == list.size - 1 ? last : (sep == "_" ? "_" : "<sp>")) : nil }
      end
    end
    devoice(m)
    seq = [["<bos>", 0]]
    m.each do |x|
      x[:p].each { seq << [_1, x[:v]] }
      seq << [x[:sep], 0] if x[:sep]
    end
    seq << ["<eos>", 0]
  end

  # 無声子音に挟まれた i, u と、文末の「ス」の u を無声の母音 (大文字) にする。2つは続けない
  def devoice(m)
    major = ->(x) { x[:sep] && x[:sep] != "<sp>" }
    cand = ->(x) { x && x[:p].size == 2 && "iu".include?(x[:p][1]) && VOICELESS.include?(x[:p][0]) }
    can = lambda do |k|
      x, y = m[k], m[k + 1]
      next x[:p] == %w[s u] if y.nil? || major.(x)
      x[:v] != 3 && y[:p].size == 2 && VOICELESS.include?(y[:p][0])
    end
    done = []
    k = 0
    while k < m.size
      if cand.(m[k]) && !(k.positive? && done[k - 1]) && can.(k)
        y = m[k + 1]
        if y && !major.(m[k]) && FRICATIVE.include?(y[:p][0]) && cand.(y) && can.(k + 1) then done[k += 1] = true
        else done[k] = true
        end
      end
      k += 1
    end
    m.each_with_index { |x, i| x[:p][1] = x[:p][1].upcase if done[i] }
  end
end
