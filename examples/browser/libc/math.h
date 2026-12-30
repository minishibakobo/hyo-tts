/* wasm.c のための最小の math.h。計算は JavaScript の Math に頼む */
#ifndef MATH_H
#define MATH_H
#define FROM_JS(name) __attribute__((import_module("Math"), import_name(#name))) double js_##name(double);
FROM_JS(exp) FROM_JS(expm1) FROM_JS(log1p) FROM_JS(sin) FROM_JS(cos)
#define exp js_exp
#define expf(x) ((float)js_exp(x))
#define expm1f(x) ((float)js_expm1(x))
#define log1pf(x) ((float)js_log1p(x))
#define sinf(x) ((float)js_sin(x))
#define cosf(x) ((float)js_cos(x))
#define sqrtf __builtin_sqrtf
#define fabsf __builtin_fabsf
#define copysignf __builtin_copysignf
#endif
