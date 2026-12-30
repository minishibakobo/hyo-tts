/* 片仮名の読み (UTF-8) を、音素の番号と高さの段の列に直す。train/lib/phones.rb と同じ結果になる。
   ' は下がり目、/ は句の切れ目、_ は休み。文末は 。 か ？ か ！。整数の計算だけ、確保もしない。 */
#ifndef HYO_KANA_H
#define HYO_KANA_H
#include <stdint.h>

/* 音素の番号 (train/lib/phones.rb の SYMS の並び) */
enum { K_PAUSE = 5, K_ASK, K_CRY, K_a, K_i, K_u, K_e, K_o, K_A, K_N = 35, K_cl = 36,
       K_k = 18, K_g, K_s, K_z, K_t, K_d, K_n, K_h, K_b, K_p, K_m, K_y, K_r, K_w, K_f, K_j, K_v,
       K_sh = 37, K_ch, K_ts, K_ky, K_gy, K_hy, K_by, K_py, K_my, K_ny, K_ry, K_fy, K_ty, K_dy, K_kw, K_gw };

typedef struct { uint8_t c, v, pit, sep; } hyo_mora;  /* 子音 (無ければ 0)、母音か ン ッ、段、直後の切れ目 */

/* ァ から ヱ まで。子音 << 3 | 母音 (0 から 4)。5 は ン、6 は ッ、7 は小さい字 */
#define X(c, v) (K_##c << 3 | (v))
#define S(v) ((v) << 3 | 7)
static const uint16_t hyo_kana[] = {
  S(0), 0, S(1), 1, S(2), 2, S(3), 3, S(4), 4, X(k,0), X(g,0), X(k,1), X(g,1), X(k,2), X(g,2), X(k,3), X(g,3), X(k,4), X(g,4),
  X(s,0), X(z,0), X(sh,1), X(j,1), X(s,2), X(z,2), X(s,3), X(z,3), X(s,4), X(z,4), X(t,0), X(d,0), X(ch,1), X(j,1), 6, X(ts,2), X(z,2),
  X(t,3), X(d,3), X(t,4), X(d,4), X(n,0), X(n,1), X(n,2), X(n,3), X(n,4), X(h,0), X(b,0), X(p,0), X(h,1), X(b,1), X(p,1), X(f,2), X(b,2), X(p,2),
  X(h,3), X(b,3), X(p,3), X(h,4), X(b,4), X(p,4), X(m,0), X(m,1), X(m,2), X(m,3), X(m,4), S(5), X(y,0), S(6), X(y,2), S(7), X(y,4),
  X(r,0), X(r,1), X(r,2), X(r,3), X(r,4), S(0), X(w,0), 1, 3, 4, 5, X(v,2) };
#undef X
#undef S

/* 小さい字を前の字に付ける。付かない組なら 0。y は ャュョ なら真 */
static int hyo_join(hyo_mora *m, int v, int y) {
  static const uint8_t pal[] = {K_k, K_ky, K_g, K_gy, K_n, K_ny, K_h, K_hy, K_b, K_by, K_p, K_py, K_m, K_my, K_r, K_ry, K_sh, K_sh, K_j, K_j, K_ch, K_ch};
  static const uint8_t lip[] = {K_f, K_f, K_v, K_v, K_ts, K_ts, 0, K_w, K_k, K_kw, K_g, K_gw};
  int c = m->c, was = m->v - K_a, i;
  if (was == 1 && (y || v == 3)) {
    for (i = 0; i < 22; i += 2) if (pal[i] == c) { m->c = pal[i + 1]; m->v = K_a + v; return 1; }
    if (!c && v == 3) { m->c = K_y; m->v = K_e; return 1; }
  }
  if (was == 2 && !y && v != 2) {
    if (v == 1 && (c == K_s || c == K_z)) { m->v = K_i; return 1; }
    for (i = 0; i < 12; i += 2) if (lip[i] == c) { m->c = lip[i + 1]; m->v = K_a + v; return 1; }
  }
  if (c == K_f && was == 2 && y && v == 2) { m->c = K_fy; return 1; }
  if ((c == K_t || c == K_d) && ((was == 3 && !y && v == 1) || (was == 4 && !y && v == 2) || (was == 3 && y && v == 2))) {
    if (y) m->c = c == K_t ? K_ty : K_dy;
    m->v = K_a + v;
    return 1;
  }
  return 0;
}

