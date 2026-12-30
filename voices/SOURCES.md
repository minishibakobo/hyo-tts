# 声とデータの出どころ

2026-12-30 に、配布元のライセンスと説明を読んで確かめました。配る時に要る表示は [NOTICE](../NOTICE) にあります。

## mio の声

上から順に、前の声をまねて次の声が作られました。

| もの | 作者 | ライセンス |
| --- | --- | --- |
| [Irodori-TTS v4.1-Small](https://huggingface.co/Aratako/Irodori-TTS-v4.1-Small) と [Semantic-DACVAE-Japanese-32dim](https://huggingface.co/Aratako/Semantic-DACVAE-Japanese-32dim) | Aratako | MIT |
| [chibi-tts](https://github.com/simulacra-inc/chibi-tts) 3434ee5 の mio。文章で声の質を指定して作った、合成の声。mio という名前の元 | Sakasegawa (simulacra-inc) | Apache-2.0 |
| [kome-tts](https://github.com/satoru-net/kome-tts) 6025327 の `voice/kome-voice.bin`。モデルの形は [mame-tts](https://github.com/shunmoridev/mame-tts) f44c29d (shunmoridev、Apache-2.0) と同じ | satorunet | Apache-2.0 |

`mio-hyo` は kome-tts の声を分析した表と決定木、`mio-nn` は kome-tts の声を手本に、[awa-tts](https://github.com/sizumita/awa-tts) (sizumita、Apache-2.0) と同じ形で学習したモデルです。

**Irodori-TTS が学習した録音の出どころと、声の人の同意は分かりませんでした。** 探した所は次のとおりです。

| 探した所 | 書かれていたこと |
| --- | --- |
| 上の 2 つのモデルカード | 録音の出どころは無い。同意のない声の模倣と、人を欺く使い方は禁じている |
| [v5 の技術報告](https://arxiv.org/abs/2612.20156) | v5 は「internal collection」の日本語 約 96,000 時間と英語 約 27,000 時間で学習した。v4.1 の説明は無い |
| [issue 58](https://github.com/Aratako/Irodori-TTS/issues/58)、[issue 71](https://github.com/Aratako/Irodori-TTS/issues/71) | 利用者が出どころと同意を尋ねている。作者の返事は無い |
| [issue 32](https://github.com/Aratako/Irodori-TTS/issues/32) | v3 について作者が、ライセンスと上の禁止事項を守れば商用にも使えると答えている |

Semantic-DACVAE の元の [facebook/dacvae-watermarked](https://huggingface.co/facebook/dacvae-watermarked) は、ライセンスの表記が Apache-2.0 と SAM License で食い違っています。

## 作る時と測る時に使ったもの

この repo に入っているのは、chibi-tts と awa-tts-esp32 の例文と、その読みだけです。

| もの | ライセンス | 使い道 |
| --- | --- | --- |
| chibi-tts の例文集 `src/chibi_tts/corpus/` | CC0 1.0 | 元の声に読ませる文と、測る文 |
| [Open JTalk](https://open-jtalk.sourceforge.net/) 1.11、naist-jdic、UniDic-CSJ | BSD 3 条項 | 読みとアクセント |
| HTS voice nitech_jp_atr503_m001 | CC BY 3.0 | 読みを付ける時に Open JTalk を動かす |
| [numo-narray-alt](https://github.com/yoshoku/numo-narray-alt) 0.12.1 | BSD 3 条項 | 計算 |
| [awa-tts-esp32](https://github.com/kyoro/awa-tts-esp32) 9cce758 の例文 `tools/lines.txt`、`tools/kana.txt` | Apache-2.0 | `mio-nn` の学習で読ませる文の多く。読みと言葉を直した。残りは、あいさつや早口言葉などのありふれた短い文 |
| [Torobi](https://github.com/takahashim/torobi) 0.2.1 | MIT | `mio-nn` の学習。取ってきて手元で組む |
| [MLX](https://github.com/ml-explore/mlx) 0.32.4、mlx-c | MIT | Torobi の中の計算 |
| [reazonspeech-k2-v2](https://huggingface.co/reazon-research/reazonspeech-k2-v2) と [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | Apache-2.0 | 聞き取りの採点 |
| [awa-tts](https://github.com/sizumita/awa-tts) 16c41d5 | Apache-2.0 | `mio-nn` を鳴らすコードの元と、比べる相手 |

## 考え方を学んだもの

声を作るコードやデータには使っていません。awa-tts だけは、`mio-nn` で、形、学習のしかた、鳴らす計算を書き直して使っています ([NOTICE](../NOTICE))。

- [Koyori-TTS Zero](https://github.com/yossy79/Koyori-TTS-Zero) の設計資料: 決定木で表を引き、周期の波形と息の波形を重ねる作り。
- [awa-tts](https://github.com/sizumita/awa-tts) の README: 算術符号と、短く書ける値を選ぶこと。
- Yoshimura et al. 1999, [Simultaneous modeling of spectrum, pitch and duration in HMM-based speech synthesis](https://www.isca-archive.org/eurospeech_1999/yoshimura99_eurospeech.html): 音色、高さ、長さを別々の決定木で選ぶこと。
