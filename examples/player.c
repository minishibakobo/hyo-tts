/* 使い方: player 声ファイル "読み" > out.wav      片仮名の読みを話す (16 kHz, 16 bit)
           player 声ファイル < 音素の列 > 標本      Ruby から使う形。入力は [音素の番号, 高さの段] のバイトの組で、
                                                    1 文の終わりは 255 255。文ごとの標本数を stderr に出す */
#include <stdio.h>
#include <stdlib.h>
#include "../src/hyo.h"
#include "../src/unpack.h"
#include "../src/tune.h"
#include "../src/kana.h"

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

int main(int argc, char **argv) {
  static uint8_t voice[1 << 20], opened[1 << 20];
  static hyo_unpacker u;
  uint8_t sym[1024], pit[1024], *v = voice;
  int a, b, n = 0, size;
  FILE *f = argc > 1 ? fopen(argv[1], "rb") : 0;
  size = f ? (int)fread(voice, 1, sizeof voice, f) : 0;
  tune = hyo_tune_find(voice, &size);
  if (size > 18 && voice[3] == '3') { size = hyo_unpack(&u, voice, size, opened, sizeof opened); v = opened; }
  if (size < 18 || hyo_load(&h, v)) { fprintf(stderr, "声ファイルが読めない\n"); return 1; }
  if (argc > 2) {
    long c = 0;
    n = hyo_read(argv[2], sym, pit, sizeof sym);
    if (n < 0 || start(sym, pit, n)) { fprintf(stderr, "読みに使えない字があるか、長すぎる\n"); return 1; }
    for (int i = 0; i < h.n; i++) c += h.dur[i] * 64;
    fwrite("RIFF", 1, 4, stdout); put(36 + c * 2, 4); fwrite("WAVEfmt ", 1, 8, stdout); put(16, 4); put(1, 2); put(1, 2);
    put(16000, 4); put(32000, 4); put(2, 2); put(16, 2); fwrite("data", 1, 4, stdout); put(c * 2, 4);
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
