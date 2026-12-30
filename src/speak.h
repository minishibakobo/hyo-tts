/* マイコンや mrbgem から呼ぶための小さな入り口。malloc も標準入出力も使わない。
   声は rom.sh が作る形 (算術符号を戻したもの) を ROM に置いて、そのまま読む。
   使い方: speak.c を一緒にコンパイルし、声は voices/m-mio-net-5297.h を include する。ほかの声は sh src/rom.sh voices/名前.hyo で作る。

     static uint32_t work[HYO_SPEAK_WORDS];           使うメモリはこれと、呼び出し中のスタックだけ
     hyo_speak_open(work, voice, voice_size);         最初に 1 回
     hyo_speak_say(work, "キョ'ーワ/イ'イ/テ'ンキデスネ。");    1 文ごとに。標本の数を返す
     while ((n = hyo_speak_read(work, pcm, 256)) > 0) i2s へ pcm を n 標本送る;      16 kHz、16 ビット、1 チャンネル

   声の波形は read のたびに必要な分だけ計算する。途中でやめる時は、次の say を呼ぶだけでよい */
#ifndef HYO_SPEAK_H
#define HYO_SPEAK_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define HYO_SPEAK_RATE 16000
#define HYO_SPEAK_WORDS 2240 /* work の大きさ (4 バイト単位)。足りなければ speak.c のコンパイルが止まる */

enum {
  HYO_SPEAK_BAD_VOICE = -1, /* 声のデータが読めない */
  HYO_SPEAK_BAD_TEXT = -2,  /* 読みに使えない字があるか、読みが空 */
  HYO_SPEAK_TOO_LONG = -3   /* 音素が 240 か、拍が 160 を超えた。句点か読点で分けて渡す */
};

int hyo_speak_open(void *work, const uint8_t *voice, int size); /* 0 か負の番号 */
int32_t hyo_speak_say(void *work, const char *kana);            /* この文の標本の数か負の番号 */
int hyo_speak_read(void *work, int16_t *pcm, int n);            /* 書いた標本の数。0 なら終わり */

#ifdef __cplusplus
}
#endif
#endif
