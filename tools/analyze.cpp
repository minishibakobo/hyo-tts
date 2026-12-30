// 録音 1 本を、フレームごとの高さ、周期成分、息の成分に分ける。分析は WORLD (修正 BSD ライセンス) に任せる。
// 使い方: analyze 周期の点(Hz,カンマ区切り) 息の点 最低の高さ 最高の高さ 刻み(ms) < 16 bit 16 kHz の標本 > float の列
//   1 フレームは [log(Hz/200)、声があれば 1、周期成分の対数振幅 × 点の数、息の対数振幅 × 点の数]
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "world/cheaptrick.h"
#include "world/d4c.h"
#include "world/harvest.h"
#include "world/stonemask.h"

static std::vector<double> list(const char *s) {
  std::vector<double> v;
  for (char *e; *s; s = *e ? e + 1 : e) v.push_back(strtod(s, &e));
  return v;
}

int main(int argc, char **argv) {
  if (argc != 6) return 1;
  const int fs = 16000;
  auto hv = list(argv[1]), hn = list(argv[2]);
  std::vector<double> x;
  for (int16_t s; fread(&s, 2, 1, stdin) == 1;) x.push_back(s / 32768.0);
  HarvestOption ho; InitializeHarvestOption(&ho);
  ho.f0_floor = atof(argv[3]); ho.f0_ceil = atof(argv[4]); ho.frame_period = atof(argv[5]);
  int n = GetSamplesForHarvest(fs, (int)x.size(), ho.frame_period);
  std::vector<double> f0(n), t(n), f1(n);
  Harvest(x.data(), (int)x.size(), fs, &ho, t.data(), f0.data());
  StoneMask(x.data(), (int)x.size(), fs, t.data(), f0.data(), n, f1.data());
  CheapTrickOption co; InitializeCheapTrickOption(fs, &co);
  co.f0_floor = ho.f0_floor; co.fft_size = GetFFTSizeForCheapTrick(fs, &co);
  int bins = co.fft_size / 2 + 1;
  std::vector<double> sp((size_t)n * bins), ap((size_t)n * bins);
  std::vector<double *> ps(n), pa(n);
  for (int i = 0; i < n; i++) { ps[i] = &sp[(size_t)i * bins]; pa[i] = &ap[(size_t)i * bins]; }
  CheapTrick(x.data(), (int)x.size(), fs, t.data(), f1.data(), n, &co, ps.data());
  D4COption d; InitializeD4COption(&d);
  D4C(x.data(), (int)x.size(), fs, t.data(), f1.data(), n, co.fft_size, &d, pa.data());
  // 声のない所の高さは、前後の声のある所から直線でつなぐ
  std::vector<float> lf(n);
  int last = -1;
  for (int i = 0; i <= n; i++) {
    if (i < n && f1[i] <= 0) continue;
    double b = i < n ? log(f1[i] / 200) : last >= 0 ? log(f1[last] / 200) : 0, a = last >= 0 ? log(f1[last] / 200) : b;
    for (int k = last + 1; k < i; k++) lf[k] = (float)(a + (b - a) * (k - last) / (i - last));
    if (i < n) lf[i] = (float)b;
    last = i;
  }
  for (int i = 0; i < n; i++) {
    std::vector<float> o{lf[i], f1[i] > 0 ? 1.f : 0.f};
    for (int p = 0; p < 2; p++)
      for (double h : p ? hn : hv) {
        double at = h * co.fft_size / fs; int k = (int)at; if (k > bins - 2) k = bins - 2; double r = at - k;
        double s = (1 - r) * log(ps[i][k] + 1e-16) + r * log(ps[i][k + 1] + 1e-16);
        double a = (1 - r) * pa[i][k] + r * pa[i][k + 1]; a *= a;
        if (f1[i] <= 0) a = 1;
        o.push_back((float)(0.5 * (s + log((p ? a : 1 - a) + 1e-9))));
      }
    fwrite(o.data(), 4, o.size(), stdout);
  }
}
