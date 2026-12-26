//
//  ShaderUtils.h
//  VisualMan
//
//  Created by Aadit Bagdi on 4/20/26.
//

#ifndef ShaderUtils_h
#define ShaderUtils_h

#include <metal_stdlib>
using namespace metal;

constant float PI = 3.14159265358979323846;

inline float shaderHash(float2 p) {
  return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

inline float shaderNoise(float2 p) {
  float2 i = floor(p);
  float2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);

  float a = shaderHash(i);
  float b = shaderHash(i + float2(1.0, 0.0));
  float c = shaderHash(i + float2(0.0, 1.0));
  float d = shaderHash(i + float2(1.0, 1.0));

  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

inline half3 hsv2rgb(float h, float s, float v) {
  float3 p = abs(fract(float3(h, h + 2.0 / 3.0, h + 1.0 / 3.0)) * 6.0 - 3.0);
  float3 rgb = v * mix(float3(1.0), clamp(p - 1.0, 0.0, 1.0), s);
  return half3(rgb);
}

inline float3 shaderRand3(float seed) {
  float2 seed2 = float2(seed, seed * 1.371);
  float3 p =
      float3(dot(seed2, float2(127.1, 311.7)), dot(seed2, float2(269.5, 183.3)), dot(seed2, float2(419.2, 371.9)));
  return fract(sin(p) * 43758.5453);
}

inline float2 shaderHash22(float2 p) {
  float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

inline float shaderHash21(float2 p) {
  float3 p3 = fract(float3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

inline float audioEnergy(float bass, float mid, float treble) {
  return (bass + mid + treble) * (1.0 / 3.0);
}

inline float2 normalizedUV(float2 position, float2 viewSize) {
  return (position - viewSize * 0.5) / min(viewSize.x, viewSize.y);
}

inline float shaderFBM(float2 p, int octaves, float2x2 rot = float2x2(1, 0, 0, 1), float2 offset = float2(0)) {
  float value = 0.0;
  float amplitude = 0.5;
  for (int i = 0; i < octaves; i++) {
    value += amplitude * shaderNoise(p);
    p = rot * p * 2.0 + offset;
    amplitude *= 0.5;
  }
  return value;
}

constant float2 SHADER_OS2_GRAD[32] = {
  float2(0.130526192220052, 0.991444861373810),   float2(0.382683432365090, 0.923879532511287),
  float2(0.608761429008721, 0.793353340291235),   float2(0.793353340291235, 0.608761429008721),
  float2(0.923879532511287, 0.382683432365090),   float2(0.991444861373810, 0.130526192220052),
  float2(0.991444861373810, -0.130526192220052),  float2(0.923879532511287, -0.382683432365090),
  float2(0.793353340291235, -0.608761429008721),  float2(0.608761429008721, -0.793353340291235),
  float2(0.382683432365090, -0.923879532511287),  float2(0.130526192220052, -0.991444861373810),
  float2(-0.130526192220052, -0.991444861373810), float2(-0.382683432365090, -0.923879532511287),
  float2(-0.608761429008721, -0.793353340291235), float2(-0.793353340291235, -0.608761429008721),
  float2(-0.923879532511287, -0.382683432365090), float2(-0.991444861373810, -0.130526192220052),
  float2(-0.991444861373810, 0.130526192220052),  float2(-0.923879532511287, 0.382683432365090),
  float2(-0.793353340291235, 0.608761429008721),  float2(-0.608761429008721, 0.793353340291235),
  float2(-0.382683432365090, 0.923879532511287),  float2(-0.130526192220052, 0.991444861373810),
  float2(0.130526192220052, 0.991444861373810),   float2(0.382683432365090, 0.923879532511287),
  float2(0.608761429008721, 0.793353340291235),   float2(0.793353340291235, 0.608761429008721),
  float2(0.923879532511287, 0.382683432365090),   float2(0.991444861373810, 0.130526192220052),
  float2(0.991444861373810, -0.130526192220052),  float2(0.923879532511287, -0.382683432365090),
};

inline int shader_os2_gradIndex(int ix, int iy) {
  int h = ix * 0x27d4eb2d ^ iy * 0x6b8b4567;
  h ^= h >> 15;
  h *= 0x2c1b3c6d;
  h ^= h >> 12;
  h *= 0xd168aaad;
  h ^= h >> 16;
  return h & 31;
}

inline float shader_os2_contrib(int ix, int iy, float dx, float dy) {
  float a = 2.0 / 3.0 - dx * dx - dy * dy;
  if (a <= 0.0) return 0.0;
  float a2 = a * a;
  float2 g = SHADER_OS2_GRAD[shader_os2_gradIndex(ix, iy)];
  return a2 * a2 * (g.x * dx + g.y * dy);
}

inline float shaderSimplex2D(float2 pos) {
  const float SKEW = 0.366025403784439;
  const float UNSKEW = 0.211324865405187;

  float s = (pos.x + pos.y) * SKEW;
  float xs = pos.x + s;
  float ys = pos.y + s;

  int xsb = int(floor(xs));
  int ysb = int(floor(ys));

  float xsi = xs - float(xsb);
  float ysi = ys - float(ysb);

  float ti = float(xsb + ysb) * UNSKEW;
  float dx0 = pos.x - (float(xsb) - ti);
  float dy0 = pos.y - (float(ysb) - ti);

  float value = 0.0;

  value += shader_os2_contrib(xsb, ysb, dx0, dy0);

  value += shader_os2_contrib(xsb + 1, ysb, dx0 - 1.0 + UNSKEW, dy0 + UNSKEW);

  value += shader_os2_contrib(xsb, ysb + 1, dx0 + UNSKEW, dy0 - 1.0 + UNSKEW);

  value += shader_os2_contrib(xsb + 1, ysb + 1, dx0 - 1.0 + 2.0 * UNSKEW, dy0 - 1.0 + 2.0 * UNSKEW);

  if (xsi + ysi > 1.0) {
    value += shader_os2_contrib(xsb + 2, ysb + 1, dx0 - 2.0 + 3.0 * UNSKEW, dy0 - 1.0 + 3.0 * UNSKEW);
    value += shader_os2_contrib(xsb + 1, ysb + 2, dx0 - 1.0 + 3.0 * UNSKEW, dy0 - 2.0 + 3.0 * UNSKEW);
  } else {
    value += shader_os2_contrib(xsb - 1, ysb, dx0 + 1.0 - UNSKEW, dy0 - UNSKEW);
    value += shader_os2_contrib(xsb, ysb - 1, dx0 - UNSKEW, dy0 + 1.0 - UNSKEW);
  }

  return 18.24196194486065 * value;
}

constant float DISH_FILM_DEPTH = 0.12;
constant float DISH_ZOOM = 0.88;
constant float WAVE_REFRACTION = 3e-4;
constant float WAVE_FOCUS = 5e-4;

inline float4 sampleSmoothSurface(texture2d<float, access::sample> surface, sampler s, float2 uv) {
  float2 size = float2(surface.get_width(), surface.get_height());
  float2 grid = uv * size - 0.5;
  float2 corner = floor(grid);
  float2 f = grid - corner;
  float2 g = 1.0 - f;
  float2 w0 = g * g * g / 6.0;
  float2 w1 = (4.0 - 3.0 * f * f * (2.0 - f)) / 6.0;
  float2 w3 = f * f * f / 6.0;
  float2 w2 = 1.0 - w0 - w1 - w3;
  float2 lowWeight = w0 + w1;
  float2 highWeight = w2 + w3;
  float2 low = (corner - 0.5 + w1 / lowWeight) / size;
  float2 high = (corner + 1.5 + w3 / highWeight) / size;
  float4 upper = surface.sample(s, low) * lowWeight.x + surface.sample(s, float2(high.x, low.y)) * highWeight.x;
  float4 lower = surface.sample(s, float2(low.x, high.y)) * lowWeight.x + surface.sample(s, high) * highWeight.x;
  return upper * lowWeight.y + lower * highWeight.y;
}

inline float4 sampleCatmullRom(texture2d<float, access::sample> tex, sampler s, float2 uv, float2 texSize) {
  float2 samplePos = uv * texSize;
  float2 texPos1 = floor(samplePos - 0.5) + 0.5;
  float2 f = samplePos - texPos1;

  float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
  float2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
  float2 w3 = f * f * (-0.5 + 0.5 * f);
  float2 w12 = w1 + w2;
  float2 offset12 = w2 / w12;

  float2 texPos0 = (texPos1 - 1.0) / texSize;
  float2 texPos3 = (texPos1 + 2.0) / texSize;
  float2 texPos12 = (texPos1 + offset12) / texSize;

  float4 result = float4(0.0);
  result += tex.sample(s, float2(texPos0.x, texPos0.y)) * w0.x * w0.y;
  result += tex.sample(s, float2(texPos12.x, texPos0.y)) * w12.x * w0.y;
  result += tex.sample(s, float2(texPos3.x, texPos0.y)) * w3.x * w0.y;
  result += tex.sample(s, float2(texPos0.x, texPos12.y)) * w0.x * w12.y;
  result += tex.sample(s, float2(texPos12.x, texPos12.y)) * w12.x * w12.y;
  result += tex.sample(s, float2(texPos3.x, texPos12.y)) * w3.x * w12.y;
  result += tex.sample(s, float2(texPos0.x, texPos3.y)) * w0.x * w3.y;
  result += tex.sample(s, float2(texPos12.x, texPos3.y)) * w12.x * w3.y;
  result += tex.sample(s, float2(texPos3.x, texPos3.y)) * w3.x * w3.y;
  return result;
}

inline float4 sampleCubic5(texture2d<float, access::sample> tex, sampler s, float2 uv, float2 texSize, float soft) {
  float2 samplePos = uv * texSize;
  float2 texPos1 = floor(samplePos - 0.5) + 0.5;
  float2 f = samplePos - texPos1;
  float third = soft * (1.0 / 3.0);

  float2 w0 = 0.5 * third + f * (-0.5 + f * ((1.0 - 0.5 * soft) + f * (third - 0.5)));
  float2 w1 = (1.0 - third) + f * f * ((1.5 * soft - 2.5) + f * (1.5 - soft));
  float2 w3 = f * f * ((0.5 * soft - 0.5) + f * (0.5 - third));
  float2 w12 = 1.0 - w0 - w3;
  float2 offset12 = (w12 - w1) / w12;

  float2 texPos0 = (texPos1 - 1.0) / texSize;
  float2 texPos3 = (texPos1 + 2.0) / texSize;
  float2 texPos12 = (texPos1 + offset12) / texSize;

  float4 result = float4(0.0);
  result += tex.sample(s, float2(texPos12.x, texPos0.y)) * w12.x * w0.y;
  result += tex.sample(s, float2(texPos0.x, texPos12.y)) * w0.x * w12.y;
  result += tex.sample(s, float2(texPos12.x, texPos12.y)) * w12.x * w12.y;
  result += tex.sample(s, float2(texPos3.x, texPos12.y)) * w3.x * w12.y;
  result += tex.sample(s, float2(texPos12.x, texPos3.y)) * w12.x * w3.y;
  return result / (1.0 - (w0.x + w3.x) * (w0.y + w3.y));
}

#endif
