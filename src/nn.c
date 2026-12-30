/* nn.h の中身。声の形 (K2FN の分離型)、ネットの計算、音の作り方は awa-tts (Apache-2.0) に基づき、C で書き直した。
   awa-tts は 1 文分をまとめて計算する。こちらは決まった大きさの作業領域だけで、前から少しずつ計算する */
#include "nn.h"
#include "kana.h"
#include <math.h>
#include <string.h>

enum { D = 22, EH = 28, DH = 48, CV = 24, CN = 12, ART = 24, PROS = 16, EL = 4, DL = 8, TOKENS = 240, HOP = 256, STEP = 128, NV = 512, NN = 256 };

/* 重みの表。並びと大きさは声ファイルのとおり。値は -15 から 15 で、倍率は全体で 1 つ (0)、列ごと (1)、行ごと (2) */
enum { BASE, IN, EDW, EW1, EW2, DDW, DW1, DW2, GU, GV, POS, OV, ON, LEN, FH, FD, TABLES };
static const struct { uint8_t rows, cols, by; } shape[TABLES] = {
  {36, 1, 0}, {40, D, 1}, {D, 5, 2}, {D, EH, 0}, {EH, D, 1}, {D, 7, 2}, {D, DH, 0}, {DH, D, 1},
  {24, 6, 0}, {6, D, 0}, {4, D, 0}, {D, CV, 1}, {D, CN, 1}, {D, 2, 1}, {D, 3, 1}, {D, 1, 0} };
enum { WEIGHTS = 5812, SCALES = 158 };

/* ネットの 1 段。前後 half * dil 個先まで見るので、その分だけ値を持っておく */
typedef struct { int seen, kept, n; } layer;
enum { RING = (110 + 59) * D };

#define LOUD 29500.0f   /* 出す音の大きさ。awa-tts は 1 文ごとにそろえる。その倍率の、まん中の値 */

typedef struct { int16_t h[D]; uint16_t dur; float bend[3]; } token;
typedef struct { float pitch, z[CV + CN]; } frame;

typedef struct {
  int8_t w[WEIGHTS];
  float scale[SCALES];
  uint16_t at[TABLES], by[TABLES];           /* w と scale の中の、表の始まり */
  float gain[2 * (EL + DL)][D], len0, on0, pitch0, blur[11], mean[CV + CN], glottis[16], bend[PROS][3], len[PROS][2];
  float sine[NV + NV / 4 + 1], mel[NV / 2 + 1];
  /* ここから下は 1 文ごと */
  token tok[TOKENS];
  uint8_t sym[2 * TOKENS], pit[2 * TOKENS];
  layer net[DL];
  float ring[RING], macro[64];
  int tokens, frames, fed, made, cur, off;   /* 音素とフレームの数、ネットに入れた数、出てきた数、入れている音素と、その中の位置 */
  frame out[4];
  int32_t total, sent;
  int step, ready, used, spec;               /* 次の処理の番号、pcm にある数と使った数、tone のフレーム */
  float phase, src[NV], tone[NV], hiss[NN], breath[NN], sum[NV], tmp[NV];
  int16_t pcm[STEP];
  uint8_t talking;
} nn_speaker;

#define W(t) (s->w + s->at[t])
#define BY(t) (s->scale + s->by[t])

typedef char work_is_big_enough[sizeof(nn_speaker) <= NN_SPEAK_WORDS * 4 ? 1 : -1];

/* ---- 小さな数学。libm の sinf や expf は、マイコンでは遅いことがある ---- */

static int down(float x) { int k = (int)x; return k - (x < k); }   /* 小さい側の整数 */

static float quick_exp(float x) {
  int k = down(x * 1.44269504f + 0.5f);
  float r = x - k * 0.69314718f;
  union { uint32_t u; float f; } p = {(uint32_t)(k + 127) << 23};
  return p.f * (1 + r * (1 + r * (0.5f + r * (0.16666667f + r * (0.04166667f + r * 0.00833333f)))));
}

/* 角度は 1 周を NV とした値 */
static void sincos_at(const nn_speaker *s, float x, float *sn, float *cs) {
  int k = down(x);
  float f = x - k;
  const float *p = s->sine + (k & (NV - 1)), *q = p + NV / 4;
  *sn = p[0] + (p[1] - p[0]) * f;
  *cs = q[0] + (q[1] - q[0]) * f;
}

