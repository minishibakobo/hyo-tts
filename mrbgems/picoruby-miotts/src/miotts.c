/* 読みから声を作るクラス MioTTS。声と、声を作る計算は、この repo の voices/ と src/ をそのまま使う。
   片方の声だけにする時は、ビルドの設定で MIOTTS_WITHOUT_NN か MIOTTS_WITHOUT_HYO を定義する */
#include <stdint.h>
#include <string.h>

#ifndef MIOTTS_WITHOUT_NN
#include "../../../src/nn.c"
#include "../../../voices/mio-nn.h"
#endif
#ifndef MIOTTS_WITHOUT_HYO
#include "../../../src/speak.c"
#include "../../../voices/mio-hyo.h"
#endif

typedef struct {
  int32_t rate, (*say)(void *work, const char *kana);
  int (*read)(void *work, int16_t *pcm, int n);
  uint32_t work[];
} miotts;

enum { MIOTTS_NONE, MIOTTS_NN, MIOTTS_HYO };

/* 声の名前を番号にする。名前が無ければ、入っている声のうち先の方 */
static int miotts_voice(const char *name) {
#ifndef MIOTTS_WITHOUT_NN
  if (!name || !strcmp(name, "nn")) return MIOTTS_NN;
#endif
#ifndef MIOTTS_WITHOUT_HYO
  if (!name || !strcmp(name, "hyo")) return MIOTTS_HYO;
#endif
  return MIOTTS_NONE;
}

static int miotts_size(int voice) {
  int words = 0;
#ifndef MIOTTS_WITHOUT_NN
  if (voice == MIOTTS_NN) words = NN_SPEAK_WORDS;
#endif
#ifndef MIOTTS_WITHOUT_HYO
  if (voice == MIOTTS_HYO) words = HYO_SPEAK_WORDS;
#endif
  return sizeof(miotts) + words * 4;
}

static void miotts_open(miotts *tts, int voice) {
#ifndef MIOTTS_WITHOUT_NN
  if (voice == MIOTTS_NN) {
    tts->rate = NN_SPEAK_RATE; tts->say = nn_speak_say; tts->read = nn_speak_read;
    nn_speak_open(tts->work, nn_voice_data, sizeof nn_voice_data);
  }
#endif
#ifndef MIOTTS_WITHOUT_HYO
  if (voice == MIOTTS_HYO) {
    tts->rate = HYO_SPEAK_RATE; tts->say = hyo_speak_say; tts->read = hyo_speak_read;
    hyo_speak_open(tts->work, hyo_voice_data, sizeof hyo_voice_data);
  }
#endif
}

/* n 標本を out に書き、書いたバイト数を返す。out は 2 の倍数の番地とは限らない */
static int miotts_read(miotts *tts, uint8_t *out, int n) {
  int16_t pcm[64];
  int done = 0, k;
  while (done < n && (k = tts->read(tts->work, pcm, n - done < 64 ? n - done : 64)) > 0) {
    memcpy(out + done * 2, pcm, k * 2);
    done += k;
  }
  return done * 2;
}

#define MIOTTS_UNKNOWN_VOICE "unknown voice"
#define MIOTTS_BAD_COUNT "count must be 1..16384"
#define MIOTTS_WHY(code) ((code) == -3 ? "kana is too long" : "kana has a character that cannot be read, or is empty")

#if defined(PICORB_VM_MRUBY)

#include "mruby/miotts.c"

#elif defined(PICORB_VM_MRUBYC)

#include "mrubyc/miotts.c"

#endif
