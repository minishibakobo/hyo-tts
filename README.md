# hyo-tts

片仮名の読みを日本語の声にする、とても小さな音声合成です。声のデータは 1 つ約 2〜5.5 KB で、C だけで動きます。計算は整数だけ、`malloc` も使わないので、マイコンにもブラウザにも載ります。

小さいのは、声を短い波形の表 (hyo) として持ち、どの波形を使うかを、前後の音から決定木で選ぶからです。同じ波形を多くの音で使い回せます。標準の声では、抑揚を決める所だけに、ごく小さなニューラルネットを使います。

もう 1 つ、全部をニューラルネットで作る約 2 KB の声 `mio-tiny` も入っています。この声だけは、鳴らすプログラムに [awa-tts](https://github.com/sizumita/awa-tts) を使います。

## 声を聞く

名前を押すと、WAV の見本をダウンロードできます。6 つとも女性の声で、「おはようございます。今日はいい天気ですね。小さな表だけで話しています。写真を撮って、学校に傘を忘れました。」と読んでいます。

| 声 | 元の声 | 大きさ | 特徴 | ライセンス |
| --- | --- | ---: | --- | --- |
| [mio](examples/mio.wav?raw=true) | mio | 5.3 KB | 標準。迷ったらこれ。抑揚が `mio-table` より元の声に近い | Apache-2.0 |
| [mio-table](examples/mio-table.wav?raw=true) | mio | 5.5 KB | `mio` とほぼ同じ声。ニューラルネットを使わず、抑揚も決定木で決める | Apache-2.0 |
| [tohoku](examples/tohoku.wav?raw=true) | 東北大 | 4.9 KB | 東北大の 3 つの中で、いちばん聞き取りやすい | CC BY 4.0 |
| [tohoku-small](examples/tohoku-small.wav?raw=true) | 東北大 | 2.2 KB | 小ささと聞き取りやすさの中間 | CC BY 4.0 |
| [tohoku-tiny](examples/tohoku-tiny.wav?raw=true) | 東北大 | 1.9 KB | いちばん小さい。うるさい所では聞き取りにくい | CC BY 4.0 |
| [mio-tiny](examples/mio-tiny.wav?raw=true) | mio | 2.0 KB | **鳴らすのは awa-tts**。この repo の `player`、マイコン用のコード、ブラウザのページでは鳴らない。文と文の間の休みが消えることがある | Apache-2.0 |

声のファイルは [voices/](voices) にあります。

## 鳴らす

C のコンパイラーがあれば動きます。

```sh
git clone https://github.com/minishibakobo/hyo-tts
cd hyo-tts
cc -O2 -o player examples/player.c
./player voices/mio.hyo "キョ'ーワ/イ'イ/テ'ンキデスネ。" > out.wav
afplay out.wav    # macOS の場合。Linux なら aplay out.wav
```

渡すのは漢字の文ではなく、片仮名の読みです。上の例は「今日はいい天気ですね。」です。

| 書き方 | 意味 | 例 |
| --- | --- | --- |
| 片仮名 | 発音のとおりに書く | 今日は → `キョーワ` |
| `'` | ここで声が下がる | `キョ'ーワ` は「キョ」が高く「ーワ」が低い |
| `/` | 句の切れ目 | `キョ'ーワ/イ'イ` |
| `_` | 短い休み | `ハ'イ_ソーデ'ス。` |
| `。` `？` | 文の終わり。`？` は語尾が上がる | `イ'イデスカ？` |

`'` を付ける場所は、アクセント辞典の下がり目と同じです。付けなくても鳴り、下がり目のない平らな読み方になります。

`mio-tiny` は awa-tts で鳴らします。clang が要ります。読みの書き方は同じです。

```sh
git clone https://github.com/sizumita/awa-tts ../awa-tts
make -C ../awa-tts awa-tts CXX=clang++
../awa-tts/awa-tts voices/mio-tiny.k2fn "キョ'ーワ/イ'イ/テ'ンキデスネ。" out.wav
```

## 自分のものに載せる

`mio-tiny` のほかの 5 つの声の載せ方です。

### マイコン

`src/` の `speak.c` `speak.h` `hyo.h` `kana.h` `tune.h` と、`voices/mio.h` をプロジェクトに入れます。

```c
#include "speak.h"
#include "mio.h"

static uint32_t work[HYO_SPEAK_WORDS];  // 約 9 KB。使う RAM はこれとスタックだけ

void talk(void) {
  int16_t pcm[256];
  int n;
  hyo_speak_open(work, hyo_voice_data, sizeof hyo_voice_data);
  hyo_speak_say(work, "キョ'ーワ/イ'イ/テ'ンキデスネ。");
  while ((n = hyo_speak_read(work, pcm, 256)) > 0) play(pcm, n);  // play は、I2S などへ送る自分の関数
}
```

音は 16 kHz、16 ビット、モノラルです。フラッシュは、声とプログラムを合わせて約 18 KB です (ESP32-S3 の場合)。`.h` の声は圧縮を解いてあるので、`.hyo` より大きくなります。ほかの声は `sh src/rom.sh voices/名前.hyo` で `.h` にできます。

### ブラウザ

clone した [examples/browser/index.html](examples/browser/index.html) をダブルクリックで開くと、声を選び、読みを打って鳴らせます。サーバーは要りません。

自分のページには、`index.html` の中の `speak` と、同じフォルダの `files.js` (プログラムと 5 つの声が入っています) を持っていきます。`await speak("mio.hyo", "読み")` が、16 kHz の音を `Float32Array` で返します。それを鳴らすコードも、`index.html` の終わりにあります。

## 声を作る

Ruby 4.1 と C のコンパイラーで、mio の声を、基にした kome-tts の声から作り直せます。

```sh
cd train
rake voice:mio   # build/voices/ にできる
rake -T          # ほかにできること
```

`rake voice:tiny` は、`mio-tiny` と同じ形の声を、Apple Silicon の Mac の GPU で学習します。学習のたびに、少し違う声になります。

試したことと測った結果は [eval/notes.md](eval/notes.md) にあります。

## 基にしたもの

mio は、声の質を文章で指定して作られた合成の声です。次の順に小さくなってきました。

1. [Irodori-TTS](https://huggingface.co/Aratako/Irodori-TTS-v4.1-Small) (Aratako さん): 文章で声の質を指定できる、日本語の音声合成。
2. [chibi-tts](https://github.com/simulacra-inc/chibi-tts) (Sakasegawa さん): Irodori-TTS で mio の声を作り、小さなモデルに学ばせたもの。
3. [kome-tts](https://github.com/satoru-net/kome-tts) (satorunet さん): chibi-tts の mio を、さらに小さなモデルに学ばせたもの。モデルの形は [mame-tts](https://github.com/shunmoridev/mame-tts) (shunmoridev さん) から来ています。
4. hyo-tts: kome-tts の声を分析して、表と決定木に置き換えたもの。`mio-tiny` だけは、kome-tts の声を、awa-tts と同じ形の小さなモデルに学ばせたもの。

東北大の声は、東北大学 伊藤・能勢研究室の [HTS voice tohoku-f01](https://github.com/icn-lab/htsvoice-tohoku-f01) を、同じやり方で表と決定木に置き換えたものです。

波形の表を決定木で引いて声にする考え方は、[Koyori-TTS Zero](https://github.com/yossy79/Koyori-TTS-Zero) (yossy79 さん) の設計資料から学びました。コードと声は使っていません。データをさらに縮める工夫は [awa-tts](https://github.com/sizumita/awa-tts) (sizumita さん) から学びました。

`mio-tiny` は、声の形も学習のしかたも awa-tts のものです。学習は [Torobi](https://github.com/takahashim/torobi) (takahashim さん) と [MLX](https://github.com/ml-explore/mlx) (Apple) でします。

声を作る時に、読みとアクセント付けには [Open JTalk](https://open-jtalk.sourceforge.net/)、東北大の声の分析には [WORLD](https://github.com/mmorise/World) を使いました。使ったものの一覧は [voices/SOURCES.md](voices/SOURCES.md) です。

## ライセンス

この repo は [Apache-2.0](LICENSE) です。名前に `tohoku` が付く声だけは [CC BY 4.0](LICENSES/CC-BY-4.0.txt) です。