/* n 個の複素数 (実部、虚部の順に並ぶ) のフーリエ変換 */
static void fft(const nn_speaker *s, float *a, int n) {
  for (int i = 1, j = 0; i < n; i++) {
    int b = n >> 1;
    for (; j & b; b >>= 1) j ^= b;
    j ^= b;
    if (i < j) { float r = a[2 * i], m = a[2 * i + 1]; a[2 * i] = a[2 * j]; a[2 * i + 1] = a[2 * j + 1]; a[2 * j] = r; a[2 * j + 1] = m; }
  }
  for (float *p = a; p < a + 2 * n; p += 8) {      /* 最初の 2 回分は掛け算が要らない */
    float ur = p[0] + p[2], ui = p[1] + p[3], vr = p[0] - p[2], vi = p[1] - p[3];
    float xr = p[4] + p[6], xi = p[5] + p[7], yr = p[5] - p[7], yi = p[6] - p[4];
    p[0] = ur + xr; p[1] = ui + xi; p[2] = vr + yr; p[3] = vi + yi;
    p[4] = ur - xr; p[5] = ui - xi; p[6] = vr - yr; p[7] = vi - yi;
  }
  for (int half = 4; half < n; half *= 2)
    for (int j = 0; j < half; j++) {
      float wr = s->sine[j * (NV / 2 / half) + NV / 4], wi = -s->sine[j * (NV / 2 / half)];
      for (int i = j; i < n; i += 2 * half) {
        float *u = a + 2 * i, *v = u + 2 * half, r = v[0] * wr - v[1] * wi, m = v[0] * wi + v[1] * wr;
        v[0] = u[0] - r; v[1] = u[1] - m; u[0] += r; u[1] += m;
      }
    }
}

/* n 個の実数の変換と、その逆。周波数の側は、0 Hz、いちばん上、あとは実部と虚部の順に並べる */
static void to_freq(const nn_speaker *s, float *a, int n) {
  fft(s, a, n / 2);
  float dc = a[0];
  a[0] = dc + a[1]; a[1] = dc - a[1];
  for (int k = 1; k <= n / 4; k++) {
    float *p = a + 2 * k, *q = a + n - 2 * k, wr = s->sine[k * (NV / n) + NV / 4], wi = -s->sine[k * (NV / n)];
    float er = (p[0] + q[0]) / 2, ei = (p[1] - q[1]) / 2, r = (p[1] + q[1]) / 2, m = (q[0] - p[0]) / 2;
    float tr = r * wr - m * wi, ti = r * wi + m * wr;
    p[0] = er + tr; p[1] = ei + ti; q[0] = er - tr; q[1] = ti - ei;
  }
}

static void to_time(const nn_speaker *s, float *a, int n) {
  float dc = a[0], z = 2.0f / n;
  a[0] = (dc + a[1]) / 2; a[1] = -(dc - a[1]) / 2;
  for (int k = 1; k <= n / 4; k++) {
    float *p = a + 2 * k, *q = a + n - 2 * k, wr = s->sine[k * (NV / n) + NV / 4], wi = -s->sine[k * (NV / n)];
    float er = (p[0] + q[0]) / 2, ei = (p[1] - q[1]) / 2, r = (p[0] - q[0]) / 2, m = (p[1] + q[1]) / 2;
    float tr = r * wr + m * wi, ti = m * wr - r * wi;
    p[0] = er - ti; p[1] = -(ei + tr); q[0] = er + ti; q[1] = ei - tr;
  }
  fft(s, a, n / 2);
  for (int i = 0; i < n; i += 2) { a[i] *= z; a[i + 1] *= -z; }
}

/* ---- 声ファイルを開く ---- */

static float half(const uint8_t *p) {
  int v = p[0] | p[1] << 8, e = v >> 10 & 31, m = v & 1023;
  union { uint32_t u; float f; } x = {(uint32_t)(e + 112) << 23 | (uint32_t)m << 13};
  if (!e) x.f = m / 16777216.0f;
  return v >> 15 ? -x.f : x.f;
}

static const uint8_t *small_table(const uint8_t *p, float *out, int n) {
  float z = half(p);
  for (int i = 0; i < n; i++) out[i] = (int8_t)p[2 + i] * z;
  return p + 2 + n;
}

