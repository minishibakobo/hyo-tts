/* ブラウザ用。voice に声ファイルを置いて open_voice(大きさ) を 1 回呼び、text にかなの読みを置いて start() を呼ぶ。
   あとは next() のたびに、pcm から 256 標本ずつ読める。1 秒の標本の数は rate()。コンパイル済みの物が tts.wasm */
#include <stdint.h>
#include <string.h>
#include "../../src/hyo.h"
#include "../../src/unpack.h"
#include "../../src/kana.h"
#include "../../src/tune.h"
#include "../../src/nn.c"
#define OUT __attribute__((visibility("default")))
static uint8_t packed[16384], opened[16384], sym[600], pit[600];
static char words[2048];
static int16_t block[256];
static uint32_t work[NN_SPEAK_WORDS];
static hyo h;
static hyo_unpacker u;
static const uint8_t *tune;
static int nn;
OUT uint8_t *voice(void) { return packed; }
OUT char *text(void) { return words; }
OUT int16_t *pcm(void) { return block; }
OUT int rate(void) { return nn ? NN_SPEAK_RATE : 16000; }
OUT int open_voice(int n) {
  nn = !memcmp(packed, "K2FN", 4);
  if (nn) return !nn_speak_open(work, packed, n);
  tune = hyo_tune_find(packed, &n);
  return packed[3] == '3' ? hyo_unpack(&u, packed, n, opened, sizeof opened) > 0 && !hyo_load(&h, opened) : !hyo_load(&h, packed);
}
OUT int start(void) {
  if (nn) return nn_speak_say(work, words) > 0;
  int n = hyo_read(words, sym, pit, 600);
  if (n <= 0 || hyo_start(&h, sym, pit, n)) return 0;
  if (tune) hyo_tune(&h, tune, sym, pit, n);
  return 1;
}
/* 終わりなら、出した数だけ返す */
OUT int next(void) {
  int n = 0, done = 0;
  if (nn) return nn_speak_read(work, block, 256);
  for (; n < 256; n++) { block[n] = hyo_next(&h, &done); if (done) break; }
  return n;
}
