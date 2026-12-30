/* 決定木で表を引き、短い波形を重ねて話す。整数の計算だけ、確保もしない。
   音素と高さの段の列を hyo_start に渡し、hyo_next を呼ぶたびに 16 kHz の標本が 1 つ出る。 */
#ifndef HYO_H
#define HYO_H
#include <stdint.h>

#define HYO_MAX 240   /* 1 文の音素の上限 */
#define HYO_RING 512
#define HYO_K 5       /* 1 音素の区間の上限 */
#define HYO_HISS 8

typedef struct { uint8_t p, a, pg, ag; } hyo_tone;   /* 周期の波形、息の波形、それぞれの大きさ */

typedef struct {
  const uint8_t *mask, *rule, *blind, *tree[3], *wave, *hiss;
  uint8_t split, rules, blinds, len, slen, k, loud, pb, ab, depth;   /* split なら、音色の木は区間ごとに引く */
  int n, at, t, end, begin;                  /* 音素の数、今の音素、時刻 (標本) */
  hyo_tone tone[HYO_MAX][HYO_K];
  uint8_t dur[HYO_MAX], pit[HYO_MAX][3];
  uint32_t phase, rnd;
  uint16_t inc;                              /* 1 標本に進む位相 (65536 = 1 周期) */
  int next_hiss;
  int32_t ring[HYO_RING];
} hyo;

static int hyo_bits(const uint8_t *b, uint32_t *at, int n) {
  int v = 0;
  while (n--) { v = v << 1 | (b[*at >> 3] >> (7 - (*at & 7)) & 1); ++*at; }
  return v;
}

static int hyo_load(hyo *h, const uint8_t *b) {
  const uint8_t *p = b + 21;
  if (b[0] != 'H' || b[1] != 'Y' || b[2] != 'O' || b[3] != '2' || (b[12] & 15) > HYO_K) return -1;
  h->split = b[5]; h->rules = b[6]; h->blinds = b[7]; h->len = b[10]; h->slen = b[11]; h->k = b[12] & 15; h->loud = b[12] >> 4;
  h->pb = b[13] >> 4; h->ab = b[13] & 15; h->depth = b[14] & 15;
  h->mask = p; p += b[4] * 7;
  h->rule = p; p += h->rules * 3;
  h->blind = p; p += h->blinds * 2;
  h->tree[0] = p; p += b[15] | b[16] << 8;
  h->tree[1] = p; p += b[17] | b[18] << 8;
  h->tree[2] = p; p += b[19] | b[20] << 8;
  h->wave = p; p += ((b[8] ? b[8] : 256) * h->len * h->depth + 7) / 8;
  h->hiss = p;
  return 0;
}

/* 木をたどり、葉の中身が始まるビットの位置を返す。「いいえ」なら「はい」側の枝を読み飛ばす */
static uint32_t hyo_find(const hyo *h, int tree, int width, const uint8_t *ctx) {
  const uint8_t *b = h->tree[tree];
  uint32_t at = 0;
  while (!hyo_bits(b, &at, 1)) {
    int q = hyo_bits(b, &at, 11), slot = q >> 6, arg = q & 63;
    int v = ctx[slot], yes = slot < 5 ? h->mask[arg * 7 + (v >> 3)] >> (v & 7) & 1 : v <= arg;
    for (int open = !yes; open;) {
      if (hyo_bits(b, &at, 1)) { at += width; open--; } else { at += 11; open++; }
    }
  }
  return at;
}

enum { HYO_BOS = 1, HYO_EOS, HYO_SP, HYO_UNK, HYO_PAUSE, HYO_ASK, HYO_CRY };
static int hyo_quiet(int s) { return s == HYO_BOS || s == HYO_EOS || (s >= HYO_PAUSE && s <= HYO_CRY); }

/* 高さの番号 (24 で 1 オクターブ、0 が 100 Hz。4 倍に細かくして渡す) を位相の進みに直す */
static uint16_t hyo_freq(int b) {
  static const uint16_t fine[24] = {410,422,434,447,460,474,488,502,517,532,547,564,580,597,615,633,652,671,691,711,732,754,776,799};
  int i = b >> 2, f = b & 3, lo = fine[i % 24] << i / 24, hi = i % 24 == 23 ? 820 << i / 24 : fine[i % 24 + 1] << i / 24;
  return lo + (hi - lo) * f / 4;
}

