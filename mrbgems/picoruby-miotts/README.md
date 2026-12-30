# picoruby-miotts

片仮名の読みを日本語の声にする、PicoRuby の mrbgem です。返すのは音のデータまでで、スピーカーへ送るのは別の mrbgem の仕事です。mruby と mruby/c のどちらの PicoRuby でも使えます。

## 組み込む

```ruby
conf.gem github: "minishibakobo/rubymiotts", path: "mrbgems/picoruby-miotts"
```

声を 1 つだけ入れて小さくする時は、入れない方を書きます。

```ruby
conf.gem github: "minishibakobo/rubymiotts", path: "mrbgems/picoruby-miotts" do |spec|
  spec.cc.defines << "MIOTTS_WITHOUT_HYO"   # :nn だけになる。MIOTTS_WITHOUT_NN なら :hyo だけ
end
```

声とプログラムの大きさは、ESP32-S3 用で 2 つとも入れて約 30 KB、1 つだけなら約 16〜17 KB です。

## 使う

```ruby
require "miotts"

tts = MioTTS.new(:nn)
tts.say("キョ'ーワ/イ'イ/テ'ンキデスネ。")
while pcm = tts.read(256)
  speaker.write(pcm)   # speaker は、I2S などへ送る自分のもの
end
```

| メソッド | すること |
| --- | --- |
| `MioTTS.new(voice)` | 声を用意する。`:nn` か `:hyo`。省くと、入っている声のうち `:nn` が先 |
| `say(kana)` | 読みを受け取り、標本の数を返す。読めない字があるか、長すぎる時は `ArgumentError` |
| `read(count = 256)` | 次の標本を `count` 個まで計算し、16 ビット、リトルエンディアン、モノラルの `String` で返す。文が終わったら `nil` |
| `rate` | 1 秒の標本の数。`:nn` は 24000、`:hyo` は 16000 |

- `say` から最初の音まで少し掛かります。音が切れないように、少し先まで `read` して貯めておくと安全です。
- 途中でやめる時は、次の `say` を呼ぶだけです。
- 1 つの `MioTTS` が持つメモリは、`:nn` が約 55 KB、`:hyo` が約 9 KB です。
- 読みの書き方と、2 つの声の違いは、[repo の README](../../README.md) にあります。
