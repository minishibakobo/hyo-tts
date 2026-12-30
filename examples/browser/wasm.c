/* ブラウザ用。かなの読みを text に置いて speak(長さ) を呼ぶと、16 kHz の標本の数を返し、pcm から読める。
   声ファイルは voice に置いて open_voice(大きさ) を 1 回呼ぶ。 コンパイル済みの物が hyo.wasm */
#include <stddef.h>
#include <stdint.h>
void *memcpy(void *d, const void *s, size_t n) { __builtin_memcpy(d, s, n); return d; }
void *memset(void *d, int c, size_t n) { __builtin_memset(d, c, n); return d; }
int memcmp(const void *a, const void *b, size_t n) { const uint8_t *x = a, *y = b; while (n--) if (*x++ != *y++) return 1; return 0; }
#include "../../src/hyo.h"
#include "../../src/unpack.h"
#include "../../src/kana.h"
#define OUT __attribute__((visibility("default")))
static uint8_t packed[16384], opened[16384], sym[600], pit[600];
static char words[2048];
static int16_t block[256];
static hyo h;
static hyo_unpacker u;
OUT uint8_t *voice(void) { return packed; }
OUT char *text(void) { return words; }
OUT int16_t *pcm(void) { return block; }
#ifndef HYO_WITH_TUNE
OUT int open_voice(int n) { return packed[3] == '3' ? hyo_unpack(&u, packed, n, opened, sizeof opened) > 0 && !hyo_load(&h, opened) : !hyo_load(&h, packed); }
OUT int start(void) { int n = hyo_read(words, sym, pit, 600); return n > 0 && !hyo_start(&h, sym, pit, n); }
#else
/* 抑揚のニューラルネットが付いた声も読める版 */
#include "../../src/tune.h"
static const uint8_t *tune;
OUT int open_voice(int n) {
  tune = hyo_tune_find(packed, &n);
  return packed[3] == '3' ? hyo_unpack(&u, packed, n, opened, sizeof opened) > 0 && !hyo_load(&h, opened) : !hyo_load(&h, packed);
}
OUT int start(void) {
  int n = hyo_read(words, sym, pit, 600);
  if (n <= 0 || hyo_start(&h, sym, pit, n)) return 0;
  if (tune) hyo_tune(&h, tune, sym, pit, n);
  return 1;
}
#endif
/* 256 標本ずつ。終わりなら出した数だけ返す */
OUT int next(void) { int n = 0, done = 0; for (; n < 256; n++) { block[n] = hyo_next(&h, &done); if (done) break; } return n; }