static int hyo_start(hyo *h, const uint8_t *sym, const uint8_t *pit, int n) {
  uint8_t s[HYO_MAX], v[HYO_MAX], cut[HYO_MAX + 1], ctx[18];
  int m = 0, i, j, ask = 0, fell = 0, core = 0, from = 0, pfrom = 0;
  cut[0] = 0;
  for (i = 0; i < n; i++) {
    if (sym[i] == HYO_SP) { cut[m] = 1; continue; }
    if (m == HYO_MAX) return -1;
    s[m] = sym[i]; v[m] = pit[i]; cut[++m] = 0;
    if (sym[i] == HYO_ASK) ask = 1;
  }
  for (i = 0; i < m; i++)
    for (j = 0; j < h->rules; j++) {
      const uint8_t *r = h->rule + j * 3;
      if (s[i] == r[0] && (r[1] == 255 || (i + 1 < m && s[i + 1] == r[1]))) { s[i] = r[2]; break; }
    }
  h->n = m;
  for (i = 0; i < m; i++) {
    int q = hyo_quiet(s[i]), edge = i && (q || hyo_quiet(s[i - 1])), down = i && v[i - 1] == 3 && v[i] != 3, to = 0, pto = 0;
    if (i) {
      int c = edge || cut[i];
      from = c ? 0 : from + 1;
      pfrom = edge ? 0 : pfrom + 1;
      fell = q ? 0 : fell + down;
      core = c ? 0 : down ? 1 : core ? core + 1 : 0;
    }
    if (!q) {
      for (j = i; j + 1 < m && !hyo_quiet(s[j + 1]) && !cut[j + 1]; j++) to++;
      for (j = i; j + 1 < m && !hyo_quiet(s[j + 1]); j++) pto++;
    }
    for (j = -2; j <= 2; j++) { int k = i + j; ctx[j + 2] = s[k < 0 ? 0 : k >= m ? m - 1 : k]; }
    for (j = 0; j < h->blinds; j++)
      if (h->blind[2 * j] == s[i]) for (int k = 0; k < 5; k++) if (h->blind[2 * j + 1] >> k & 1) ctx[k] = HYO_UNK;
#define CAP(x, c) (uint8_t)((x) < (c) ? (x) : (c))
    ctx[5] = v[i]; ctx[6] = v[i ? i - 1 : 0]; ctx[7] = v[i + 1 < m ? i + 1 : i];
    ctx[8] = CAP(i, 31); ctx[9] = CAP(m - 1 - i, 31); ctx[10] = CAP(from, 15); ctx[11] = CAP(to, 15);
    ctx[12] = CAP(pfrom, 31); ctx[13] = CAP(pto, 31); ctx[14] = CAP(fell, 7); ctx[15] = CAP(core, 15); ctx[16] = ask;
    int one = h->pb + h->ab + 2 * h->loud;
    uint32_t x = 0;
    for (j = 0; j < h->k; j++) {
      ctx[17] = j;
      if (!j || h->split) x = hyo_find(h, 0, h->split ? one : h->k * one, ctx);
      hyo_tone *o = &h->tone[i][j];
      o->p = hyo_bits(h->tree[0], &x, h->pb); o->a = hyo_bits(h->tree[0], &x, h->ab);
      o->pg = hyo_bits(h->tree[0], &x, h->loud); o->ag = hyo_bits(h->tree[0], &x, h->loud);
    }
    x = hyo_find(h, 1, 7, ctx);
    h->dur[i] = hyo_bits(h->tree[1], &x, 7);
    x = hyo_find(h, 2, 18, ctx);
    for (j = 0; j < 3; j++) h->pit[i][j] = hyo_bits(h->tree[2], &x, 6) * 4;
  }
  for (i = 0; i + 1 < m; i++) h->pit[i][2] = h->pit[i + 1][0] = (h->pit[i][2] + h->pit[i + 1][0]) / 2;
  h->at = -1; h->end = h->begin = h->t = 0; h->phase = 0; h->rnd = 0x2545F491; h->next_hiss = 0;
  for (i = 0; i < HYO_RING; i++) h->ring[i] = 0;
  return 0;
}

/* 大きさの番号 g を倍率に直す。0 は無音。5 ビットなら 1 段 2 dB、4 ビットなら 1 段 3 dB で、いちばん上が 28000 */
static int32_t hyo_gain(const hyo *h, int g) {
  static const int32_t m[5] = {28000, 22224, 17639, 28000, 19799};
  int d = (1 << h->loud) - 1 - g, n = h->loud == 5 ? 3 : 2;
  return g ? m[(n == 3 ? 0 : 3) + d % n] >> d / n : 0;
}

