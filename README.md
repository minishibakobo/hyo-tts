# rubymiotts

Ruby で作った (ruby)、mio という声の (mio)、とても小さな日本語の音声合成 (tts) です。

片仮名の読みを渡すと、声にします。声のデータは 2,036 バイトと 5,297 バイトの 2 つです。声は Ruby で学習して作り、鳴らすのは C です。要るのは C のコンパイラーだけで、`malloc` も使いません。PicoRuby からも、マイコンの C からも、ブラウザからも使えます。

## 2 つの声

どちらも同じ mio の声です。作り方が違います。名前を押すと、WAV の見本をダウンロードできます。

| | [mio-nn](examples/mio-nn.wav?raw=true) | [mio-hyo](examples/mio-hyo.wav?raw=true) |
| --- | --- | --- |
| 作り方 | 全部をニューラルネットで作る | 短い波形の表を、決定木で引いて並べる。抑揚だけ、ごく小さなニューラルネット |
| 声のデータ | **2,036 バイト** | 5,297 バイト |
| 音 | 24 kHz | 16 kHz |
| 使う RAM | 約 56 KB | **約 10 KB** |
| フラッシュ (声とプログラム、ESP32-S3) | 約 22 KB | **約 16 KB** |
| 計算の量 (ESP32-S3 の命令、1 秒の音あたり) | 約 9,000 万 | **約 1,400 万** |
| 音声認識の聞き間違い、静かな所 / 雑音の中 | 3.4% / 9.0% | **1.6% / 4.7%** |

声のデータの小ささなら `mio-nn`、聞き取りやすさと軽さなら `mio-hyo` です。音の大きさは `mio-nn` の方が大きめです。

`mio-nn` は、文の途中の休み (`_`) をとばして続けて読むことがあります。コンパイルする時に `-DNN_SPEAK_PAUSE=150` を付けると、そこで少なくとも約 150 ミリ秒休みます。

## 鳴らす

```sh
git clone https://github.com/minishibakobo/rubymiotts
cd rubymiotts
cc -O2 -o player examples/player.c -lm
./player voices/mio-nn.k2fn "キョ'ーワ/イ'イ/テ'ンキデスネ。" > out.wav
afplay out.wav    # macOS の場合。Linux なら aplay out.wav
```

`voices/mio-hyo.hyo` に替えると、もう 1 つの声になります。

渡すのは漢字の文ではなく、片仮名の読みです。上の例は「今日はいい天気ですね。」です。

| 書き方 | 意味 | 例 |
| --- | --- | --- |
| 片仮名 | 発音のとおりに書く | 今日は → `キョーワ` |
| `'` | ここで声が下がる | `キョ'ーワ` は「キョ」が高く「ーワ」が低い |
| `/` | 句の切れ目 | `キョ'ーワ/イ'イ` |
| `_` | 短い休み | `ハ'イ_ソーデ'ス。` |
| `。` `？` | 文の終わり。`？` は語尾が上がる | `イ'イデスカ？` |

`'` を付ける場所は、アクセント辞典の下がり目と同じです。付けなくても鳴り、下がり目のない平らな読み方になります。

## 自分のものに載せる

### PicoRuby

[mrbgems/picoruby-miotts](mrbgems/picoruby-miotts) を、PicoRuby のビルドの設定に足します。

```ruby
conf.gem github: "minishibakobo/rubymiotts", path: "mrbgems/picoruby-miotts"
```

読みを渡すと、音が少しずつ返ります。

```ruby
require "miotts"

tts = MioTTS.new(:nn)          # もう 1 つは :hyo
tts.say("キョ'ーワ/イ'イ/テ'ンキデスネ。")
while pcm = tts.read(256)      # 256 標本ずつ。終わりなら nil
  speaker.write(pcm)           # speaker は、I2S などへ送る自分のもの
end
```

声を 1 つだけ入れる方法は、[mrbgem の README](mrbgems/picoruby-miotts/README.md) にあります。

### マイコンの C

次のファイルをプロジェクトに入れます。

- `mio-nn`: `src/` の `nn.c` `nn.h` `kana.h` と、`voices/mio-nn.h`
- `mio-hyo`: `src/` の `speak.c` `speak.h` `hyo.h` `kana.h` `tune.h` と、`voices/mio-hyo.h`

