/* マイコンと同じ呼び方で鳴らして 16 ビットの標本を書き出す。test/speak.rb が player の音と比べる。-DWITH_NN を付けると nn.h、無ければ speak.h
   入力は 1 行 1 文。行ごとに、標本の数か負の番号を stderr に出す。1 回に読む数は、行ごとに変える */
#include <stdio.h>
#include <string.h>
#ifdef WITH_NN
#include "../src/nn.h"
#define WORDS NN_SPEAK_WORDS
#define OPEN nn_speak_open
#define SAY nn_speak_say
#define READ nn_speak_read
#else
#include "../src/speak.h"
#define WORDS HYO_SPEAK_WORDS
#define OPEN hyo_speak_open
#define SAY hyo_speak_say
#define READ hyo_speak_read
#endif

int main(int argc, char **argv) {
  static uint8_t rom[1 << 20];
  static uint32_t work[WORDS + 1];
  static const int chunk[] = {256, 1, 77, 512, 1024};
  int16_t pcm[1024];
  char line[4096];
  FILE *f = fopen(argc > 1 ? argv[1] : "", "rb");
  int size = f ? (int)fread(rom, 1, sizeof rom, f) : 0, row = 0;
  work[WORDS] = 0x5AFE5AFE; /* work からはみ出して書いていないかの目印 */
  if (OPEN(work, rom, size)) return fprintf(stderr, "声が読めない\n"), 1;
  while (fgets(line, sizeof line, stdin)) {
    line[strcspn(line, "\n")] = 0;
    int32_t want = SAY(work, line), got = 0;
    int k = chunk[row++ % 5], n;
    while ((n = READ(work, pcm, k)) > 0) { fwrite(pcm, 2, n, stdout); got += n; }
    if (want >= 0 && got != want) return fprintf(stderr, "標本の数が違う\n"), 1;
    fprintf(stderr, "%d\n", (int)want);
  }
  return work[WORDS] != 0x5AFE5AFE;
}