/* 左右対称の波形 (表の i 番目) を、中心を c + f/256 標本に置いて足す */
static void hyo_put(hyo *h, const uint8_t *table, int i, int len, int c, int f, int32_t g) {
  uint32_t at = (uint32_t)i * len * h->depth;
  int up = 8 - h->depth;
  int32_t a = g * (256 - f) >> 8, b = g * f >> 8;
  for (int k = 0; k < len; k++) {
    int32_t w = (int8_t)(hyo_bits(table, &at, h->depth) << up), x = w * a, y = w * b;
    h->ring[(c + k) & (HYO_RING - 1)] += x;
    h->ring[(c + k + 1) & (HYO_RING - 1)] += y;
    if (k) { h->ring[(c - k) & (HYO_RING - 1)] += x; h->ring[(c - k + 1) & (HYO_RING - 1)] += y; }
  }
}

/* 次の標本。終わりなら 0 を返し *done を 1 にする */
static int16_t hyo_next(hyo *h, int *done) {
  int c = h->t + 128, i;                 /* 波形の中心は 128 標本先に置く */
  while (c >= h->end && h->at + 1 < h->n) { h->at++; h->begin = h->end; h->end += h->dur[h->at] * 64; }
  *done = h->t >= h->end;
  if (c < h->end) {
    int d = h->end - h->begin, u = (c - h->begin) * 2 * h->k, x;  /* 区間の中心は d の (2j+1)/(2k) */
    int i0 = h->at, k0, i1, k1, a;
    if ((h->t & 15) == 0 || c == h->begin) {
      const uint8_t *p = h->pit[h->at];
      int r = (c - h->begin) * 512 / d, j = r >> 8;
      h->inc = hyo_freq(p[j] + (((p[j + 1] - p[j]) * (r & 255)) / 256));
    }
    h->phase += h->inc;
    if (h->phase >= 65536 || h->t == h->next_hiss) {
      x = u - d;
      if (x < 0) {
        int q = i0 - 1;
        while (q >= 0 && !h->dur[q]) q--;
        k1 = 0; i1 = i0;
        if (q < 0) { i0 = i1; k0 = 0; a = 0; }
        else { int e = h->dur[q] * 64; i0 = q; k0 = h->k - 1; a = (x + d + e) * 256 / (d + e); }
      } else {
        k0 = x / (2 * d); a = (x - k0 * 2 * d) * 128 / d; k1 = k0 + 1; i1 = i0;
        if (k1 == h->k) {
          int q = i0 + 1;
          while (q < h->n && !h->dur[q]) q++;
          k1 = 0; i1 = q;
          if (q == h->n) { i1 = i0; k1 = k0; }
          else { int e = h->dur[q] * 64; a = (x - k0 * 2 * d) * 256 / (d + e); }
        }
      }
      const hyo_tone *L = &h->tone[i0][k0], *R = &h->tone[i1][k1];
      if (h->phase >= 65536) {
        h->phase -= 65536;
        int f = 256 - (int)(h->phase * 256 / h->inc);       /* 標本の間のどこで 1 周したか */
        if (f > 255) f = 255;
        if (f < 0) f = 0;
        for (i = 0; i < 2; i++) {
          const hyo_tone *q = i ? R : L;
          int32_t z = hyo_gain(h, q->pg) * (i ? a : 256 - a) >> 8;
          if (z) hyo_put(h, h->wave, q->p, h->len, c - 1, f, z);
        }
      }
      if (h->t == h->next_hiss) {
        h->rnd ^= h->rnd << 13; h->rnd ^= h->rnd >> 17; h->rnd ^= h->rnd << 5;
        const hyo_tone *q = (int)(h->rnd >> 8 & 255) < a ? R : L;
        int32_t z = hyo_gain(h, q->ag);
        if (z) hyo_put(h, h->hiss, q->a, h->slen, c + (h->rnd >> 16 & (HYO_HISS - 1)), 0, h->rnd >> 20 & 1 ? z : -z);
        h->next_hiss += HYO_HISS;
      }
    }
  }
  i = h->t++ & (HYO_RING - 1);
  int32_t y = h->ring[i] >> 8;
  h->ring[i] = 0;
  return y > 32767 ? 32767 : y < -32768 ? -32768 : y;
}
#endif