/* 算術符号を戻す。値 -15 から 15 の出やすさは、0 の割合と、離れるほど減る速さの 2 つで決まる */
static void unpack(const uint8_t *p, const uint8_t *end, int8_t *out) {
  const uint32_t one = 1u << 30;
  double zero = 0.05 + p[0] / 255.0 * 0.9, fall = 0.15 + p[1] / 255.0 * 2.5, all = 0;
  uint32_t edge[32] = {0}, lo = 0, hi = one - 1, val = 0;
  int bit = 0, i, k, sum = 0, n[31];
  for (k = 1; k <= 15; k++) all += 2 * exp(-fall * k);
  for (i = 0; i < 31; i++) {
    n[i] = (int)((i == 15 ? zero : (1 - zero) * (exp(-fall * (i < 15 ? 15 - i : i - 15)) / all)) * (16384 - 31) + 0.5);
    if (n[i] < 1) n[i] = 1;
    sum += n[i];
  }
  n[15] += 16384 - sum;
  for (i = 0; i < 31; i++) edge[i + 1] = edge[i] + n[i];
  p += 2;
#define NEXT() (val = val << 1 | (p + (bit >> 3) < end ? p[bit >> 3] >> (7 - (bit & 7)) & 1 : 0), bit++)
  for (i = 0; i < 30; i++) NEXT();
  for (i = 0; i < WEIGHTS; i++) {
    uint64_t range = (uint64_t)hi - lo + 1;
    uint32_t t = (uint32_t)((((uint64_t)val - lo + 1) * 16384 - 1) / range);
    for (k = 0; edge[k + 1] <= t; k++);
    out[i] = k - 15;
    hi = lo + (uint32_t)(range * edge[k + 1] / 16384) - 1;
    lo += (uint32_t)(range * edge[k] / 16384);
    for (;;) {
      uint32_t off = hi < one / 2 ? 0 : lo >= one / 2 ? one / 2 : lo >= one / 4 && hi < one / 4 * 3 ? one / 4 : one;
      if (off == one) break;
      lo = (lo - off) << 1; hi = (hi - off) << 1 | 1; val -= off;
      NEXT();
    }
  }
#undef NEXT
}

int nn_speak_open(void *work, const uint8_t *voice, int size) {
  nn_speaker *s = (nn_speaker *)work;
  const uint8_t *p = voice + 13;
  float tau[2], all = 0, *z = s->scale;
  int w = 0, i, j, k, t;
  (void)sizeof(work_is_big_enough);
  s->talking = 0;
  if (size < 400 || memcmp(voice, "K2FN\1", 5)) return NN_SPEAK_BAD_VOICE;
  s->len0 = half(voice + 5); s->on0 = half(voice + 7); s->pitch0 = half(voice + 9);
  for (i = 0; i < 2; i++) {
    tau[i] = log1pf(expf((int8_t)voice[11 + i] * (4 / 127.0f)));
    tau[i] = tau[i] < 0.15f ? 0.15f : tau[i] > 5 ? 5 : tau[i];
  }
  for (i = 0; i < 11; i++) all += s->blur[i] = i < 5 ? expf((i - 5) / tau[0]) : expf((5 - i) / tau[1]);
  for (i = 0; i < 11; i++) s->blur[i] /= all;
  p = small_table(p, s->mean, CV + CN);
  p = small_table(p, s->glottis, 16);
  p = small_table(p, &s->bend[0][0], PROS * 3);
  p = small_table(p, &s->len[0][0], PROS * 2);
  for (t = 0; t < TABLES; t++) {
    s->at[t] = w; w += shape[t].rows * shape[t].cols;
    s->by[t] = z - s->scale;
    for (i = shape[t].by == 0 ? 1 : shape[t].by == 1 ? shape[t].cols : shape[t].rows; i--;) *z++ = expf((int8_t)*p++ * 0.038f);
  }
  unpack(p, voice + size, s->w);
  /* 出力の倍率と、段ごとの倍率を先に掛けておく */
  for (k = 0; k < CV; k++) BY(OV)[k] *= k ? 1.5f / (1 + 0.25f * k) : 3;
  for (k = 0; k < CN; k++) BY(ON)[k] *= k ? 1.2f / (1 + 0.28f * k) : 2.5f;
  for (i = 0; i < 2 * (EL + DL); i++)
    for (j = 0; j < D; j++) {
      int x = 0;
      for (k = 0; k < 6; k++) x += W(GU)[i * 6 + k] * W(GV)[k * D + j];
      s->gain[i][j] = (i < EL + DL) + x * BY(GU)[0] * BY(GV)[0];
    }
  for (i = 0; i <= NV + NV / 4; i++) s->sine[i] = sinf(6.28318531f / NV * i);
  for (i = 0; i <= NV / 2; i++) s->mel[i] = cosf(3.14159265f * log1pf(12000.0f / 700 / (NV / 2) * i) / log1pf(12000.0f / 700));
  return 0;
}