static int hyo_dull(int c) { return c && ((c == K_k || c == K_s || c == K_t || c == K_h || c == K_p || c == K_f) || (c >= K_sh && c <= K_ky) || c == K_hy || c == K_py || c == K_fy || c == K_ty || c == K_kw); }
static int hyo_rub(int c) { return c == K_s || c == K_sh || c == K_h || c == K_f || c == K_hy || c == K_fy; }

/* 返り値は音素の数。読めない字があれば -1、長すぎれば -2。sym と pit は max 個まで */
static int hyo_read(const char *t, uint8_t *sym, uint8_t *pit, int max) {
  enum { MANY = 160 };
  static hyo_mora m[MANY + 1];
  int n = 0, head = 0, core = 0, last = K_PAUSE, i, j, o = 0;
  const uint8_t *p = (const uint8_t *)t;
  for (;;) {
    int c = *p, sep = 0, end = 0;
    if (c >= 0xE0) { if (!p[1] || !p[2]) return -1; c = (c & 15) << 12 | (p[1] & 63) << 6 | (p[2] & 63); p += 3; } else if (c) p++;
    if (c == '\'') { core = n - head; continue; }
    if (c == 0xFF1F || c == '?') { last = K_ASK; continue; }
    if (c == '!') { last = K_CRY; continue; }
    if (c == 0x3002) continue;
    if (c == '/') sep = 3; else if (c == '_') sep = K_PAUSE; else if (!c || c == '\n') { sep = last; end = 1; }
    if (sep) {
      int k = n - head;
      if (k) {
        int flat = !core || core == k;
        for (j = 0; j < k; j++) m[head + j].pit = core == 1 && !flat ? !j : j && (flat || j < core);
        if (core == 1 && k == 1) m[head].pit = 1;
        for (j = 0; j < k; j++) m[head + j].pit = !m[head + j].pit ? 1 : j + 1 < k && !m[head + j + 1].pit ? 3 : 2;
        if (core == k) m[n - 1].pit = 3;
        m[n - 1].sep = sep;
      }
      head = n; core = 0;
      if (end) break;
      continue;
    }
    if (n == MANY) return -2;
    m[n].c = m[n].sep = 0;
    if (c == 0x30FC) {                                   /* 長音は前の母音をもう 1 拍 */
      for (j = n - 1; j >= head && (m[j].v < K_a || m[j].v > K_o) && !(j == n - 1 && m[j].v == K_N); j--);
      if (j < head) return -1;
      m[n++].v = m[j].v;
      continue;
    }
    c -= 0x30A1;
    if (c < 0 || c >= (int)(sizeof hyo_kana / 2)) return -1;
    c = hyo_kana[c];
    if ((c & 7) == 7) {
      static const uint8_t tail[] = {0, 1, 2, 3, 4, 0, 2, 4};
      int s = c >> 3;
      if (n > head && !m[n - 1].sep && hyo_join(&m[n - 1], tail[s], s > 4)) continue;
      if (s > 4) return -1;
      c = s;
    }
    m[n].c = c >> 3; c &= 7;
    m[n++].v = c == 5 ? K_N : c == 6 ? K_cl : K_a + c;
  }
  if (!n) return -1;
  /* 無声子音に挟まれた i と u、文末の「ス」の u を、声の無い母音にする。続けては 1 つまで */
  uint8_t mute[MANY + 2] = {0};
#define MAY(i) ((i) < n && (m[i].v == K_i || m[i].v == K_u) && hyo_dull(m[i].c))
#define STOP(i) (m[i].sep >= K_PAUSE)
#define CAN(i) ((i) + 1 >= n || STOP(i) ? m[i].c == K_s && m[i].v == K_u : m[i].pit != 3 && m[(i) + 1].v != K_N && m[(i) + 1].v != K_cl && hyo_dull(m[(i) + 1].c))
  for (i = 0; i < n; i++)
    if (MAY(i) && !(i && mute[i - 1]) && CAN(i)) {
      if (i + 1 < n && !STOP(i) && hyo_rub(m[i + 1].c) && MAY(i + 1) && CAN(i + 1)) mute[++i] = 1; else mute[i] = 1;
    }
#undef MAY
#undef STOP
#undef CAN
#define PUT(s, h) do { if (o == max) return -2; sym[o] = (s); pit[o++] = (h); } while (0)
  PUT(1, 0);
  for (i = 0; i < n; i++) {
    if (m[i].c) PUT(m[i].c, m[i].pit);
    PUT(m[i].v + (mute[i] ? K_A - K_a : 0), m[i].pit);
    if (m[i].sep) PUT(m[i].sep, 0);
  }
  PUT(2, 0);
#undef PUT
  return o;
}
#endif
