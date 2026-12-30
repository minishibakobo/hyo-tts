/* speak.h の中身。hyo.h、kana.h、tune.h をまとめて 1 つのファイルとしてコンパイルする */
#include "speak.h"
#include "hyo.h"
#include "kana.h"
#include "tune.h"

#define SYMBOLS (2 * HYO_MAX)

typedef struct {
  hyo h;
  const uint8_t *tune; /* 抑揚のニューラルネットの重み。無い声なら 0 */
  uint8_t sym[SYMBOLS], pit[SYMBOLS];
  uint8_t talking;
} speaker;

typedef char work_is_big_enough[sizeof(speaker) <= HYO_SPEAK_WORDS * 4 ? 1 : -1];

int hyo_speak_open(void *work, const uint8_t *voice, int size) {
  speaker *s = (speaker *)work;
  (void)sizeof(work_is_big_enough);
  s->talking = 0;
  s->tune = hyo_tune_find(voice, &size);
  return size < 22 || hyo_load(&s->h, voice) ? HYO_SPEAK_BAD_VOICE : 0;
}

int32_t hyo_speak_say(void *work, const char *kana) {
  speaker *s = (speaker *)work;
  int32_t total = 0;
  int n = hyo_read(kana, s->sym, s->pit, SYMBOLS);
  s->talking = 0;
  if (n == -2) return HYO_SPEAK_TOO_LONG;
  if (n <= 0) return HYO_SPEAK_BAD_TEXT;
  if (hyo_start(&s->h, s->sym, s->pit, n)) return HYO_SPEAK_TOO_LONG;
  if (s->tune) hyo_tune(&s->h, s->tune, s->sym, s->pit, n);
  for (int i = 0; i < s->h.n; i++) total += s->h.dur[i] * 64;
  s->talking = 1;
  return total;
}

int hyo_speak_read(void *work, int16_t *pcm, int n) {
  speaker *s = (speaker *)work;
  int i = 0, done = 0;
  while (s->talking && i < n) {
    pcm[i] = hyo_next(&s->h, &done);
    if (done) s->talking = 0; else i++;
  }
  return i;
}