/* ---- ネット ---- */

static void level(float *v) {
  float e = 0;
  for (int d = 0; d < D; d++) e += v[d] * v[d];
  e = 1 / sqrtf(e / D + 1.2e-7f);
  for (int d = 0; d < D; d++) v[d] *= e;
}

/* i 段めに v を入れ、half * dil 個前の値を v に出す。まだ出せなければ 0。count 個より後は、空を入れて押し出す */
static int push(nn_speaker *s, int i, int decoder, int count, float *v) {
  int dil = 1 << i % 3, half = decoder ? 3 : 2, long_ = 2 * half * dil + 1, short_ = half * dil + 1, h = decoder ? DH : EH, d, j, k;
  int dw = decoder ? DDW : EDW, row = decoder ? EL + i : i, at;
  const int8_t *w1 = W(dw + 1), *w2 = W(dw + 2), *w0 = W(dw);
  const float *z = BY(dw + 2), *g = s->gain[row], *b = s->gain[EL + DL + row];
  layer *l = &s->net[i];
  float *seen = s->ring + l->seen + l->n % long_ * D, *kept = s->ring + l->kept + l->n % short_ * D, mix[D] = {0}, hid[DH] = {0}, add[D] = {0};
  if (l->n < count) {
    float e = 0;
    memcpy(kept, v, D * sizeof(float));
    for (d = 0; d < D; d++) e += v[d] * v[d];
    e = 1 / sqrtf(e / D + 1.2e-7f);
    for (d = 0; d < D; d++) seen[d] = v[d] * e * g[d] + b[d];
  } else memset(seen, 0, D * sizeof(float));
  at = l->n++ - half * dil;
  if (at < 0) return 0;
  for (j = -half; j <= half; j++) {
    k = at + j * dil;
    if (k < 0) continue;
    seen = s->ring + l->seen + k % long_ * D;
    for (d = 0; d < D; d++) mix[d] += seen[d] * w0[d * (2 * half + 1) + j + half];
  }
  for (d = 0; d < D; d++, w1 += h) {
    float x = mix[d] * BY(dw)[d];
    for (j = 0; j < h; j++) hid[j] += x * w1[j];
  }
  for (j = 0; j < h; j++, w2 += D)
    if (hid[j] > 0) for (d = 0; d < D; d++) add[d] += hid[j] * w2[d];
  kept = s->ring + l->kept + at % short_ * D;
  for (d = 0; d < D; d++) v[d] = kept[d] + add[d] * BY(dw + 1)[0] * z[d];
  return 1;
}

static void clear(nn_speaker *s, int layers, int half) {
  for (int i = 0, p = 0; i < layers; i++) {
    int dil = 1 << i % 3;
    s->net[i].seen = p; p += (2 * half * dil + 1) * D;
    s->net[i].kept = p; p += (half * dil + 1) * D;
    s->net[i].n = 0;
  }
}

/* ---- 音素の特徴。学習側 (train/nn/tinyvoice.rb の Features) と同じ値になる ---- */

static int is_break(int p) { return p == 1 || p == 2 || p == 3 || (p >= K_PAUSE && p <= K_CRY); }
static int is_stop(int p) { return p == 2 || (p >= K_PAUSE && p <= K_CRY); }

