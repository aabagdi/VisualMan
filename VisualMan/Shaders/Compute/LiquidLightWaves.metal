//
//  LiquidLightWaves.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#include <metal_stdlib>
#include "../Utilities/ShaderUtils.h"
using namespace metal;

struct WaveParams {
  float2 extent;
  float2 cell;
  float2 push;
  float dishRadius;
  float dt;
  float frameDt;
  float speedSquared;
  float damping;
  float smoothing;
  float depthCap;
  float speedCap;
  uint startsFlat;
  float pad;
  float4 spin;
  float4 impacts[4];
  float4 wakes[4];
};

constant float FILM_DRAG = 0.02;
constant float LEVEL_RETURN = 0.004;
constant float STEEP_SMOOTHING = 0.15;

inline float waveOpenness(float2 position, constant WaveParams &params) {
  float inside = params.dishRadius - length(position - params.extent * 0.5);
  return saturate(inside * 2.0 / (params.cell.x + params.cell.y) + 0.5);
}

inline float waveOpening(int2 c, int axis, int2 size, constant WaveParams &params) {
  if (c[axis] < 0 || c[axis] >= size[axis] - 1) return 0.0;
  float2 face = float2(c) + 0.5;
  face[axis] += 0.5;
  return waveOpenness(face * params.cell, params);
}

inline float3 waveRead(texture2d<float, access::read> waves, int2 c) {
  int2 size = int2(waves.get_width(), waves.get_height());
  return waves.read(uint2(clamp(c, int2(0), size - 1))).xyz;
}

inline float3 waveSample(texture2d<float, access::read> waves, float2 grid) {
  float2 corner = floor(grid - 0.5);
  float2 f = grid - 0.5 - corner;
  int2 c = int2(corner);
  float3 upper = mix(waveRead(waves, c), waveRead(waves, c + int2(1, 0)), f.x);
  float3 lower = mix(waveRead(waves, c + int2(0, 1)), waveRead(waves, c + int2(1, 1)), f.x);
  return mix(upper, lower, f.y);
}

inline float2 waveSpun(float2 speed, float2 arm, constant WaveParams &params) {
  float turn = 2.0 * params.spin.x * params.frameDt;
  float c = fast::cos(turn), s = fast::sin(turn);
  float2 curved = float2(c * speed.x + s * speed.y, c * speed.y - s * speed.x);
  float2 lag = params.spin.y * float2(arm.y, -arm.x);
  float2 outward = params.spin.x * params.spin.x * params.frameDt * arm;
  return curved + lag + outward;
}

inline float2 waveStirred(float2 speed, float2 position, constant WaveParams &params) {
  float grip = saturate(params.spin.w * params.frameDt);
  for (int i = 0; i < 4; i++) {
    float2 offset = (position - params.wakes[i].xy) / params.spin.z;
    speed = mix(speed, params.wakes[i].zw, grip * fast::exp(-0.5 * dot(offset, offset)));
  }
  return speed;
}

kernel void liquidWaveMomentum(texture2d<float, access::read> wavesIn [[texture(0)]],
                               texture2d<float, access::write> wavesOut [[texture(1)]],
                               constant WaveParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= wavesOut.get_width() || gid.y >= wavesOut.get_height()) return;
  if (params.startsFlat != 0u) {
    wavesOut.write(float4(1.0, 0.0, 0.0, 0.0), gid);
    return;
  }

  float2 toGrid = float2(wavesIn.get_width(), wavesIn.get_height()) / params.extent;
  float2 centre = (float2(gid) + 0.5) * params.cell;
  const float2 rightShift = float2(0.5, 0.0);
  const float2 lowerShift = float2(0.0, 0.5);

  float2 rightFace = centre + rightShift * params.cell;
  float2 lowerFace = centre + lowerShift * params.cell;
  float2 atRight = float2(waveSample(wavesIn, rightFace * toGrid - rightShift).y,
                          waveSample(wavesIn, rightFace * toGrid - lowerShift).z);
  float2 atLower = float2(waveSample(wavesIn, lowerFace * toGrid - rightShift).y,
                          waveSample(wavesIn, lowerFace * toGrid - lowerShift).z);
  float2 fromRight = rightFace - params.frameDt * atRight;
  float2 fromLower = lowerFace - params.frameDt * atLower;

  float height = waveSample(wavesIn, centre * toGrid).x;
  float2 speedRight = float2(waveSample(wavesIn, fromRight * toGrid - rightShift).y,
                             waveSample(wavesIn, fromRight * toGrid - lowerShift).z);
  float2 speedLower = float2(waveSample(wavesIn, fromLower * toGrid - rightShift).y,
                             waveSample(wavesIn, fromLower * toGrid - lowerShift).z);
  speedRight = waveSpun(speedRight, rightFace - 0.5 * params.extent, params);
  speedLower = waveSpun(speedLower, lowerFace - 0.5 * params.extent, params);
  float across = waveStirred(speedRight, rightFace, params).x;
  float along = waveStirred(speedLower, lowerFace, params).y;
  wavesOut.write(float4(height, across, along, 0.0), gid);
}

struct WaveFace {
  float speed;
  float flux;
};

inline WaveFace waveFace(int2 c, int axis, float height, float nextHeight, float speed, int2 size,
                         constant WaveParams &params) {
  float opening = waveOpening(c, axis, size, params);
  if (opening <= 0.0) return { 0.0, 0.0 };
  float slope = (nextHeight - height) / params.cell[axis];
  float depth = max(0.5 * (height + nextHeight), 0.02);
  float drag = params.damping * (1.0 + FILM_DRAG / (depth * depth));
  float next = (speed + params.dt * params.speedSquared * (params.push[axis] - slope)) / (1.0 + params.dt * drag);
  next = clamp(next, -params.speedCap, params.speedCap);
  float carried = min(next > 0.0 ? height : nextHeight, params.depthCap);
  float smoothing = params.smoothing * (1.0 + min(abs(slope) * STEEP_SMOOTHING, 3.0));
  return { next, opening * (carried * next - smoothing * slope) };
}

