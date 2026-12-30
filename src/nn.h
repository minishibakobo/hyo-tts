/* 約 2 KB の声 (voices/mio-nn.k2fn) を鳴らす小さな入り口。使い方は speak.h と同じで、声の方式だけが違う。
   要るのは C の標準ライブラリと libm だけ。malloc も標準入出力も使わない。

     static uint32_t work[NN_SPEAK_WORDS];            使うメモリはこれと、呼び出し中のスタックだけ
     nn_speak_open(work, voice, voice_size);          最初に 1 回。声は .k2fn の中身そのまま。あとは読まない
     nn_speak_say(work, "キョ'ーワ/イ'イ/テ'ンキデスネ。");     1 文ごとに。標本の数を返す
     while ((n = nn_speak_read(work, pcm, 256)) > 0) i2s へ pcm を n 標本送る;      24 kHz、16 ビット、1 チャンネル

   声の波形は read のたびに必要な分だけ計算する。途中でやめる時は、次の say を呼ぶだけでよい */
#ifndef NN_SPEAK_H
#define NN_SPEAK_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define NN_SPEAK_RATE 24000
#define NN_SPEAK_WORDS 13631 /* work の大きさ (4 バイト単位)、約 55 KB。足りなければ nn.c のコンパイルが止まる */

/* 文の途中の休み (_) の、いちばん短い長さ (ミリ秒)。mio-nn は、休みの長さを 0 と決めることが多い。
   150 などにすると、その長さまで休む。0 なら声の決めたまま */
#ifndef NN_SPEAK_PAUSE
#define NN_SPEAK_PAUSE 0
#endif

enum {
  NN_SPEAK_BAD_VOICE = -1, /* 声のデータが読めない */
  NN_SPEAK_BAD_TEXT = -2,  /* 読みに使えない字があるか、読みが空 */
  NN_SPEAK_TOO_LONG = -3   /* 音素が 240 か、拍が 160 を超えた。句点か読点で分けて渡す */
};

int nn_speak_open(void *work, const uint8_t *voice, int size); /* 0 か負の番号 */
int32_t nn_speak_say(void *work, const char *kana);            /* この文の標本の数か負の番号 */
int nn_speak_read(void *work, int16_t *pcm, int n);            /* 書いた標本の数。0 なら終わり */

#ifdef __cplusplus
}
#endif
#endif
