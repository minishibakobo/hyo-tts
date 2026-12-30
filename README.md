# hyo-tts

片仮名の読みを日本語の声にする、小さな音声合成です。C だけで書かれていて、マイコン ([src/speak.h](src/speak.h)) やブラウザ ([examples/browser](examples/browser)) でも動きます。

[声の例を聞く](examples/m-mio-net-5297.wav)

## 鳴らす

```sh
git clone https://github.com/minishibakobo/hyo-tts
cd hyo-tts
cc -O2 -o player examples/player.c
./player voices/m-mio-net-5297.hyo "キョ'ーワ/イ'イ/テ'ンキデスネ。" > out.wav
```

`'` は声が下がる所、`/` は句の切れ目です。

## ライセンス

[Apache-2.0](LICENSE)

名前に `tohoku` が付く声は [CC BY 4.0](LICENSES/CC-BY-4.0.txt) (元の声: [HTS voice tohoku-f01](https://github.com/icn-lab/htsvoice-tohoku-f01))
