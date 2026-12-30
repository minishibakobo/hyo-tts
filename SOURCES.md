# 出どころと条件

2026-12-28 に、下の各 repo、モデルカード、配布ページの原文を読んで確かめました。GitHub にあるもの (kome-tts、chibi-tts、mame-tts、tiny-voca、tohoku-f01、Koyori-TTS Zero、Irodori-TTS のコード) は、2026-12-30 にその日の版の LICENSE、NOTICE、README をもう一度読みました。Irodori-TTS v4.1-Small と Semantic-DACVAE-Japanese-32dim のモデルカードも、同じ日に読み直しました。法律の助言ではありません。

## 教師の声 3 つを、録音の元までたどる

同じ手順で、教師の違う声を 3 組作りました。どれも「この声から表を作って配ってよいか」と「元の声の人が、それを認めているか」の 2 つを見ています。

| 声ファイル | 教師 | 配る条件 | 元の声は誰のものか | 言い切れること |
| --- | --- | --- | --- | --- |
| (同梱していない。`recorded.sh` で作れる) | [LibriVox](https://librivox.org/) の朗読 (読み手 ekzemplaro、1 人、男性)。[Kokoro Speech Dataset](https://github.com/kaiidams/Kokoro-Speech-Dataset) 8837752 が文ごとに切った見本 100 本 | **パブリックドメイン** (条件なし) | 本人が、録音の権利を手放すと決めて LibriVox に寄せた。LibriVox は「録音はすべてパブリックドメインに寄付される」「誰でも許可なく使い、売り、作り替えてよい」と書いている。読んだ文は青空文庫にある、著作権の切れた小説 | **録音の元まで、条件と本人の意思の両方をたどれる** |
| 名前に `tohoku` が入る声 | [HTS voice tohoku-f01](https://github.com/icn-lab/htsvoice-tohoku-f01) 8e33060 の neutral。東北大学 伊藤・能勢研究室 (2015)、女性 | **CC BY 4.0**。名前と変更点を書けば、作り替えて売ることもできる | 研究室が収録した 1 人の女性の声から、研究室が作って配っている。声の人の同意は、配布物の文には書かれていない | 配る条件ははっきりしている。声の人の同意は、大学が配っている事実からの推測 |
| 名前に `mio` が入る声 | [kome-tts](https://github.com/satoru-net/kome-tts) 6025327 の声 mio | Apache-2.0 | 合成した声の、そのまた合成。大元の Irodori-TTS が学習した録音の内訳は公開されていない | 配る条件ははっきりしている。**元の録音までは確かめられない** |

録音の元まで「配ってよい」と言い切れるのは、この中では **LibriVox の版** だけです。ただし取れた量が 6 分しかなく、聞き取れる声にはなりませんでした。今すぐ使えて条件がはっきりしているのは、**東北大の版** です。日本では、権利を手放した録音でも、読み手の名前を使って本人のように見せることは別の問題になりえます。声に人の名前を付けず、本人が話したように見せないでください。

### 調べて外したもの

| もの | 外した理由 |
| --- | --- |
| [ITA コーパス](https://github.com/mmorise/ita-corpus)の朗読を集めた ITA-Corpus-Rion (50 人) | 2026-10-28 に、CC BY 4.0 から独自の条件に変わった。今の条件は音声合成に使うことと、配り直すことを認めていない |
| JSUT、JVS | 商用に使うには別の許可が要る |
| [Common Voice](https://commonvoice.mozilla.org/) の日本語 | CC0 だが、何千人もの声が混ざり、1 人の声にならない。配布ページの中身は確かめられなかった |
| [FM44 コーパス](https://github.com/f-matano44/FM44-corpus) (CC BY 4.0、男性 1 人が自分で録ったもの) | 条件は合う。録った本人が自分で条件を付けているので、LibriVox と同じく本人の意思までたどれる。音は Zenodo にあり、取っていない。2026-12-28 に読んだ repo が 2026-12-30 には開けなかったので、使う前に条件をもう一度確かめる |

### LibriVox をもっと使うには

全部で 44,788 本、58 時間あります。使ったのは GitHub にある見本 100 本 (7 分 57 秒) だけで、音声認識で読みが合った 81 本 (5.9 分) を使いました。
残りは [Mozilla Data Collective](https://datacollective.mozillafoundation.org/) か LibriVox にあります。取ってきて `recorded.rb` に一覧を渡せば、同じ手順で作り直せます。

## kome-tts の声の元

| 段 | もの | 作者 | 条件 |
| --- | --- | --- | --- |
| 1 | [Irodori-TTS v4.1-Small](https://huggingface.co/Aratako/Irodori-TTS-v4.1-Small) と [Semantic-DACVAE-Japanese-32dim](https://huggingface.co/Aratako/Semantic-DACVAE-Japanese-32dim) | Aratako | MIT。同意のない実在の人の声の模倣、人を欺く音声、偽情報に使わないよう求めている |
| 2 | [chibi-tts](https://github.com/simulacra-inc/chibi-tts) (3434ee5) の声 mio | Sakasegawa (simulacra-inc) | Apache-2.0。mio は実在の人の録音ではなく、文章で声の質を指定して 1 に作らせた声 |
| 3 | [mame-tts](https://github.com/shunmoridev/mame-tts) (f44c29d) | shunmoridev | Apache-2.0。kome-tts の声のモデルの形 |
| 4 | [kome-tts](https://github.com/satoru-net/kome-tts) (6025327) の `voice/kome-voice.bin` | satorunet | Apache-2.0。**この版の教師** |

mame-tts と kome-tts の README も、1 段目の録音の内訳が公開されていないことを書いています。chibi、mame、kome、awa は同じ事情の上にあります。

## 作る時、測る時に使ったもの

| もの | 条件 | 使い方 | 配る物に入るか |
| --- | --- | --- | --- |
| chibi-tts の例文集 `src/chibi_tts/corpus/` | CC0 1.0 (LLM が書いた合成の文) | 教師に読ませた文、測る文 | `data/readings.tsv` に文と読みが入る |
| [Open JTalk](https://open-jtalk.sourceforge.net/) 1.11 と naist-jdic、UniDic-CSJ | BSD 3 条項 | 文の読みとアクセント。tohoku-f01 を鳴らす | 結果の読みだけ |
| HTS voice nitech_jp_atr503_m001 | CC BY 3.0 | 読みを付ける時に Open JTalk を動かすため。音は使っていない | 入らない |
| [WORLD](https://github.com/mmorise/World) c794856 | 修正 BSD | 録音を高さ、周期成分、息に分ける | 入らない (`tools/build.sh` が取ってくる) |
| [Julius](https://github.com/julius-speech/julius) 1604011 | BSD 3 条項 | 録音の中の音素の境目を探す | 入らない |
| [segmentation-kit](https://github.com/julius-speech/segmentation-kit) e0e8bba の音響モデル | MIT | 上と同じ | 入らない |
| [numo-narray-alt](https://github.com/yoshoku/numo-narray-alt) 0.12.1 | BSD 3 条項 | 計算 | 入らない (Gemfile に名前だけ) |
| [reazonspeech-k2-v2](https://huggingface.co/reazon-research/reazonspeech-k2-v2) ([sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 版) | Apache-2.0 | 聞き取りの採点と、読み違えた録音を外すため。声の学習には使っていない | 入らない |
| [awa-tts](https://github.com/sizumita/awa-tts) (cb7086c) | Apache-2.0 | 比べる相手として、同じ文を読ませた | 入らない |

## 参考にしたが、中身は使っていないもの

- [Koyori-TTS Zero](https://github.com/yossy79/Koyori-TTS-Zero): 「話す時にニューラルネットを計算せず、決定木で表を引き、周期の波形と息の波形を重ねる」という考え方を、公開の設計資料 (docs/design.md、CC BY 4.0、yossy and Koyori-TTS Zero contributors) で学びました。コード、話者データ、生成音声は使っておらず、動かしてもいません。この repo のコードと 25 文字以上の行を機械で照らし、同じ行が `main` の 1 行目のほかに無いことも確かめました。
- [awa-tts](https://github.com/sizumita/awa-tts) の README: 「算術符号」と「短く書ける値を選ぶ」という考え方を学びました。コードは見て計算量を数えただけで、写していません。
- Yoshimura et al. 1999, [Simultaneous modeling of spectrum, pitch and duration in HMM-based speech synthesis](https://www.isca-archive.org/eurospeech_1999/yoshimura99_eurospeech.html): 音色、高さ、長さを別々の決定木で選ぶ形。

## この repo に入れていないもの

- 教師の声のモデルと録音 (`fetch.sh` が元の配布元から取ってくる)
- 教師が話した音声と、awa-tts、Koyori-TTS の声、重み、音声
- 音声認識のモデル、Open JTalk の辞書、WORLD と Julius のコードと実行ファイル
- [docs/notes.md](docs/notes.md) に出てくる、比べるためだけに作った声と音声 (`all.sh` で作り直せる)

## 確かめられていないこと

- Irodori-TTS が学習に使った録音の内訳と、その声の人の同意。下に、探した所を書きます。
- tohoku-f01 の声の人の同意。大学の研究室が CC BY 4.0 で配っている事実から推し量っているだけです。

### Irodori-TTS の学習に使った録音を探した所

どこにも、データの名前、集め方、声の人の同意は書かれていませんでした。

| 探した所 | 書かれていたこと |
| --- | --- |
| [v4.1-Small のモデルカード](https://huggingface.co/Aratako/Irodori-TTS-v4.1-Small) (2026-12-30) | 条件は MIT。学習に使った録音の説明は無い。評価に使った JSUT は学習に入れていない |
| [Semantic-DACVAE-Japanese-32dim のモデルカード](https://huggingface.co/Aratako/Semantic-DACVAE-Japanese-32dim) (2026-12-30) | 条件は MIT。「日本語の音声データ集で学習した」とだけある |
| [v5 の技術報告](https://arxiv.org/abs/2612.20156) (2026-12-12 の版) | 日本語 約 96,000 時間と英語 約 27,000 時間の「internal collection」。v5 の話で、v4.1 の量は書かれていない |
| 作者の repo の [issue 58](https://github.com/Aratako/Irodori-TTS/issues/58) と [issue 71](https://github.com/Aratako/Irodori-TTS/issues/71) (2026-12-30) | 利用者が出どころと同意を尋ねている。作者の返事は無い |
| 同じ repo の [issue 32](https://github.com/Aratako/Irodori-TTS/issues/32) (v3 の話) | 作者の返事: 条件と倫理上の制限を守れば、商用にも使ってよい。録音の話は出ていない |
| 記事と解説の検索 (2026-12-30) | 作者が録音の出どころを書いた記事は見つからなかった |

Semantic-DACVAE の元の [facebook/dacvae-watermarked](https://huggingface.co/facebook/dacvae-watermarked) は、カードの札が Apache-2.0、本文が「SAM License」で食い違い、本文が指す LICENSE のファイルもありません (2026-12-30)。コードの [repo](https://github.com/facebookresearch/dacvae) は Apache-2.0 です (2026-12-30)。どちらのコードも重みも、この repo には入っていません。
