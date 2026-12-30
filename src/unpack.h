/* 算術符号で詰めた声ファイル (HYO3) を、hyo_load が読む形 (HYO2) に戻す。起動時に 1 回だけ使う。
   train/lib/squeeze.rb と同じ順、同じ見当の付け方で 1 ビットずつ読む。整数の計算だけ。 */
#ifndef HYO_UNPACK_H
#define HYO_UNPACK_H
#include <stdint.h>
#ifndef __wasm__
#include <string.h>
#endif

typedef struct { uint16_t p, n; } hyo_odds;
typedef struct {
  const uint8_t *in, *stop;
  uint8_t *out;
  uint32_t range, code, at, room;             /* at は書く位置、room は書ける量 (ビット) */
  hyo_odds mask[2][2], rule[4][256], shape[4][13], slot[3][19][32], slots[32], arg[3][64], args[5][64], limit[18][32], limits[32];
  hyo_odds zero[2][2][2][2], zero_up[2][9][2][2][2], zero_on[8][2][2][2], gain_new[2][32], new_up[2][9][32], new_on[8][32];
  hyo_odds gain[2][2][11], gain_up[2][9][2][11], gain_on[8][2][11];
  hyo_odds same[2][2], same_at[2][8], before[2][2], before_at[2][8], index[2][256], index_at[2][8][256];
  hyo_odds time[11], pitch[2][11], sample[2][6][11], sample_at[2][64][11], sample_move[2][7][11];
} hyo_unpacker;

/* a, b, c は同じビットの、見方の違う確率。b と c は無ければ 0。出た回数の多いものほど信用して平均する */
static int hyo_u_bit(hyo_unpacker *u, hyo_odds *a, hyo_odds *b, hyo_odds *c) {
  hyo_odds *o[3] = {a, b, c};
  uint32_t sum = 0, all = 0, m;
  for (int i = 0; i < 3; i++) if (o[i]) { uint32_t w = o[i]->n * 5u + 2; sum += o[i]->p * w; all += w; }
  m = (u->range >> 16) * (sum / all);
  int bit = u->code >= m;
  if (bit) { u->code -= m; u->range -= m; } else u->range = m;
  for (int i = 0; i < 3; i++) {
    hyo_odds *q = o[i];
    if (!q) continue;
    uint32_t w = 10u * q->n + 16u, step = (1310720u + w) / (2 * w);
    if (bit) q->p -= q->p * step >> 16; else q->p += (65536u - q->p) * step >> 16;
    if (q->p < 512) q->p = 512;
    if (q->p > 65024) q->p = 65024;
    if (q->n < 24) q->n++;
  }
  while (u->range < 1u << 24) { u->range <<= 8; u->code = u->code << 8 | (u->in < u->stop ? *u->in++ : 0); }
  return bit;
}

#define HYO_AT(i) a + (i), b ? b + (i) : 0, c ? c + (i) : 0
static int hyo_u_tree(hyo_unpacker *u, hyo_odds *a, hyo_odds *b, hyo_odds *c, int n) {
  int at = 1;
  for (int i = 0; i < n; i++) at = at << 1 | hyo_u_bit(u, HYO_AT(at));
  return at - (1 << n);
}

static int hyo_u_near(hyo_unpacker *u, hyo_odds *a, hyo_odds *b, hyo_odds *c) {
  if (!hyo_u_bit(u, HYO_AT(0))) return 0;
  int neg = hyo_u_bit(u, HYO_AT(1)), n = 1;
  while (n < 255 && hyo_u_bit(u, HYO_AT(1 + (n < 9 ? n : 9)))) n++;
  return neg ? -n : n;
}
#undef HYO_AT

static int hyo_u_clip(int v, int n) { return v < -n ? -n : v > n ? n : v; }

static void hyo_u_put(hyo_unpacker *u, int v, int n) {
  if (u->at + n > u->room) { u->at = u->room + 1; return; }   /* 壊れたファイル。あとで見つけて止める */
  while (n--) { u->out[u->at >> 3] |= (v >> n & 1) << (7 - (u->at & 7)); u->at++; }
}

