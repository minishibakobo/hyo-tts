/* 抑揚 (音素ごとの始め、中、終わりの高さ) を決める小さなニューラルネットを学習する。CPU だけで、数十秒で終わる。
   使い方: tune データの前半の名前 状態の数 音素を表す数の数 重みのビット数 回数 乱数の種 書き出し先 [忘れる門 0/1] [0]
   [学習の速さ] データは tune.rb が units から作る。形は、文を前からと後ろからなぞる GRU 2 本と、線形の出力。
   整数で動かしやすいよう、門は x/4+0.5 を 0..1 で切り、値は -1..1 で切る。学習の 1/3 を過ぎたら、
   重みを最後に使うビット数に丸めた値で前向きの計算をし、丸める前の値を直していく */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define MAXN 256
#define PH 64
typedef float f; /* 学習は 32 ビットの浮動小数 */
typedef struct {
  unsigned char c[20];
  f dur, w, p[3];
} U;
typedef struct {
  int n;
  U *u;
} S;
/* 1 文 = 音素の数 (4 バイト) と、音素ごとの U */
static S *load(const char *pre, const char *k, int *cnt) {
  char b[256];
  sprintf(b, "%s-%s.bin", pre, k);
  FILE *fp = fopen(b, "rb");
  S *s = malloc(sizeof(S) * 20000);
  int n, c = 0;
  while (fread(&n, 4, 1, fp) == 1) {
    s[c].n = n;
    s[c].u = malloc(n * sizeof(U));
    fread(s[c].u, sizeof(U), n, fp);
    if (n <= MAXN) c++;
  }
  *cnt = c;
  fclose(fp);
  return s;
}
static int H, E, X, O = 4, NP, reset, mode;
static f *P, *Q, *G, *M, *V; /* 重み、丸めた重み、傾き、Adam の 2 つの平均 */
static int oE, oF, oB, oO, cell;
static int use[PH];
#define NF 7
enum { Z, R, N };
static unsigned rs;
static f rnd() {
  rs = rs * 1664525u + 1013904223u;
  return (rs >> 8) / 16777216.0f;
}
static f gauss() {
  f s = 0;
  for (int i = 0; i < 12; i++) s += rnd();
  return s - 6;
}
static f hs(f x) {
  x = x * 0.25f + 0.5f;
  return x < 0 ? 0 : x > 1 ? 1 : x;
}
static f ht(f x) { return x < -1 ? -1 : x > 1 ? 1 : x; }
/* 切った外側でも、傾きを少しだけ通す。0 だと、いちど外へ出た重みが直らない */
static f leak = 0.02f;
static f dhs(f x) { return fabsf(x) < 2 ? 0.25f : 0.25f * leak; }
static f dht(f x) { return fabsf(x) < 1 ? 1 : leak; }
typedef struct {
  f x[MAXN][64], h[2][MAXN + 1][64], a[2][3][MAXN][64], g[2][3][MAXN][64], y[MAXN][4];
} T;
static void inp(U *u, f *x) {
  for (int i = 0; i < E; i++) x[i] = Q[oE + u->c[2] * E + i];
  f *q = x + E;
  for (int i = 0; i < 4; i++) q[i] = u->c[5] == i;
  q[4] = u->c[10] == 0;
  q[5] = u->c[11] == 0;
  q[6] = u->c[16];
}
/* 1 つの門の重みの並び: 入力 [H][X]、前の状態 [H][H]、下駄 [H] */
static int gs;
static void fwd(S *s, T *t) {
  int n = s->n;
  for (int i = 0; i < n; i++) inp(&s->u[i], t->x[i]);
  for (int d = 0; d < 2; d++) {
    f *C = Q + (d ? oB : oF);
    memset(t->h[d][0], 0, sizeof(f) * H);
    for (int k = 0; k < n; k++) {
      f *x = t->x[d ? n - 1 - k : k], *h = t->h[d][k], *o = t->h[d][k + 1];
      int gi = 0;
      f rh[64];
      for (int j = 0; j < H; j++) rh[j] = h[j];
      for (int g = 0; g < 3; g++) {
        if (g == R && !reset) continue;
        f *W = C + gi * gs;
        gi++;
        for (int j = 0; j < H; j++) {
          f a = W[H * X + H * H + j];
          f *w = W + j * X;
          for (int i = 0; i < X; i++) a += w[i] * x[i];
          w = W + H * X + j * H;
          f *hh = g == N ? rh : h;
          for (int i = 0; i < H; i++) a += w[i] * hh[i];
          t->a[d][g][k][j] = a;
          t->g[d][g][k][j] = g == N ? ht(a) : hs(a);
        }
        if (g == R)
          for (int j = 0; j < H; j++) rh[j] = t->g[d][R][k][j] * h[j];
      }
      for (int j = 0; j < H; j++) {
        f z = t->g[d][Z][k][j];
        o[j] = (1 - z) * h[j] + z * t->g[d][N][k][j];
      }
    }
  }
  f *W = Q + oO;
  int D = 2 * H + X;
  for (int i = 0; i < n; i++)
    for (int o = 0; o < O; o++) {
      f a = W[O * D + o];
      f *w = W + o * D;
      for (int j = 0; j < H; j++) a += w[j] * t->h[0][i + 1][j] + w[H + j] * t->h[1][n - i][j];
      for (int j = 0; j < X; j++) a += w[2 * H + j] * t->x[i][j];
      t->y[i][o] = a;
    }
}
static f mu[4], sd[4];
static f lamd = 0.3f;
/* 誤差の傾きを後ろ向きにたどる。聞こえる所 (長くて大きい音) ほど重く数える */
static double back(S *s, T *t) {
  int n = s->n;
  static f dx[MAXN][64], dh[2][MAXN + 1][64];
  memset(dx, 0, sizeof dx);
  memset(dh, 0, sizeof dh);
  double L = 0;
  f *W = Q + oO, *GW = G + oO;
  int D = 2 * H + X;
  for (int i = 0; i < n; i++)
    for (int o = 0; o < O; o++) {
      U *u = &s->u[i];
      f tr, w;
      if (o < 3) {
        tr = (u->p[o] - mu[o]) / sd[o];
        w = u->w * (o == 1 ? 1 : 0.5f) * 0.5f + 0.01f * (u->dur > 0 && u->p[1] != 0);
      } else {
        if (!mode) continue;
        tr = (logf(1 + u->dur) - mu[3]) / sd[3];
        w = lamd;
      }
      f e = t->y[i][o] - tr;
      L += w * e * e;
      f g = 2 * w * e;
      GW[O * D + o] += g;
      f *w1 = W + o * D, *gw = GW + o * D;
      for (int j = 0; j < H; j++) {
        gw[j] += g * t->h[0][i + 1][j];
        gw[H + j] += g * t->h[1][n - i][j];
        dh[0][i + 1][j] += g * w1[j];
        dh[1][n - i][j] += g * w1[H + j];
      }
      for (int j = 0; j < X; j++) {
        gw[2 * H + j] += g * t->x[i][j];
        dx[i][j] += g * w1[2 * H + j];
      }
    }
  for (int d = 0; d < 2; d++) {
    f *C = Q + (d ? oB : oF), *GC = G + (d ? oB : oF);
    for (int k = n - 1; k >= 0; k--) {
      int xi = d ? n - 1 - k : k;
      f *x = t->x[xi], *h = t->h[d][k], *gd = dh[d][k + 1], *gh = dh[d][k];
      f ga[3][64], rh[64];
      int iN = reset ? 2 : 1;
      for (int j = 0; j < H; j++) {
        f z = t->g[d][Z][k][j], nn = t->g[d][N][k][j];
        ga[Z][j] = gd[j] * (nn - h[j]) * dhs(t->a[d][Z][k][j]);
        ga[N][j] = gd[j] * z * dht(t->a[d][N][k][j]);
        gh[j] += gd[j] * (1 - z);
        rh[j] = reset ? t->g[d][R][k][j] * h[j] : h[j];
      }
      f drh[64] = {0};
      for (int g = 2; g >= 0; g--) {
        if (g == R && !reset) continue;
        int gi = g == N ? iN : g;
        f *Wg = C + gi * gs, *GG = GC + gi * gs;
        if (g == R)
          for (int j = 0; j < H; j++) {
            ga[R][j] = drh[j] * h[j] * dhs(t->a[d][R][k][j]);
            gh[j] += drh[j] * t->g[d][R][k][j];
          }
        f *hh = g == N ? rh : h;
        for (int j = 0; j < H; j++) {
          f a = ga[g][j];
          if (a == 0) continue;
          f *w = Wg + j * X, *q = GG + j * X;
          for (int i = 0; i < X; i++) {
            q[i] += a * x[i];
            dx[xi][i] += a * w[i];
          }
          w = Wg + H * X + j * H;
          q = GG + H * X + j * H;
          for (int i = 0; i < H; i++) {
            q[i] += a * hh[i];
            if (g == N && reset)
              drh[i] += a * w[i];
            else
              gh[i] += a * w[i];
          }
          GG[H * X + H * H + j] += a;
        }
      }
    }
  }
  for (int i = 0; i < n; i++)
    for (int j = 0; j < E; j++) G[oE + s->u[i].c[2] * E + j] += dx[i][j];
  return L;
}
static int seg[64], nseg;
static f scl[64];
static int bits;
/* 組ごとに倍率を 1 つ選び、丸めた誤差がいちばん小さい値で bits ビットに丸める */
static void quant(int on) {
  for (int s = 0; s < nseg; s++) {
    int a = seg[s], b = seg[s + 1];
    if (!on || bits >= 16) {
      memcpy(Q + a, P + a, (b - a) * sizeof(f));
      continue;
    }
    f m = 0;
    double sq = 0;
    int c = 0;
    for (int i = a; i < b; i++) {
      f v = fabsf(P[i]);
      if (v > m) m = v;
      sq += v * v;
      c += v > 0;
    }
    int top = (1 << (bits - 1)) - 1;
    f best = 1e30, bs = 1;
    for (int k = 0; k < 12; k++) {
      f sc = m / top * (1 - 0.06f * k);
      double e = 0;
      for (int i = a; i < b; i++) {
        f v = roundf(P[i] / sc);
        v = v > top ? top : v < -top ? -top : v;
        v = v * sc - P[i];
        e += v * v;
      }
      if (e < best) {
        best = e;
        bs = sc;
      }
    }
    scl[s] = bs;
    for (int i = a; i < b; i++) {
      f v = roundf(P[i] / bs);
      v = v > top ? top : v < -top ? -top : v;
      Q[i] = v * bs;
    }
  }
}
/* 教師の高さとのずれ (半音)、長さのずれ (%)、文の中の抑揚の幅の比 */
static void eval(S *h, int nh, T *t, double *pe, double *de, double *rng, f wide) {
  double e = 0, w = 0, d = 0, dn = 0, va = 0, vb = 0;
  for (int s = 0; s < nh; s++) {
    fwd(&h[s], t);
    int n = h[s].n;
    static f p[MAXN][3];
    int ix[MAXN], m = 0;
    for (int i = 0; i < n; i++) {
      double x = t->y[i][3] * sd[3] + mu[3] - logf(1 + h[s].u[i].dur);
      d += x * x;
      dn++;
      if (h[s].u[i].dur > 0) {
        for (int o = 0; o < 3; o++) p[m][o] = mu[o] + (t->y[i][o] * wide) * sd[o];
        ix[m++] = i;
      }
    }
    for (int i = 0; i + 1 < m; i++) p[i][2] = p[i + 1][0] = (p[i][2] + p[i + 1][0]) / 2;
    double ws = 0, ma = 0, mb = 0;
    for (int i = 0; i < m; i++) {
      U *u = &h[s].u[ix[i]];
      for (int o = 0; o < 3; o++) {
        double c = u->w * (o == 1 ? 1 : 0.5), x = p[i][o] - u->p[o];
        e += c * x * x;
        w += c;
        ws += c;
        ma += c * p[i][o];
        mb += c * u->p[o];
      }
    }
    if (ws > 0) {
      ma /= ws;
      mb /= ws;
      for (int i = 0; i < m; i++) {
        U *u = &h[s].u[ix[i]];
        for (int o = 0; o < 3; o++) {
          double c = u->w * (o == 1 ? 1 : 0.5);
          va += c * (p[i][o] - ma) * (p[i][o] - ma);
          vb += c * (u->p[o] - mb) * (u->p[o] - mb);
        }
      }
    }
  }
  *pe = sqrt(e / w) * 12 / log(2);
  *de = sqrt(d / dn) * 100;
  *rng = sqrt(va / vb);
}
int main(int c, char **v) {
  H = atoi(v[2]);
  E = atoi(v[3]);
  bits = atoi(v[4]);
  int ep = atoi(v[5]);
  rs = atoi(v[6]) * 7919 + 1;
  const char *out = v[7];
  reset = c > 8 ? atoi(v[8]) : 0;
  mode = c > 9 ? atoi(v[9]) : 0;
  f lr0 = c > 10 ? atof(v[10]) : 0.006f;
  int nt, nh;
  S *tr = load(v[1], "train", &nt), *he = load(v[1], "held", &nh);
  X = E + NF;
  gs = H * X + H * H + H;
  int ng = reset ? 3 : 2;
  cell = ng * gs;
  oE = 0;
  oF = PH * E;
  oB = oF + cell;
  oO = oB + cell;
  NP = oO + O * (2 * H + X) + O;
  P = calloc(NP, 4);
  Q = calloc(NP, 4);
  G = calloc(NP, 4);
  M = calloc(NP, 4);
  V = calloc(NP, 4);
  nseg = 0;
  seg[nseg++] = 0;
  for (int d = 0; d < 2; d++)
    for (int g = 0; g < ng; g++) {
      int b = (d ? oB : oF) + g * gs;
      seg[nseg++] = b;
      seg[nseg++] = b + H * X;
    }
  seg[nseg++] = oO;
  seg[nseg] = NP;
  double s1[4] = {0}, s2[4] = {0}, s0[4] = {0};
  for (int s = 0; s < nt; s++)
    for (int i = 0; i < tr[s].n; i++) {
      U *u = &tr[s].u[i];
      use[u->c[2]] = 1;
      for (int o = 0; o < 4; o++) {
        double w = o < 3 ? u->w : 1, x = o < 3 ? u->p[o] : logf(1 + u->dur);
        s0[o] += w;
        s1[o] += w * x;
        s2[o] += w * x * x;
      }
    }
  for (int o = 0; o < 4; o++) {
    mu[o] = s1[o] / s0[o];
    sd[o] = sqrt(s2[o] / s0[o] - mu[o] * mu[o]);
  }
  int nu = 0;
  for (int p = 0; p < PH; p++)
    if (use[p]) {
      nu++;
      for (int i = 0; i < E; i++) P[oE + p * E + i] = gauss() * 0.5f;
    }
  for (int d = 0; d < 2; d++)
    for (int g = 0; g < ng; g++) {
      f *W = P + (d ? oB : oF) + g * gs;
      for (int i = 0; i < H * X; i++) W[i] = gauss() / sqrtf(X);
      for (int i = 0; i < H * H; i++) W[H * X + i] = gauss() / sqrtf(H) * 0.7f;
      for (int j = 0; j < H; j++) W[H * X + H * H + j] = g == 0 ? -1.0f : g == 1 && reset ? 1.0f : 0;
    }
  for (int i = oO; i < NP; i++) P[i] = gauss() * 0.1f;
  T *t = malloc(sizeof(T));
  int step = 0, *ord = malloc(nt * 4);
  for (int i = 0; i < nt; i++) ord[i] = i;
  int B = 16;
  for (int e = 0; e < ep; e++) {
    for (int i = nt - 1; i > 0; i--) {
      int j = rnd() * (i + 1);
      int x = ord[i];
      ord[i] = ord[j];
      ord[j] = x;
    }
    double L = 0;
    int on = e >= ep / 3;
    leak = e < ep * 2 / 3 ? 0.05f : 0.02f;
    for (int b = 0; b < nt; b += B) {
      quant(on);
      memset(G, 0, NP * 4);
      int un = 0;
      for (int k = b; k < b + B && k < nt; k++) {
        fwd(&tr[ord[k]], t);
        L += back(&tr[ord[k]], t);
        un += tr[ord[k]].n;
      }
      step++;
      f lr =
          lr0 * (0.5f + 0.5f * cosf(M_PI * step / (double)(ep * ((nt + B - 1) / B)))) * (step < 100 ? step / 100.0f : 1) + 1e-5f;
      double gn = 0;
      for (int i = 0; i < NP; i++) {
        G[i] /= un;
        gn += G[i] * G[i];
      }
      f cl = gn > 1 ? 1 / sqrt(gn) : 1;
      f b1 = 1 - powf(0.9f, step), b2 = 1 - powf(0.999f, step);
      for (int i = 0; i < NP; i++) {
        f g = G[i] * cl;
        M[i] = 0.9f * M[i] + 0.1f * g;
        V[i] = 0.999f * V[i] + 0.001f * g * g;
        P[i] -= lr * (M[i] / b1) / (sqrtf(V[i] / b2) + 1e-8f);
      }
    }
    if (e % 10 == 9 || e == ep - 1) {
      double a, d, r, a2, d2, r2;
      quant(1);
      eval(he, nh, t, &a, &d, &r, 1);
      eval(tr, nh, t, &a2, &d2, &r2, 1);
      if (e == ep - 1 || getenv("V"))
        printf("%s H%d E%d %dbit reset%d mode%d ep%d 高さ %.3f (学習側 %.3f) 幅%.2f 長さ %.2f (%.2f)  重み %d個 %dB\n", v[1] + 8,
               H, E, bits, reset, mode, e + 1, a, a2, r, d, d2, NP - PH * E + nu * E - (mode ? 0 : 2 * H + X + 1),
               (NP - PH * E + nu * E - (mode ? 0 : 2 * H + X + 1)) * bits / 8);
      fflush(stdout);
    }
  }
  FILE *fp = fopen(out, "wb");
  int hd[8] = {H, E, bits, reset, mode, NP, nseg, 0};
  fwrite(hd, 4, 8, fp);
  fwrite(mu, 4, 4, fp);
  fwrite(sd, 4, 4, fp);
  fwrite(Q, 4, NP, fp);
  fwrite(seg, 4, 64, fp);
  fwrite(scl, 4, 64, fp);
  fwrite(use, 4, PH, fp);
  fclose(fp);
}
