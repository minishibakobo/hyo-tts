# hyo-tts

A tiny Japanese text-to-speech voice for microcontrollers and browsers. The timbre and the rhythm come from tables,
the pitch from a table or a 471-byte neural network. Integer-only C, no malloc, 16 kHz. Voice data from 1.9 KB.
The input is katakana with accent marks. Apache-2.0; the voices named `tohoku` are CC BY 4.0.

表で話す、小さな日本語の音声合成です。前後の音素で枝分かれする決定木が表を引き、周期の波形と息の波形を重ねて 16 kHz の声にします。
鳴らす所は C のヘッダーだけで、整数の計算だけで動き、メモリの確保もしません。声の表を作る道具は Ruby 4.1 と C です。

## 声

| 声ファイル | 大きさ | 抑揚 | 音素の誤り (静かな所 / 雑音の中) | 元の声 | 条件 |
| --- | ---: | --- | --- | --- | --- |
| **`voices/m-mio-net-5297.hyo`** | 5,297 バイト | 小さなニューラルネット | 1.6% / 4.7% | kome-tts の mio | Apache-2.0 |
| `voices/h-mio-5k-wide.hyo` | 5,519 バイト | 表 | 1.8% / 4.7% | 同じ | Apache-2.0 |
| `voices/j-tohoku-5k-wide.hyo` | 4,936 バイト | 表 | 2.2% / 2.6% | 東北大の tohoku-f01 | CC BY 4.0 |
| `voices/i-tohoku-2k-low-off.hyo` | 2,184 バイト | 表 | 4.1% / 3.9% | 同じ | CC BY 4.0 |
| `voices/2k-tohoku.hyo` | 1,904 バイト | 表 | 3.1% / 7.6% | 同じ | CC BY 4.0 |

迷ったら `m-mio-net-5297` を使ってください。`2k-tohoku` は小ささを優先した声で、雑音の中では聞き取りにくくなります。
誤りは、160 文を音声認識 1 種類に聞かせた値です。0.5 ポイントより小さい差は、差が無いものとして読んでください。
3 つの声の例が `samples/` にあります。

## 鳴らす

```sh
cc -O2 -o player player.c
./player voices/m-mio-net-5297.hyo "キョ'ーワ/イ'イ/テ'ンキデスネ。" > out.wav
```

読みは片仮名で書きます。`'` が下がり目、`/` が句の切れ目、`_` が休みです。**漢字の読みは付いていません。** 鳴らすだけなら Ruby も gem も要りません。

ブラウザには `hyo-tune.wasm` (13,729 バイト) を使います。表だけの声なら `hyo.wasm` (11,171 バイト) で足ります。呼び方は `wasm.c` の先頭に、作り方は `wasm.sh` にあります。

## マイコンに載せる

`speak.h` と `speak.c` が、マイコンや PicoRuby の mrbgem から呼ぶための入り口です。

```c
#include "speak.h"
#include "rom/m-mio-net-5297.h"

static uint32_t work[HYO_SPEAK_WORDS];
hyo_speak_open(work, hyo_voice_data, sizeof hyo_voice_data);
hyo_speak_say(work, "キョ'ーワ/イ'イ/テ'ンキデスネ。");
while ((n = hyo_speak_read(work, pcm, 256)) > 0) { /* pcm の n 標本を I2S へ送る */ }
```

| `m-mio-net-5297` で要るもの | 値 |
| --- | ---: |
| 声のデータ (flash) | 9,438 バイト |
| 実行部 (flash) | 6,260〜15,410 バイト (Cortex-M7 と 32 ビット RISC-V、大きさ優先から速さ優先まで) |
| RAM | work 8,960 バイト、固定の置き場 644 バイト、スタック約 1.3 KB |

- 1 文は 240 音素、160 拍までです。文が長くなっても RAM は増えません。
- 別の声を置く時は `sh rom.sh voices/名前.hyo` で `rom/` に作ります。
- ESP32-S3 (M5Stack CoreS3) のファームウェアに組み込んだ時は、つなぐ所も合わせて flash が 17,712 バイト増えました。ビルドまでで、**実機ではまだ鳴らしていません。**

## 作り直す

```sh
sh all.sh          # 教師の声を取る所から声ファイルまで。Linux の 4 コアで 20 分ほど
ruby test/speak.rb # マイコン用の入り口が、player と同じ音を出すか
```

`all.sh` で作り直せるのは mio の声です。東北大の声は `sh tools/build.sh` のあとに `sh recorded.sh` で作ります。
**作り直した声は、同梱の声と少し違います。** 声を作る途中の値が、計算の丸めと、録音を 16 kHz に直す時の小さな雑音で少し変わるからです。
2026-12-30 に作り直して、同じ 160 文の静かな所で比べた値です。`2k-tohoku` だけ差が大きく、別にもう 1 回作り直しても 4.4% でした。同梱の 3.1% は、良い方に振れた値と見ています。

| 声 | 同梱 | 作り直し |
| --- | ---: | ---: |
| m-mio-net-5297 | 5,297 バイト、1.6% | 5,296 バイト、1.8% |
| h-mio-5k-wide | 5,519 バイト、1.8% | 5,518 バイト、1.8% |
| j-tohoku-5k-wide | 4,936 バイト、2.2% | 4,886 バイト、2.0% |
| i-tohoku-2k-low-off | 2,184 バイト、4.1% | 2,185 バイト、4.0% |
| 2k-tohoku | 1,904 バイト、3.1% | 1,906 バイト、4.4% |

作り方、測り方、効いた工夫と効かなかった工夫は [docs/notes.md](docs/notes.md) にあります。

## 使い方のお願い

元の声を作った人たちの求めに沿って、次の使い方をしないでください。条件を足すものではなく、お願いです。

- 実在の人が話したように見せること、本人の同意なしに人の声をまねること
- 人を欺く音声や、偽の情報に使うこと

## 条件

| もの | 条件 |
| --- | --- |
| コード、名前に `mio` が入る声、`rom/`、`samples/` の mio の音声 | [Apache License 2.0](LICENSE) |
| 名前に `tohoku` が入る声と音声 | [CC BY 4.0](LICENSES/CC-BY-4.0.txt)。配る時は [NOTICE](NOTICE) の 1 の表示を付ける |
| `data/readings.tsv` の文 | [CC0 1.0](LICENSES/CC0-1.0.txt) (chibi-tts の例文集) |

配る時は `LICENSE` と `NOTICE` を付けてください。元の声を 1 段ずつたどった記録と、確かめられなかったことは [SOURCES.md](SOURCES.md) にあります。
**mio の声の大元の Irodori-TTS は、学習に使った録音の内訳を公開していません。** 2026-12-30 に作者のカード、論文、issue を探した結果も SOURCES.md に書きました。気になる用途には、東北大の声を使ってください。

この repo は非公式の派生物で、元の声やソフトウェアの作者が作ったり認めたりしたものではありません。