/* 発音のしかた。子音は、有声か、調音法の欄、調音位置の欄、口蓋化 (2 分の 1 単位) */
static void features_of_sound(int p, float *f) {
  static const uint8_t c[][4] = {
    {0,15,22,0}, {1,15,22,0}, {0,16,21,0}, {1,16,21,0}, {0,15,21,0}, {1,15,21,0}, {1,18,21,0}, {0,16,0,0}, {1,15,20,0}, {0,15,20,0},
    {1,18,20,0}, {1,19,22,2}, {1,19,21,0}, {1,19,20,1}, {0,16,20,0}, {1,17,22,2}, {1,16,20,0}, {0}, {0},
    {0,16,22,2}, {0,17,22,2}, {0,17,21,0}, {0,15,22,2}, {1,15,22,2}, {0,16,22,2}, {1,15,20,2}, {0,15,20,2}, {1,18,20,2}, {1,18,21,2},
    {1,19,21,2}, {0,16,20,2}, {0,15,21,2}, {1,15,21,2}, {0,15,22,1}, {1,15,22,1} };
  static const float vowel[5][5] = {{0,1,0,0,0}, {1,0,1,0,0}, {1,0,0,1,0.7f}, {0,0.3f,1,0,0}, {0,0.3f,0,1,1}};
  float e = 0;
  int i;
  memset(f, 0, ART * sizeof(float));
  if (p < K_PAUSE) { f[0] = 1; if (p >= 1 && p <= 3) f[p] = 1; }
  else if (p <= K_CRY) { f[3] = 1; if (p > K_PAUSE) f[p - K_ASK + 4] = 1; }
  else if (p < K_k) { f[6] = 1; f[p < K_A ? 14 : 7] = 1; memcpy(f + 8, vowel[(p - K_a) % 5], sizeof vowel[0]); }
  else if (p == K_N) { f[13] = f[14] = f[18] = 1; f[22] = 0.5f; f[23] = -1; }
  else if (p == K_cl) { f[13] = f[15] = 1; f[23] = -0.5f; }
  else {
    const uint8_t *q = c[p - K_k];
    f[13] = 1; f[14] = q[0]; f[q[1]] = 1; f[23] = q[3] / 2.0f;
    if (q[2]) f[q[2]] = 1;
  }
  for (i = 0; i < ART; i++) e += f[i] * f[i];
  e = 1 / sqrtf(e);
  for (i = 0; i < ART; i++) f[i] *= e;
}

/* 文の中での位置と、下がり目。falls はここまでの句で下がった回数 */
static void features_of_place(const nn_speaker *s, int i, int from, int to, int falls, int fell, int ask, float *f) {
  int n = s->tokens, p = s->sym[i], next = i + 1 < n ? s->sym[i + 1] : 2, left = n - 1 - i;
  memset(f, 0, PROS * sizeof(float));
  if (!is_break(p)) {
    f[6] = to - from > 1 ? (float)(i - from) / (to - from - 1) : 0;
    f[7] = expf((i + 1 - to) / 2.0f);
    f[8] = falls > 3 ? 1 : falls / 4.0f;
    f[9] = fell && s->pit[i] == 1;
  }
  f[s->pit[i]] = 1;
  f[4] = n > 1 ? (float)i / (n - 1) : 0;
  f[5] = expf(-left / 4.0f);
  f[10] = ask ? 0.2f + 0.8f * expf(-left / 5.0f) : 0;
  f[11] = is_break(p) ? -1 : p >= K_a && p < K_A ? 1 : p == K_N ? 0.5f : (p >= K_A && p < K_k) || p == K_cl ? -0.5f : 0;
  f[12] = ((p >= K_a && p < K_A) || p == K_N) && is_stop(next);
  f[13] = left < 3 && !is_stop(p) && p != 1;
  f[14] = is_stop(p) || p == 1;
  f[15] = p == K_z || p == K_j || p == K_v ? 0.5f : (p >= K_A && p < K_k) || (hyo_dull(p) && p != K_kw && p != K_fy);
}

/* 音素ごとの基本の長さ */
static float base_length(const nn_speaker *s, int p) {
  static const uint8_t from[] = {2, 0, 1, 2, 2, 3, 4, 5, 6, 7, 8, 9, 10, 6, 7, 8, 9, 10};
  static const uint8_t twin[] = {11, 12, 18, 19, 20, 21, 17, 23, 25, 15, 16, 11, 12};  /* ky から gw まで。k から始まる番号 */
  const int8_t *b = W(BASE);
  int x = p < K_k ? b[from[p]] + (p >= K_A ? b[33] : 0) : p < K_ky ? b[p - K_k + 11] : b[twin[p - K_ky]] + b[p < K_kw ? 34 : 35];
  return x * BY(BASE)[0];
}

