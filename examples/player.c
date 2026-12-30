/* 声ファイルと片仮名の読みから、WAV を書き出す。声の方式 (ニューラルネットか、表か) は、ファイルの先頭で見分ける
   使い方: cc -O2 -o player examples/player.c -lm
           ./player voices/mio-nn.k2fn "キョ'ーワ/イ'イ/テ'ンキデスネ。" > out.wav
   mio-hyo だけは、読みの代わりに音素と高さの段の列 (1 文ごとに 255 255 で区切る) を標準入力から渡すこともできる。
   その時は WAV の頭を付けず、標本だけを出し、文ごとの標本の数を標準エラーに出す (eval/ が使う) */
#include <stdio.h>
#include <stdlib.h>
#include "../src/hyo.h"
#include "../src/unpack.h"
#include "../src/tune.h"
#include "../src/kana.h"
#include "../src/nn.c"

static hyo h;
static const uint8_t *tune;   /* 抑揚のニューラルネットの重み。無い声なら 0 */

static int start(const uint8_t *sym, const uint8_t *pit, int n) {
  if (hyo_start(&h, sym, pit, n)) return -1;
  if (tune) hyo_tune(&h, tune, sym, pit, n);
  return 0;
}

static long talk(const uint8_t *sym, const uint8_t *pit, int n) {
  long c = 0;
  if (start(sym, pit, n)) return -1;
  for (int done = 0;; c++) {
    int16_t y = hyo_next(&h, &done);
    if (done) return c;
    putchar(y & 255); putchar(y >> 8 & 255);
  }
}

static void put(uint32_t v, int bytes) { while (bytes--) { putchar(v & 255); v >>= 8; } }

static void head(uint32_t rate, uint32_t samples) {
  fwrite("RIFF", 1, 4, stdout); put(36 + samples * 2, 4); fwrite("WAVEfmt ", 1, 8, stdout); put(16, 4); put(1, 2); put(1, 2);
  put(rate, 4); put(rate * 2, 4); put(2, 2); put(16, 2); fwrite("data", 1, 4, stdout); put(samples * 2, 4);
}

/* ニューラルネットの声 */
static int by_nn(const uint8_t *voice, int size, const char *kana) {
  static uint32_t work[NN_SPEAK_WORDS];
  int16_t pcm[256];
  int n = nn_speak_open(work, voice, size);
  int32_t total = n ? 0 : nn_speak_say(work, kana);
  if (n) { fprintf(stderr, "声ファイルが読めない\n"); return 1; }
  if (total < 0) { fprintf(stderr, "読みに使えない字があるか、長すぎる\n"); return 1; }
  head(NN_SPEAK_RATE, total);
  while ((n = nn_speak_read(work, pcm, 256)) > 0) for (int i = 0; i < n; i++) put((uint16_t)pcm[i], 2);
  return 0;
}

int main(int argc, char **argv) {
  static uint8_t voice[1 << 20], opened[1 << 20];
  static hyo_unpacker u;
  uint8_t sym[1024], pit[1024], *v = voice;
  int a, b, n = 0, size;
  FILE *f = argc > 1 ? fopen(argv[1], "rb") : 0;
  size = f ? (int)fread(voice, 1, sizeof voice, f) : 0;
  if (argc > 2 && size > 4 && !memcmp(voice, "K2FN", 4)) return by_nn(voice, size, argv[2]);
  tune = hyo_tune_find(voice, &size);
  if (size > 18 && voice[3] == '3') { size = hyo_unpack(&u, voice, size, opened, sizeof opened); v = opened; }
  if (size < 18 || hyo_load(&h, v)) { fprintf(stderr, "声ファイルが読めない\n"); return 1; }
  if (argc > 2) {
    long c = 0;
    n = hyo_read(argv[2], sym, pit, sizeof sym);
    if (n < 0 || start(sym, pit, n)) { fprintf(stderr, "読みに使えない字があるか、長すぎる\n"); return 1; }
    for (int i = 0; i < h.n; i++) c += h.dur[i] * 64;
    head(16000, c);
    return talk(sym, pit, n) != c;
  }
  while ((a = getchar()) != EOF && (b = getchar()) != EOF) {
    if (a != 255) { if (n < 1024) { sym[n] = a; pit[n++] = b; } continue; }
    long c = talk(sym, pit, n);
    if (c < 0) { fprintf(stderr, "文が長すぎる\n"); return 1; }
    fprintf(stderr, "%ld\n", c);
    n = 0;
  }
  return 0;
}
