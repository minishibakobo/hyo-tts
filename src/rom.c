/* 声ファイルを、マイコンのコードに include できる C の配列にする。使い方: rom 声ファイル 書き出す名前
   名前.h (C の配列) と 名前.rom (配列の中身そのまま) を書く。
   .hyo は、マイコンがそのまま読めるように算術符号を戻す。戻す計算には 49 KB のメモリが要るので、パソコンの側で済ませる。
   .k2fn は、鳴らす側が自分で戻すので、中身を変えない */
#include <stdio.h>
#include <string.h>
#include "hyo.h"
#include "tune.h"
#include "unpack.h"

int main(int argc, char **argv) {
  static uint8_t in[1 << 20], out[1 << 20];
  static hyo_unpacker u;
  char path[1024];
  if (argc < 3 || strlen(argv[2]) > 1000) return fprintf(stderr, "使い方: rom 声ファイル 書き出す名前\n"), 1;
  FILE *f = fopen(argv[1], "rb");
  int all = f ? (int)fread(in, 1, sizeof in, f) : 0, size = all, n = all, nn = all > 4 && !memcmp(in, "K2FN", 4);
  if (nn) memcpy(out, in, all);
  else {
    hyo_tune_find(in, &size);
    if (size < 18 || in[3] != '3') return fprintf(stderr, "声ファイルが読めない\n"), 1;
    n = hyo_unpack(&u, in, size, out, sizeof out - 65536);
    if (n <= 0) return fprintf(stderr, "声ファイルが戻せない\n"), 1;
    memcpy(out + n, in + size, all - size); /* 抑揚の重みは詰めていないので、そのまま付ける */
    n += all - size;
  }
  sprintf(path, "%s.rom", argv[2]);
  if (!(f = fopen(path, "wb")) || fwrite(out, 1, n, f) != (size_t)n || fclose(f)) return 1;
  sprintf(path, "%s.h", argv[2]);
  if (!(f = fopen(path, "w"))) return 1;
  fprintf(f, "/* %s から src/rom.c が作った。%s_speak_open に渡す */\n#include <stdint.h>\nstatic const uint8_t %s_voice_data[%d] = {", argv[1], nn ? "nn" : "hyo", nn ? "nn" : "hyo", n);
  for (int i = 0; i < n; i++) fprintf(f, "%s%d,", i % 24 ? "" : "\n  ", out[i]);
  fprintf(f, "\n};\n");
  fclose(f);
  printf("%s.rom %d バイト (声ファイル %d バイト)\n", argv[2], n, all);
  return 0;
}
