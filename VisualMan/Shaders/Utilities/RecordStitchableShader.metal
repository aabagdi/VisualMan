//
//  RecordStitchableShader.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/9/26.
//

#include <metal_stdlib>
using namespace metal;

#define RECORD_STITCHABLE_SIGNATURE(name)                                                                              \
  half4 name(float2 position, half4 inputColor, float time, float bassLevel, float midLevel, float trebleLevel,        \
             float3 bandTime, float2 viewSize)

[[stitchable]] RECORD_STITCHABLE_SIGNATURE(plasma);
[[stitchable]] RECORD_STITCHABLE_SIGNATURE(julia);
[[stitchable]] RECORD_STITCHABLE_SIGNATURE(metaball);
[[stitchable]] RECORD_STITCHABLE_SIGNATURE(interference);
[[stitchable]] RECORD_STITCHABLE_SIGNATURE(voronoi);
[[stitchable]] RECORD_STITCHABLE_SIGNATURE(auroraBorealis);
[[stitchable]] half4 fireworks(float2 position, half4 color, float time, float bassLevel, float midLevel,
                               float trebleLevel, float peakLevel, float2 viewSize);

constant int recordStitchable [[function_constant(0)]];
enum { recordShaderBars = -1, recordShaderOscilloscope = -2 };

struct RecordStitchableParams {
  float4 audio;
  float4 bandTime;
  float4 viewSizeScale;
  float4 colors[4];
  float data[544];
};

constant float recordBarsPadding = 16.0;
constant float recordBarsSpacing = 2.0;
constant float recordBarsMinHeight = 4.0;

static half3 recordBarColor(int index, int count) {
  float position = float(index) / float(count);
  if (position < 0.33) {
    return half3(position / 0.33, 1.0, 0.0);
  } else if (position < 0.66) {
    return half3(1.0, 1.0 - (position - 0.33) / 0.33 * 0.5, 0.0);
  }
  return half3(1.0, 0.5 - (position - 0.66) / 0.34 * 0.5, 0.0);
}

static half4 recordBars(float2 position, float2 viewSize, float scale, constant float *levels) {
  const int count = 32;
  float barWidth = (viewSize.x - 2.0 * recordBarsPadding - recordBarsSpacing * float(count - 1)) / float(count);
  float pitch = barWidth + recordBarsSpacing;
  int index = clamp(int(floor((position.x - recordBarsPadding + recordBarsSpacing * 0.5) / pitch)), 0, count - 1);
  float height = clamp(levels[index] * viewSize.y * 0.85, recordBarsMinHeight, viewSize.y);
  float2 center = float2(recordBarsPadding + float(index) * pitch + barWidth * 0.5, viewSize.y * 0.5);
  float2 halfSize = float2(barWidth, height) * 0.5;
  float radius = min(barWidth * 0.2077922078, min(halfSize.x, halfSize.y));
  float2 q = abs(position - center) - (halfSize - radius);
  float distance = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
  half coverage = half(saturate(0.5 - distance * scale));
  return half4(recordBarColor(index, count) * coverage, 1.0h);
}

constant int recordScopePoints = 256;
constant float recordScopeGridSpacing = 30.0;
constant float recordScopeAmplitude = 0.4;
constant float recordScopeCurvature = 0.15;
constant float recordScopeScanline = 0.3;
constant float recordScopeVignette = 0.4;
constant float2 recordScopeTrailGlow[5] = { float2(16.0, 0.025), float2(10.0, 0.05), float2(6.0, 0.1), float2(3.0, 0.2),
                                            float2(1.5, 0.4) };
constant float2 recordScopeWaveGlow[5] = { float2(12.0, 0.03), float2(8.0, 0.06), float2(5.0, 0.1), float2(3.0, 0.2),
                                           float2(1.5, 0.9) };

static float recordStrokeCoverage(float distance, float width, float scale) {
  return saturate((width * 0.5 - distance) * scale + 0.5);
}

static float recordScopeDistance(float2 position, float2 viewSize, constant float *points) {
  float stepX = viewSize.x / float(recordScopePoints - 1);
  float centerY = viewSize.y * 0.5;
  float amplitude = viewSize.y * recordScopeAmplitude;
  int first = max(int(floor((position.x - 8.0) / stepX)), 0);
  int last = min(int(ceil((position.x + 8.0) / stepX)), recordScopePoints - 1);
  float best = 1e6;
  for (int i = first; i < last; i++) {
    float2 a = float2(float(i) * stepX, centerY - points[i] * amplitude);
    float2 b = float2(float(i + 1) * stepX, centerY - points[i + 1] * amplitude);
    float2 ab = b - a;
    float t = saturate(dot(position - a, ab) / max(dot(ab, ab), 1e-6));
    best = min(best, length(position - (a + ab * t)));
  }
  return best;
}