```c
#include "nn.h"
#include "mio-nn.h"

static uint32_t work[NN_SPEAK_WORDS];  // 使う RAM は、ほぼこれとスタックだけ

void talk(void) {
  int16_t pcm[256];
  int n;
  nn_speak_open(work, nn_voice_data, sizeof nn_voice_data);
  nn_speak_say(work, "キョ'ーワ/イ'イ/テ'ンキデスネ。");
  while ((n = nn_speak_read(work, pcm, 256)) > 0) play(pcm, n);  // play は、I2S などへ送る自分の関数
}
```

`mio-hyo` は、`nn_` を `hyo_`、`NN_` を `HYO_`、`nn.h` を `speak.h`、`mio-nn.h` を `mio-hyo.h` に替えれば同じです。音はどちらも 16 ビット、モノラルです。

### ブラウザ

clone した [examples/browser/index.html](examples/browser/index.html) をダブルクリックで開くと、声を選び、読みを打って鳴らせます。サーバーは要りません。

自分のページには、`index.html` の中の `speak` と、同じフォルダの `files.js` (プログラムと 2 つの声が入っています) を持っていきます。`await speak("mio-nn.k2fn", "読み")` が、音の `samples` (`Float32Array`) と、1 秒の標本の数 `rate` を返します。それを鳴らすコードも、`index.html` の終わりにあります。

## 声を作る

Ruby 4.1 と C のコンパイラーで、基にした kome-tts の声から、2 つの声を作り直せます。

```sh
cd train
rake voice:hyo   # mio-hyo を build/voices/ に作る
rake voice:nn    # mio-nn を作る。Apple Silicon の Mac の GPU で学習する
rake -T          # ほかにできること
```

`mio-nn` は、学習のたびに少し違う声になります。

試したことと測った結果は [eval/notes.md](eval/notes.md) にあります。東北大の声など、途中で作ったほかの声は git の履歴に残っています。

## 基にしたもの

mio は、声の質を文章で指定して作られた合成の声です。次の順に小さくなってきました。元の声と仕組みを公開してくださった皆さんに感謝します。

1. [Irodori-TTS](https://huggingface.co/Aratako/Irodori-TTS-v4.1-Small) (Aratako さん): 文章で声の質を指定できる、日本語の音声合成。
2. [chibi-tts](https://github.com/simulacra-inc/chibi-tts) (Sakasegawa さん): Irodori-TTS で mio の声を作り、小さなモデルに学ばせたもの。mio という名前もここから来ています。
3. [kome-tts](https://github.com/satoru-net/kome-tts) (satorunet さん): chibi-tts の mio を、さらに小さなモデルに学ばせたもの。モデルの形は [mame-tts](https://github.com/shunmoridev/mame-tts) (shunmoridev さん) から来ています。
4. この repo: kome-tts の声を手本に、`mio-nn` は小さなニューラルネットに学ばせ、`mio-hyo` は表と決定木に置き換えたもの。

`mio-nn` の声の形、学習のしかた、鳴らす計算は、[awa-tts](https://github.com/sizumita/awa-tts) (sizumita さん) のものです。学習は [Torobi](https://github.com/takahashim/torobi) (takahashim さん) と [MLX](https://github.com/ml-explore/mlx) (Apple) でします。学習に使う文の多くは [awa-tts-esp32](https://github.com/kyoro/awa-tts-esp32) (Kyosuke Inoue さん) の例文です。

`mio-hyo` の、波形の表を決定木で引いて声にする考え方は、[Koyori-TTS Zero](https://github.com/yossy79/Koyori-TTS-Zero) (yossy79 さん) の設計資料から学びました。コードと声は使っていません。データをさらに縮める工夫は awa-tts から学びました。

読みとアクセント付けには [Open JTalk](https://open-jtalk.sourceforge.net/) を使いました。途中の声では、東北大学 伊藤・能勢研究室の [HTS voice tohoku-f01](https://github.com/icn-lab/htsvoice-tohoku-f01) と、音の分析の [WORLD](https://github.com/mmorise/World) (mmorise さん) にも助けられました。使ったものの一覧は [voices/SOURCES.md](voices/SOURCES.md) です。

## ライセンス

[Apache-2.0](LICENSE) です。基にしたものの著作権の表示は [NOTICE](NOTICE) にあります。
