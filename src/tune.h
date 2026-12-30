/* 抑揚だけを決める、とても小さなニューラルネット (無くてもよい)。整数だけ、メモリの確保なし。
   文を前からと後ろからの 2 回なぞり、文全体の流れを見て、音素ごとに始め、中、終わりの高さを出す。
   声ファイルの後ろに [重み][重みの長さ 2 バイト]["HYT1"] の形で足す。作り方は tune.rb。
   使い方: 声ファイルを読む時に hyo_tune_find、hyo_start のすぐあとに hyo_tune を呼ぶ */
#ifndef HYO_TUNE_H
#define HYO_TUNE_H
#include "hyo.h"
#define HYO_TUNE_MAX 24 /* 状態の数の上限 */
#define HYO_TUNE_IN 7   /* 段 4 つ、句の始め、句の終わり、疑問文 */

/* 後ろに付いた重みを探す。あれば *size から除いて場所を返し、無ければ 0 */
static const uint8_t *hyo_tune_find(const uint8_t *v, int *size) {
  int n = *size, k;
  if (n < 6 || v[n - 4] != 'H' || v[n - 3] != 'Y' || v[n - 2] != 'T' || v[n - 1] != '1') return 0;
  k = v[n - 6] | v[n - 5] << 8;
  if (k + 6 > n) return 0;
  *size = n - 6 - k;
  if (k < 30 || v[*size] > HYO_TUNE_MAX || v[*size + 1] > 32) return 0; /* 読めない大きさ */
  return v + *size;
}

typedef struct { const uint8_t *w, *scale; int bits; } hyo_net;

/* i 番目の重み */
static int hyo_weight(const hyo_net *t, int i) {
  int at = i * t->bits, v = (t->w[at >> 3] << 8 | t->w[(at >> 3) + 1]) >> (16 - t->bits - (at & 7)) & ((1 << t->bits) - 1);
  return v >> (t->bits - 1) ? v - (1 << t->bits) : v;
}

/* 重み at 番目からの n 個と x の積の和。組 s の倍率を掛け、1024 が 1.0 の値で返す */
static int32_t hyo_dot(const hyo_net *t, int at, const int16_t *x, int n, int s) {
  int32_t a = 0;
  for (int i = 0; i < n; i++) if (x[i]) a += hyo_weight(t, at + i) * x[i];
  return a * t->scale[2 * s] >> t->scale[2 * s + 1];
}

static int hyo_clip(int32_t v, int low) { return v < low ? low : v > 1024 ? 1024 : v; }

static void hyo_tune(hyo *h, const uint8_t *v, const uint8_t *sym, const uint8_t *pit, int n) {
  /* 置き場は、まだ音の入っていない h->ring を借りる。使い終わったら 0 に戻すので、別のメモリは要らない */
  int16_t (*y)[3] = (int16_t (*)[3])h->ring;
  uint8_t *s = (uint8_t *)(y + HYO_MAX), *tone = s + HYO_MAX; /* tone は下 2 ビットが段、4 は前との間が句の切れ目 */
  typedef char hyo_tune_fits[sizeof h->ring >= HYO_MAX * 8 ? 1 : -1];
  (void)sizeof(hyo_tune_fits);
  hyo_net t;
  int H = v[0], E = v[1], gates = v[2] >> 7 ? 3 : 2, X = E + HYO_TUNE_IN, m = 0, i, j, k, d, o, ask = 0, last = -1;
  const uint8_t *seen = v + 4, *out = v + 12;
  int used = 0, slot[64], gate = H * X + H * H + H, cell, tail;
  t.bits = v[2] & 127; t.scale = v + 24; t.w = t.scale + 2 * (4 * gates + 2);
  for (i = 0; i < 64; i++) slot[i] = seen[i >> 3] >> (i & 7) & 1 ? used++ : 0;
  cell = used * E; tail = cell + 2 * gates * gate;
  int cut = 0;
  for (i = 0; i < n; i++) {
    if (sym[i] == HYO_SP) { cut = 4; continue; }
    s[m] = sym[i]; tone[m++] = (pit[i] & 3) | cut; cut = 0;
    if (sym[i] == HYO_ASK) ask = 1;
  }
  for (d = 0; d < 2; d++) {
    int16_t a[2 * HYO_TUNE_MAX + 32] = {0}, *x = a, st[HYO_TUNE_MAX] = {0}, part[HYO_TUNE_MAX + 1];
    for (k = 0; k < m; k++) {
      int g[3][HYO_TUNE_MAX], at = cell + d * gates * gate, sc = 1 + d * gates * 2;
      i = d ? m - 1 - k : k;
      for (j = 0; j < E; j++) x[j] = hyo_weight(&t, slot[s[i]] * E + j) * 1024 * t.scale[0] >> t.scale[1];
      for (j = 0; j < HYO_TUNE_IN; j++) x[E + j] = 0;
      x[E + (tone[i] & 3)] = 1024;
      int q = hyo_quiet(s[i]);
      if (!i || q || hyo_quiet(s[i - 1]) || tone[i] >> 2) x[E + 4] = 1024;
      if (i + 1 >= m || q || hyo_quiet(s[i + 1]) || tone[i + 1] >> 2) x[E + 5] = 1024;
      if (ask) x[E + 6] = 1024;
      for (j = 0; j < H; j++) part[j] = st[j];
      part[H] = 1024;
      for (int c = 0; c < gates; c++, at += gate, sc += 2) {
        int end = c == gates - 1;
        for (j = 0; j < H; j++) {
          int32_t z = hyo_dot(&t, at + j * X, x, X, sc) + hyo_dot(&t, at + H * X + j * H, part, H, sc + 1)
                    + (hyo_weight(&t, at + H * X + H * H + j) * 1024 * t.scale[2 * sc + 2] >> t.scale[2 * sc + 3]);
          g[c][j] = end ? hyo_clip(z, -1024) : hyo_clip((z >> 2) + 512, 0);
        }
        if (c == 1 && !end) for (j = 0; j < H; j++) part[j] = (g[1][j] * st[j] + 512) >> 10;
      }
      for (j = 0; j < H; j++) st[j] += (g[0][j] * (g[gates - 1][j] - st[j]) + 512) >> 10;
      for (o = 0; o < 3; o++) {
        int row = tail + o * (2 * H + X), sl = 4 * gates + 1;
        if (!d) y[i][o] = hyo_dot(&t, row + 2 * H, x, X, sl) + (hyo_weight(&t, tail + 3 * (2 * H + X) + o) * 1024 * t.scale[2 * sl] >> t.scale[2 * sl + 1]);
        y[i][o] += hyo_dot(&t, row + d * H, st, H, sl);
      }
    }
  }
  /* 長さの無い音は飛ばして、となりどうしの端の高さをそろえる */
  for (i = 0; i < m; i++) {
    for (o = 0; o < 3; o++) {
      int gain = (int16_t)(out[4 * o] | out[4 * o + 1] << 8), mid = (int16_t)(out[4 * o + 2] | out[4 * o + 3] << 8);
      int32_t p = (mid + (y[i][o] * gain >> 10) + 8) >> 4;
      h->pit[i][o] = p < 0 ? 0 : p > 252 ? 252 : p;
    }
    if (!h->dur[i]) continue;
    if (last >= 0) h->pit[last][2] = h->pit[i][0] = (h->pit[last][2] + h->pit[i][0]) / 2;
    last = i;
  }
  for (i = 0; i < HYO_RING; i++) h->ring[i] = 0;
}
#endif