/* out は max バイトあり、0 で埋めておく。返り値は戻した後のバイト数、壊れているか入りきらなければ -1 */
static int hyo_unpack(hyo_unpacker *u, const uint8_t *b, int n, uint8_t *out, int max) {
  if (n < 16 || max < 21 + b[4] * 7 || b[11] > 64 || b[10] > 64 || (b[12] & 15) > 5 || b[12] >> 4 > 5 || (b[14] & 15) > 8 || (b[14] & 15) < 2 || b[4] > 64 || memcmp(b, "HYO3", 4)) return -1;
  int i, j, t, k = b[5] ? 1 : b[12] & 15, loud = b[12] >> 4, pb = b[13] >> 4, ab = b[13] & 15, depth = b[14] & 15, cb = 0;
  hyo_odds *o = u->mask[0];
  for (i = 0; i < (int)((sizeof *u - ((uint8_t *)o - (uint8_t *)u)) / sizeof *o); i++) { o[i].p = 32768; o[i].n = 0; }
  memcpy(out, b, 15); out[3] = '2';
  u->in = b + 15; u->stop = b + n; u->out = out; u->at = 21 * 8; u->room = max * 8u; u->range = 0xFFFFFFFF; u->code = 0;
  for (i = 0; i < 4; i++) u->code = u->code << 8 | (u->in < u->stop ? *u->in++ : 0);
  while (1 << cb < b[4]) cb++;
  uint8_t row[56] = {0};
  for (i = 0; i < b[4]; i++)
    for (j = 0, t = 0; j < 56; j++) { t = row[j] = hyo_u_bit(u, &u->mask[t][row[j]], 0, 0); out[21 + i * 7 + (j >> 3)] |= t << (j & 7); }
  u->at += b[4] * 56;
  for (i = 0; i < b[6]; i++) for (j = 0; j < 3; j++) hyo_u_put(u, hyo_u_tree(u, u->rule[j], 0, 0, 8), 8);
  for (i = 0; i < b[7] * 2; i++) hyo_u_put(u, hyo_u_tree(u, u->rule[3], 0, 0, 8), 8);
  for (t = 0; t < 3; t++) {
    uint8_t last[8][4] = {{0}}, now[8][4], parent[64], old[3] = {0};
    uint32_t begin = u->at;
    int open = 1;                              /* まだ読んでいない枝の数。parent と level は枝ごとに覚える */
    uint8_t level[64];
    parent[0] = 18; level[0] = 0;
    while (open) {
      if (u->at > u->room) return -1;
      int up = parent[--open], d = level[open];
      if (!hyo_u_bit(u, &u->shape[t][d < 12 ? d : 12], &u->shape[3][d < 12 ? d : 12], 0)) {
        int slot = hyo_u_tree(u, u->slot[t][up], u->slots, 0, 5), arg = 0;
        if (slot > 17) return -1;
        arg = slot < 5 ? hyo_u_tree(u, u->arg[t], u->args[slot], 0, cb) : hyo_u_tree(u, u->limit[slot], u->limits, 0, 5);
        hyo_u_put(u, slot << 6 | arg, 12);
        if (open > 61) return -1;
        parent[open] = parent[open + 1] = slot; level[open] = level[open + 1] = d + 1; open += 2;
        continue;
      }
      hyo_u_put(u, 1, 1);
      if (t == 1) { old[0] = (old[0] + hyo_u_near(u, u->time, 0, 0)) & 127; hyo_u_put(u, old[0], 7); }
      if (t == 2) for (j = 0; j < 3; j++) { old[j] = (j ? old[j - 1] : old[0]) + hyo_u_near(u, u->pitch[j > 0], 0, 0); old[j] &= 63; hyo_u_put(u, old[j], 6); }
      if (t) continue;
      for (j = 0; j < k; j++) {
        const uint8_t *ref = j ? now[j - 1] : last[0];
        int side = j > 0;
        for (i = 0; i < 2; i++) {
          int f = 2 + i, v = 0, had = ref[f] != 0, on = i ? now[j][2] != 0 : 1, up = hyo_u_clip(last[j][f] - ref[f], 4) + 4, g = now[j][2] >> 2;
          if (!hyo_u_bit(u, &u->zero[i][side][had][on], &u->zero_up[i][up][side][had][on], i ? &u->zero_on[g][side][had][on] : 0))
            v = had ? ref[f] + hyo_u_near(u, u->gain[i][side], u->gain_up[i][up][side], i ? u->gain_on[g][side] : 0)
                    : hyo_u_tree(u, u->gain_new[i], u->new_up[i][up], i ? u->new_on[g] : 0, loud);
          now[j][f] = v < 0 ? 0 : v >> loud ? (1 << loud) - 1 : v;
        }
        for (i = 0; i < 2; i++) {
          int v = ref[i];
          if (now[j][2 + i] && hyo_u_bit(u, &u->same[i][side], &u->same_at[i][j], 0)) {
            v = last[j][i];
            if (last[j][i] == ref[i] || hyo_u_bit(u, &u->before[i][side], &u->before_at[i][j], 0)) v = hyo_u_tree(u, u->index[i], u->index_at[i][j], 0, i ? ab : pb);
          }
          now[j][i] = v;
        }
        hyo_u_put(u, now[j][0], pb); hyo_u_put(u, now[j][1], ab); hyo_u_put(u, now[j][2], loud); hyo_u_put(u, now[j][3], loud);
      }
      memcpy(last, now, sizeof last);
    }
    u->at = (u->at + 7) & ~7u;
    i = (u->at - begin) >> 3;
    out[15 + 2 * t] = i & 255; out[16 + 2 * t] = i >> 8;
  }
  for (t = 0; t < 2; t++) {
    int count = b[8 + t] ? b[8 + t] : 256, len = b[10 + t], top = 1 << (depth - 1);
    for (i = 0; i < count; i++) {
      int a = 0, c = 0;
      for (j = 0; j < len; j++) {
        int g = j < 2 ? a : a * 2 - c, x = j / 3;
        g = g < -top ? -top : g >= top ? top - 1 : g;
        x = hyo_u_near(u, u->sample[t][x < 5 ? x : 5], u->sample_at[t][j], u->sample_move[t][hyo_u_clip(a - c, 3) + 3]);
        c = a; a = g + x;
        hyo_u_put(u, a & (2 * top - 1), depth);
      }
    }
    u->at = (u->at + 7) & ~7u;
  }
  return u->at > u->room ? -1 : (int)(u->at >> 3);
}
#endif
