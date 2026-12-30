/* speak.h の入り口を、マイコンと同じ呼び方で鳴らして 16 ビットの標本を書き出す。test/speak.rb が player の音と比べる
   入力は 1 行 1 文。行ごとに、標本の数か負の番号を stderr に出す。1 回に読む数は、行ごとに変える */
#include <stdio.h>
#include <string.h>
#include "../src/speak.h"

int main(int argc, char **argv) {
  static uint8_t rom[1 << 20];
  static uint32_t work[HYO_SPEAK_WORDS + 1];
  static const int chunk[] = {256, 1, 77, 512, 1024};
  int16_t pcm[1024];
  char line[4096];
  FILE *f = fopen(argc > 1 ? argv[1] : "", "rb");
  int size = f ? (int)fread(rom, 1, sizeof rom, f) : 0, row = 0;
  work[HYO_SPEAK_WORDS] = 0x5AFE5AFE; /* work からはみ出して書いていないかの目印 */
  if (hyo_speak_open(work, rom, size)) return fprintf(stderr, "声が読めない\n"), 1;
  while (fgets(line, sizeof line, stdin)) {
    line[strcspn(line, "\n")] = 0;
    int32_t want = hyo_speak_say(work, line), got = 0;
    int k = chunk[row++ % 5], n;
    while ((n = hyo_speak_read(work, pcm, k)) > 0) { fwrite(pcm, 2, n, stdout); got += n; }
    if (want >= 0 && got != want) return fprintf(stderr, "標本の数が違う\n"), 1;
    fprintf(stderr, "%d\n", (int)want);
  }
  return work[HYO_SPEAK_WORDS] != 0x5AFE5AFE;
}