/* 文を読み、音素ごとの値と長さを決める */
static int read_text(nn_speaker *s, const char *kana) {
  int n = hyo_read(kana, s->sym, s->pit, 2 * TOKENS), i, j, d, from = 0, to = 0, falls = 0, fell = 0, ask = 0, given, rest = NN_SPEAK_PAUSE * NN_SPEAK_RATE / 1000 / HOP;
  size_t end = strlen(kana);
  if (n < 0) return n == -2 ? NN_SPEAK_TOO_LONG : NN_SPEAK_BAD_TEXT;
  while (end && (kana[end - 1] == '\n' || kana[end - 1] == ' ')) end--;
  /* 句点などの無い文では、hyo_read が足す文末の休みを外す */
  if (n > 2 && s->sym[n - 2] == K_PAUSE && !(end >= 3 && !memcmp(kana + end - 3, "。", 3))) { s->sym[n - 2] = 2; s->pit[n - 2] = 0; n--; }
  if (n > TOKENS) return NN_SPEAK_TOO_LONG;
  s->tokens = n;
  for (i = 0; i < n; i++) ask |= s->sym[i] == K_ASK;
  clear(s, EL, 2);
  s->frames = 0;
  for (given = i = 0; i < n; given++) {
    float v[D] = {0};
    if (given < n) {
      float f[ART + PROS];
      int p = s->sym[given];
      if (is_break(p)) { if (p == K_PAUSE) falls = falls > 2 ? falls - 2 : 0; }
      else if (given >= to) { from = to = given; fell = 0; while (to < n && !is_break(s->sym[to])) to++; }
      features_of_sound(p, f);
      features_of_place(s, given, from, to, falls, fell, ask, f + ART);
      if (!is_break(p)) { fell |= s->pit[given] == 3; if (given + 1 == to) falls += fell; }
      for (j = 0; j < ART + PROS; j++) if (f[j] != 0) for (d = 0; d < D; d++) v[d] += f[j] * W(IN)[j * D + d];
      for (d = 0; d < D; d++) v[d] *= BY(IN)[d];
      level(v);
      /* 長さと抑揚のうち、特徴から直接決まる分 */
      token *t = &s->tok[given];
      float x[2] = {base_length(s, p) + s->len0, s->on0};
      memset(t->bend, 0, sizeof t->bend);
      for (j = 0; j < PROS; j++) {
        float y = f[ART + j];
        for (d = 0; d < 2; d++) x[d] += y * s->len[j][d];
        for (d = 0; d < 3; d++) t->bend[d] += y * s->bend[j][d];
      }
      memcpy(t->h, x, sizeof x);
    }
    for (j = 0; j < EL && push(s, j, 0, n, v); j++);
    if (j < EL) continue;
    token *t = &s->tok[i];
    int p = s->sym[i++];
    float x[2];
    level(v);
    memcpy(x, t->h, sizeof x);
    for (d = 0; d < D; d++) {
      for (j = 0; j < 2; j++) x[j] += v[d] * W(LEN)[d * 2 + j] * BY(LEN)[j];
      for (j = 0; j < 3; j++) t->bend[j] += v[d] * W(FH)[d * 3 + j] * BY(FH)[j];
      t->h[d] = (int16_t)down(v[d] * 6000 + 0.5f);   /* 揃えた後の値は 4.7 を超えない */
    }
    t->dur = 0;
    if (p == 1 || p == 2 || p >= K_a || x[1] > 0) {
      int len = (int)(expm1f(x[0] < 0 ? 0 : x[0] > 6 ? 6 : x[0]) + 0.5f);
      t->dur = len < 1 ? 1 : len;
    }
    if (p == K_PAUSE && i < n - 1 && t->dur < rest) t->dur = rest;
    s->frames += t->dur;
  }
  return 0;
}

/* 次のフレームの抑揚と音色を作る */
static void make_frame(nn_speaker *s) {
  for (;;) {
    float v[D] = {0}, m = 0;
    int i, j, d, t;
    if (s->fed < s->frames) {
      while (s->off >= s->tok[s->cur].dur) { s->cur++; s->off = 0; }
      const token *k = &s->tok[s->cur];
      int n = k->dur, edge = s->off < n - 1 - s->off ? s->off : n - 1 - s->off;
      float a = (s->off + 0.5f) / n, x[4] = {a, 1 - a, log1pf(n) / 4, (edge > 8 ? 8 : edge) / 8.0f};
      for (d = 0; d < D; d++) {
        for (j = 0; j < 4; j++) v[d] += x[j] * W(POS)[j * D + d];
        v[d] = v[d] * BY(POS)[0] + k->h[d] / 6000.0f;
      }
      level(v);
      m = (1 - a) * (1 - a) * k->bend[0] + 2 * a * (1 - a) * k->bend[1] + a * a * k->bend[2];
      s->off++;
    }
    s->macro[s->fed++ & 63] = m;
    for (i = 0; i < DL && push(s, i, 1, s->frames, v); i++);
    if (i < DL) continue;
    level(v);
    t = s->made++;
    frame *f = &s->out[t & 3];
    f->pitch = s->pitch0;
    for (j = 0; j < 11; j++) if (t + j >= 5) f->pitch += s->macro[(t + j - 5) & 63] * s->blur[j];
    memset(f->z, 0, sizeof f->z);
    for (d = 0; d < D; d++) {
      f->pitch += v[d] * W(FD)[d] * BY(FD)[0];
      for (j = 0; j < CV; j++) f->z[j] += v[d] * W(OV)[d * CV + j];
      for (j = 0; j < CN; j++) f->z[CV + j] += v[d] * W(ON)[d * CN + j];
    }
    for (j = 0; j < CV; j++) f->z[j] = f->z[j] * BY(OV)[j] + s->mean[j];
    for (j = 0; j < CN; j++) f->z[CV + j] = f->z[CV + j] * BY(ON)[j] + s->mean[CV + j];
    return;
  }
}

