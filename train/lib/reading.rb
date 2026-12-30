# frozen_string_literal: true

# 漢字かな混じり文に、Open JTalk で読みとアクセントを付ける
module Reading
  DIC = ENV.fetch("OPENJTALK_DIC", "/var/lib/mecab/dic/open-jtalk/naist-jdic")
  HTS = ENV.fetch("OPENJTALK_VOICE", "/usr/share/hts-voice/nitech-jp-atr503-m001/nitech_jp_atr503_m001.htsvoice")

  module_function

  # 返り値 [読み, 助詞などを除いた語の読み]
  def read(text, tmp)
    IO.popen(["open_jtalk", "-x", DIC, "-m", HTS, "-r", "20", "-ot", tmp, "-ow", File::NULL], "w") { _1.write(text + "\n") }
    words = File.read(tmp, encoding: "UTF-8")[/\[Text analysis result\]\n(.*?)\n\n/m, 1].to_s.lines(chomp: true).map { |l| l.split(",") }
    kana = +""
    spoken = []
    words.each do |w|
      pron = w[9].to_s.delete("’'")
      if w[1] == "記号" || pron !~ /\A[ァ-ヴー]+\z/
        kana << "_" unless kana.empty? || kana.end_with?("_")
        next
      end
      joined = w[12].to_i == 1 && !kana.empty? && !kana.end_with?("_")
      kana << "/" unless joined || kana.empty? || kana.end_with?("_")
      kana << "\e#{w[10].to_i}\e" unless joined
      kana << pron
      spoken << pron unless %w[助詞 助動詞].include?(w[1])
    end
    kana = kana.sub(/_\z/, "").gsub(/\e(\d+)\e([^\/_]+)/) do
      n = $1.to_i
      ms = $2.scan(/[^ァィゥェォャュョ][ァィゥェォャュョ]?/)
      n.positive? && n <= ms.size ? ms.take(n).join + "'" + ms.drop(n).join : ms.join
    end
    [kana + (text =~ /[？?]\z/ ? "？" : "。"), spoken.join(" ")]
  end
end