kernel void liquidWaveStep(texture2d<float, access::read> wavesIn [[texture(0)]],
                           texture2d<float, access::write> wavesOut [[texture(1)]],
                           constant WaveParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  int2 size = int2(wavesOut.get_width(), wavesOut.get_height());
  int2 c = int2(gid);
  if (any(c >= size)) return;

  float3 here = waveRead(wavesIn, c);
  float3 left = waveRead(wavesIn, c - int2(1, 0));
  float3 above = waveRead(wavesIn, c - int2(0, 1));
  float right = waveRead(wavesIn, c + int2(1, 0)).x;
  float below = waveRead(wavesIn, c + int2(0, 1)).x;

  WaveFace rightFace = waveFace(c, 0, here.x, right, here.y, size, params);
  WaveFace lowerFace = waveFace(c, 1, here.x, below, here.z, size, params);
  WaveFace leftFace = waveFace(c - int2(1, 0), 0, left.x, here.x, left.y, size, params);
  WaveFace upperFace = waveFace(c - int2(0, 1), 1, above.x, here.x, above.z, size, params);

  float outflow = (rightFace.flux - leftFace.flux) / params.cell.x + (lowerFace.flux - upperFace.flux) / params.cell.y;
  float height = here.x - params.dt * outflow;

  float2 position = (float2(c) + 0.5) * params.cell;
  float wetness = waveOpenness(position, params) * saturate(here.x);
  for (int i = 0; i < 4; i++) {
    float4 impact = params.impacts[i];
    if (impact.w == 0.0) continue;
    float2 offset = (position - impact.xy) / impact.z;
    float spread = 0.5 * dot(offset, offset);
    height -= impact.w * (1.0 - spread) * fast::exp(-spread) * wetness;
  }
  height += (1.0 - height) * LEVEL_RETURN * params.dt;
  wavesOut.write(float4(max(height, 0.0), rightFace.speed, lowerFace.speed, 0.0), gid);
}

struct SmoothedSurface {
  float height;
  float2 slope;
  float curvature;
};

constant float HEAT_SHIMMER = 0.0016;
constant float HEAT_SHADOW = 0.05;
constant int SURFACE_TAPS = 4;
constant float SURFACE_SPREAD = 1.6;

inline SmoothedSurface smoothedSurface(texture2d<float, access::read> waves, int2 c, int2 size,
                                       constant WaveParams &params) {
  float here = waveRead(waves, c).x;
  float spread2 = SURFACE_SPREAD * SURFACE_SPREAD;
  float total = 0.0;
  float rise = 0.0;
  float2 slope = float2(0.0);
  float bend = 0.0;
  for (int j = -SURFACE_TAPS; j <= SURFACE_TAPS; j++) {
    for (int i = -SURFACE_TAPS; i <= SURFACE_TAPS; i++) {
      int2 offset = int2(i, j);
      float r2 = float(i * i + j * j);
      if (r2 > 16.5) continue;
      float weight = fast::exp(-0.5 * r2 / spread2);
      total += weight;
      int2 next = c + offset;
      if (any(next < 0) || any(next >= size)) continue;
      float open = waveOpenness((float2(next) + 0.5) * params.cell, params);
      float change = open * (waveRead(waves, next).x - here);
      rise += weight * change;
      slope += weight * change * float2(offset);
      bend += weight * change * (r2 / spread2 - 2.0);
    }
  }
  float scale = 1.0 / sqrt(params.cell.x * params.cell.y);
  return { here + rise / total, slope / (total * spread2 * params.cell), bend * scale * scale / (total * spread2) };
}

kernel void liquidWaveSurface(texture2d<float, access::read> waves [[texture(0)]],
                              texture2d<float, access::write> surface [[texture(1)]],
                              texture2d<float, access::write> drift [[texture(2)]],
                              texture2d<float, access::sample> spread [[texture(3)]],
                              constant WaveParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  int2 size = int2(surface.get_width(), surface.get_height());
  int2 c = int2(gid);
  if (any(c >= size)) return;

  float3 here = waveRead(waves, c);
  float3 left = waveRead(waves, c - int2(1, 0));
  float3 above = waveRead(waves, c - int2(0, 1));
  SmoothedSurface smoothed = smoothedSurface(waves, c, size, params);
  float wet = smoothstep(0.05, 0.4, smoothed.height);
  float2 slope = smoothed.slope * wet;
  slope *= 15.0 / max(15.0, length(slope));
  float curvature = clamp(smoothed.curvature * wet, -1200.0, 1200.0);

  constexpr sampler smoothly(filter::linear, address::clamp_to_edge);
  float2 p = (float2(c) + 0.5) * params.cell - 0.5 * params.extent;
  float3 heat = sampleSmoothSurface(spread, smoothly, p + 0.5).xyz * saturate(smoothed.height);
  slope -= heat.xy * HEAT_SHIMMER / WAVE_REFRACTION;
  curvature += heat.z * HEAT_SHADOW / WAVE_FOCUS;
  surface.write(float4(smoothed.height, slope, curvature), gid);
  drift.write(float4(0.5 * (here.y + left.y), 0.5 * (here.z + above.z), here.x, 0.0), gid);
}