static float3 recordScopeScene(float2 position, float2 viewSize, float scale, constant RecordStitchableParams &params) {
  float3 color = params.colors[0].rgb;
  float3 green = params.colors[1].rgb;
  float2 center = viewSize * 0.5;
  float2 offset = position - center;
  float2 gridDistance = abs(offset - recordScopeGridSpacing * round(offset / recordScopeGridSpacing));
  float grid = max(recordStrokeCoverage(gridDistance.x, 0.5, scale), recordStrokeCoverage(gridDistance.y, 0.5, scale));
  color = mix(color, green, grid * 0.15);
  color = mix(color, green, recordStrokeCoverage(abs(offset.y), 1.0, scale) * 0.3);
  color = mix(color, green, recordStrokeCoverage(abs(offset.x), 1.0, scale) * 0.3);

  float trailDistance = recordScopeDistance(position, viewSize, params.data + recordScopePoints);
  for (int i = 0; i < 5; i++) {
    float2 layer = recordScopeTrailGlow[i];
    color = mix(color, params.colors[2].rgb, recordStrokeCoverage(trailDistance, layer.x, scale) * layer.y);
  }
  float waveDistance = recordScopeDistance(position, viewSize, params.data);
  for (int i = 0; i < 5; i++) {
    float2 layer = recordScopeWaveGlow[i];
    color = mix(color, params.colors[3].rgb, recordStrokeCoverage(waveDistance, layer.x, scale) * layer.y);
  }
  return color;
}

static half4 recordOscilloscope(float2 position, float2 viewSize, float scale,
                                constant RecordStitchableParams &params) {
  float2 centered = position / viewSize * 2.0 - 1.0;
  float r2 = dot(centered, centered);
  float2 distorted = centered * (1.0 + recordScopeCurvature * r2) / (1.0 + recordScopeCurvature * 2.0);
  float2 samplePosition = (distorted + 1.0) * 0.5 * viewSize;
  float3 color = recordScopeScene(samplePosition, viewSize, scale, params);
  float scanline = mix(1.0, 0.5 + 0.5 * cos(fract(samplePosition.y / 6.0) * 6.28318530), recordScopeScanline);
  float vignette = saturate(1.0 - r2 * recordScopeVignette);
  return half4(half3(color * scanline * vignette), 1.0h);
}

struct RecordStitchableVertexOut {
  float4 position [[position]];
};

[[vertex]]
RecordStitchableVertexOut recordStitchableVertex(uint vid [[vertex_id]]) {
  float2 positions[3] = { float2(-1.0, -1.0), float2(3.0, -1.0), float2(-1.0, 3.0) };
  RecordStitchableVertexOut out;
  out.position = float4(positions[vid], 0.0, 1.0);
  return out;
}

[[fragment]]
half4 recordStitchableFragment(RecordStitchableVertexOut in [[stage_in]],
                               constant RecordStitchableParams &params [[buffer(0)]]) {
  float2 position = in.position.xy / params.viewSizeScale.z;
  float2 viewSize = params.viewSizeScale.xy;
  float4 a = params.audio;
  float3 bandTime = params.bandTime.xyz;
  half4 color = half4(0.0h, 0.0h, 0.0h, 1.0h);
  half4 result;
  switch (recordStitchable) {
  case 0: result = plasma(position, color, a.x, a.y, a.z, a.w, bandTime, viewSize); break;
  case 1: result = julia(position, color, a.x, a.y, a.z, a.w, bandTime, viewSize); break;
  case 2: result = metaball(position, color, a.x, a.y, a.z, a.w, bandTime, viewSize); break;
  case 3: result = interference(position, color, a.x, a.y, a.z, a.w, bandTime, viewSize); break;
  case 4: result = voronoi(position, color, a.x, a.y, a.z, a.w, bandTime, viewSize); break;
  case 5: result = auroraBorealis(position, color, a.x, a.y, a.z, a.w, bandTime, viewSize); break;
  case 6:
    result = fireworks(position, color, a.x, a.y, a.z, a.w, min((a.y + a.z + a.w) / 3.0 * 1.2, 1.0), viewSize);
    break;
  case recordShaderBars: result = recordBars(position, viewSize, params.viewSizeScale.z, params.data); break;
  case recordShaderOscilloscope: result = recordOscilloscope(position, viewSize, params.viewSizeScale.z, params); break;
  default: result = color; break;
  }
  return half4(result.rgb, 1.0h);
}