static const frame *frame_at(nn_speaker *s, int t) {
  if (t >= s->frames) t = s->frames - 1;
  while (s->made <= t) make_frame(s);
  return &s->out[t & 3];
}

/* ---- 音を作る。パルス列と雑音を、フレームごとの音色の形に通して重ねる ---- */

/* 音色の係数から、周波数ごとの倍率 (大きさと、響きがいちばん早く立ち上がる位相) を作る */
static void envelope(const nn_speaker *s, const float *z, int count, const float *glottis, float *a, int n) {
  for (int b = 0; b <= n / 2; b++) {
    float c = s->mel[b * (NV / n)], p = 0, q = 0;
    for (int k = count - 1; k > 0; k--) { float r = z[k] + 2 * c * p - q; q = p; p = r; }
    p = z[0] + c * p - q;
    p = p < -14 ? -14 : p > 6 ? 6 : p;
    if (b == n / 2) a[1] = p; else { a[2 * b] = p; if (b) a[2 * b + 1] = 0; }
  }
  to_time(s, a, n);
  for (int i = 1; i < n / 2; i++) { a[i] *= 2; a[n - i] = 0; }
  if (glottis) for (int i = 1; i <= 16; i++) { float x = glottis[i - 1] / (1 + i / 4.0f); a[i] -= x; a[n - i] += x; }
  to_freq(s, a, n);
  a[0] = quick_exp(a[0]); a[1] = quick_exp(a[1]);
  for (int i = 2; i < n; i += 2) {
    float g = quick_exp(a[i]), sn, cs;
    sincos_at(s, a[i + 1] * (NV / 6.28318531f), &sn, &cs);
    a[i] = g * cs; a[i + 1] = g * sn;
  }
}

/* x を音色 a に通し、sum に足す。窓は、半分ずつずらして重ねると平らになる形で、前と後に 1 回ずつ掛ける */
static void filter(nn_speaker *s, const float *x, const float *a, int n, float *sum) {
  float *y = s->tmp;
#define WINDOW(i) (n == NN ? s->sine[i] : (s->sine[(i) / 2] + s->sine[((i) + 1) / 2]) / 2)
  for (int i = 0; i < n; i++) y[i] = x[i] * WINDOW(i);
  to_freq(s, y, n);
  y[0] *= a[0]; y[1] *= a[1];
  for (int i = 2; i < n; i += 2) {
    float r = y[i], m = y[i + 1];
    y[i] = r * a[i] - m * a[i + 1]; y[i + 1] = r * a[i + 1] + m * a[i];
  }
  to_time(s, y, n);
  for (int i = 0; i < n; i++) sum[i] += y[i] * WINDOW(i);
#undef WINDOW
}

static float hertz(float pitch) { float f = 200 * quick_exp(pitch); return f < 50 ? 50 : f > 1100 ? 1100 : f; }

/* from 番めの標本から STEP 個のパルス列。高さが変わっても角が立たないよう、倍音の数を連続に変える */
static void pulses(nn_speaker *s, float *x, int32_t from) {
  int t = from / HOP;
  if (from < 0 || t >= s->frames) { memset(x, 0, STEP * sizeof(float)); return; }
  float f = hertz(frame_at(s, t)->pitch), g = log1pf(hertz(frame_at(s, t + 1)->pitch) / f - 1) / HOP, up = quick_exp(g);
  f *= quick_exp(g * (from % HOP)) / NN_SPEAK_RATE;
  float h = 0.47f / f, less = 1 / up, loud = sqrtf(2 / h), more = sqrtf(up);
  for (int i = 0; i < STEP; i++, f *= up, h *= less, loud *= more) {
    float n = (float)(int)h, s0, c0, s1, c1;
    s->phase += f;
    if (s->phase >= 1) s->phase -= 1;
    sincos_at(s, s->phase * (NV / 2), &s0, &c0);
    float turn = (n + 0.5f) * s->phase;
    sincos_at(s, (turn - (int)turn) * NV, &s1, &c1);
    x[i] = ((s0 < 1e-6f && s0 > -1e-6f ? n : s1 / (2 * s0) - 0.5f) + (h - n) * (c1 * c0 - s1 * s0)) * loud;
  }
}

/* 雑音。4 つの一様な乱数の和 */
static void noise(const nn_speaker *s, float *x, int32_t from) {
  for (int32_t i = from; i < from + STEP; i++) {
    uint64_t z = (uint64_t)(i + 1) * 0x9E3779B97F4A7C15u;
    z = (z ^ z >> 30) * 0xBF58476D1CE4E5B9u;
    z = (z ^ z >> 27) * 0x94D049BB133111EBu;
    z ^= z >> 31;
    *x++ = i < 0 || i >= s->total ? 0 : ((int16_t)z + (int16_t)(z >> 16) + (int16_t)(z >> 32) + (int16_t)(z >> 48)) * 2.642902e-5f;
  }
}

/* 文の始まりと終わりで、音をなめらかに出し入れする */
static float fade(const nn_speaker *s, int32_t i) {
  float a = s->tok[0].dur * HOP / 4.0f, b = s->tok[s->tokens - 1].dur * HOP / 4.0f, x = (i - a) / a, y = (s->total - b - i) / b, sn, cs;
  x = x < y ? x : y;
  if (x >= 1) return 1;
  if (x <= 0) return 0;
  sincos_at(s, x * (NV / 2), &sn, &cs);
  return 0.5f - 0.5f * cs;
}

/* STEP 個の標本を pcm に作る。最初の 2 回は、重ねる音がまだそろわない */
static void make_sound(nn_speaker *s) {
  int32_t at = (int32_t)(s->step - 2) * STEP;       /* sum の先頭の標本の番号 */
  int i, t = (s->step + 1) / 2, j;
  t = t < s->frames ? t : s->frames - 1;
  memmove(s->src, s->src + STEP, (NV - STEP) * sizeof(float));
  pulses(s, s->src + NV - STEP, at + NV - STEP);
  if (!(s->step & 1)) {
    if (t != s->spec) envelope(s, frame_at(s, t)->z, CV, s->glottis, s->tone, NV);
    s->spec = t;
    filter(s, s->src, s->tone, NV, s->sum);
  }
  memmove(s->hiss, s->hiss + STEP, STEP * sizeof(float));
  noise(s, s->hiss + STEP, at + STEP);
  j = (s->step - 1) / 2;
  if ((s->step & 1) && j < s->frames) envelope(s, frame_at(s, j)->z + CV, CN, 0, s->breath, NN);
  if (s->step) filter(s, s->hiss, s->breath, NN, s->sum);
  s->ready = s->used = 0;
  if (at >= 0)
    for (i = 0; i < STEP; i++) {
      float y = s->sum[i] * fade(s, at + i) * LOUD, x = (fabsf(y) - 26000) / 6700;
      if (x > 0) y = copysignf(26000 + 6700 * x / (1 + x), y);   /* 大きすぎる所は、割れないように丸める */
      s->pcm[s->ready++] = (int16_t)y;
    }
  memmove(s->sum, s->sum + STEP, (NV - STEP) * sizeof(float));
  memset(s->sum + NV - STEP, 0, STEP * sizeof(float));
  s->step++;
}

int32_t nn_speak_say(void *work, const char *kana) {
  nn_speaker *s = (nn_speaker *)work;
  s->talking = 0;
  int bad = read_text(s, kana);
  if (bad) return bad;
  s->total = (int32_t)s->frames * HOP;
  clear(s, DL, 3);
  s->fed = s->made = s->cur = s->off = s->step = s->ready = s->used = 0;
  s->sent = 0; s->spec = -1; s->phase = 0;
  memset(s->src, 0, sizeof s->src);
  memset(s->hiss, 0, sizeof s->hiss);
  memset(s->sum, 0, sizeof s->sum);
  pulses(s, s->src + NV - STEP, 0);                 /* 先の STEP 個。make_sound が送ってから足す */
  s->talking = 1;
  return s->total;
}

int nn_speak_read(void *work, int16_t *pcm, int n) {
  nn_speaker *s = (nn_speaker *)work;
  int i = 0;
  while (s->talking && i < n) {
    if (s->used == s->ready) { make_sound(s); continue; }
    pcm[i++] = s->pcm[s->used++];
    if (++s->sent == s->total) s->talking = 0;
  }
  return i;
}
