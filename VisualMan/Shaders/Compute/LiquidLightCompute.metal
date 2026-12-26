//
//  LiquidLightCompute.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 4/7/26.
//

#include <metal_stdlib>
#include "../Utilities/LiquidLightBubble.h"
#include "../Utilities/ShaderUtils.h"
using namespace metal;

struct LiquidLightParams {
  float time;
  float bass;
  float mid;
  float high;
  float2 simSize;
  float eps;
  float apertureRadius;
  float whiteLevel;
  float retention;
  float2 slosh;
  float4 plate[6];
};

struct SeedParams {
  float2 simSize;
  float eps;
};

struct AdvectParams {
  float2 simSize;
  float2 tilt;
  float frames;
  float time;
  float swirl;
  float press;
  float eps;
  float dishRadius;
  float pad1;
  float pad2;
  float4 drops[4];
  float4 dropState[4];
};

struct ProbeParams {
  float2 simSize;
  float2 center;
  float2 offset;
  float2 reach;
};

struct RelaxParams {
  float dt;
  float mobility;
  float eps2;
  float acMobility;
  uint roundingSeed;
};

struct ReduceParams {
  uint tileCount;
  float invCellCount;
};

struct BlurParams {
  float innerRadius;
  float outerRadius;
  float maxBlurRadius;
  float bass;
  float mid;
  float bloomRadius;
  float bloomStrength;
  float whiteLevel;
  float apertureRadius;
};

constant float SQRT2 = 1.41421356;
constant float GLASS_WIDTH = 0.026 * DISH_ZOOM;
constant float BEAD_LIFT = 3.2;
constant float STAGE_SPILL = 0.022 * DISH_ZOOM;
constant float WALL_WIDTH = 0.016 * DISH_ZOOM;
constant float2 KEY_LIGHT = float2(-0.607, -0.795);
constant float MENISCUS_LENGTH = 0.010;
constant float MENISCUS_HEIGHT = 0.18;
constant float LENS_PITCH = 0.0045;
constant float WALL_POOL = 0.4;
constant float WALL_POOL_WIDTH = 0.035;

constant float2x2 ROT1 = float2x2(0.7974, 0.6034, -0.6034, 0.7974);
constant float2x2 ROT2 = float2x2(-0.4161, 0.9093, -0.9093, -0.4161);
constant float2x2 ROT3 = float2x2(0.2837, -0.9589, 0.9589, 0.2837);

inline float2 liquidCurl(float2 p) {
  const float e = 0.02;
  float dx = shaderSimplex2D(p + float2(e, 0.0)) - shaderSimplex2D(p - float2(e, 0.0));
  float dy = shaderSimplex2D(p + float2(0.0, e)) - shaderSimplex2D(p - float2(0.0, e));
  return float2(dy, -dx) / (2.0 * e);
}

inline float discField(float2 p, float cellSize, float seed, float fillProb, float rMin, float rMax) {
  float2 q = p / cellSize;
  float2 n = floor(q);
  float best = 1e3;
  for (int j = -1; j <= 1; j++) {
    for (int i = -1; i <= 1; i++) {
      float2 cell = n + float2(float(i), float(j));
      float2 h = shaderHash22(cell + seed);
      if (h.x > fillProb) continue;
      float r = mix(rMin, rMax, shaderHash21(cell * 1.91 + seed + 4.7));
      float margin = max(0.5 - r / cellSize, 0.0);
      float2 centre = (cell + 0.5 + (h * 2.0 - 1.0) * margin) * cellSize;
      best = min(best, length(p - centre) - r);
    }
  }
  return best;
}

inline float continentField(float2 p, float freq, float threshold, float2 offset) {
  float n = shaderSimplex2D(p * freq + offset) + 0.5 * shaderSimplex2D(p * freq * 2.1 + offset * 1.7 + 3.3);
  return (threshold - n) / (freq * 1.6);
}

struct SeedLayer {
  float continentFreq;
  float continentThreshold;
  float discCell;
  float discProb;
  float2 discRadius;
  float holeCell;
  float holeProb;
  float2 holeRadius;
};

inline float seedPhase(float2 p, SeedLayer L, float seed, float simLongSide, float eps) {
  float sd = continentField(p, L.continentFreq, L.continentThreshold, float2(seed, seed * 0.37));
  sd = min(sd, discField(p, L.discCell, seed + 11.0, L.discProb, L.discRadius.x, L.discRadius.y));
  float hole = discField(p, L.holeCell, seed + 23.0, L.holeProb, L.holeRadius.x, L.holeRadius.y);
  sd = max(sd, -hole);
  float sdPx = sd * simLongSide;
  return -tanh(clamp(sdPx, -40.0, 40.0) / (SQRT2 * eps));
}

kernel void liquidSimSeed(texture2d<float, access::write> phaseOut [[texture(0)]],
                          constant SeedParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  uint w = phaseOut.get_width();
  uint h = phaseOut.get_height();
  if (gid.x >= w || gid.y >= h) return;

  float2 size = float2(w, h);
  float longSide = max(size.x, size.y);
  float2 uv = (float2(gid) + 0.5) / size;
  float2 p = (uv - 0.5) * size / longSide / DISH_ZOOM;
  float simH = longSide * DISH_ZOOM;
  float eps = params.eps;

  SeedLayer a = { 1.3, 0.10, 0.11, 0.55, float2(0.014, 0.038), 0.09, 0.40, float2(0.010, 0.026) };
  SeedLayer b = { 1.7, 0.25, 0.14, 0.60, float2(0.020, 0.055), 0.10, 0.30, float2(0.012, 0.030) };
  SeedLayer c = { 1.0, 0.35, 0.08, 0.55, float2(0.009, 0.028), 0.12, 0.25, float2(0.015, 0.040) };
  SeedLayer d = { 1.0, 9.00, 0.17, 0.55, float2(0.030, 0.070), 0.06, 0.45, float2(0.004, 0.011) };

  float4 phi;
  phi.x = seedPhase(p, a, 0.0, simH, eps);
  phi.y = seedPhase(ROT3 * p + float2(2.3, 1.1), b, 7.0, simH, eps);
  phi.z = seedPhase(ROT1 * p + float2(5.1, 3.7), c, 13.0, simH, eps);
  phi.w = seedPhase(ROT2 * p + float2(8.7, 0.4), d, 19.0, simH, eps);
  phaseOut.write(phi, gid);
}

constant float4 LAYER_TILT_SCALE = float4(1.0, 0.74, 0.55, 0.4);
constant float4 LAYER_TILT_ANGLE = float4(0.0, 0.2, -0.3, 0.45);
constant float4 LAYER_SWIRL_SCALE = float4(1.0, 0.82, 0.68, 0.55);
constant float4 LAYER_PRESS_SCALE = float4(1.0, 0.85, 0.72, 0.6);

inline float2 rotate2(float2 v, float angle) {
  float c = fast::cos(angle), s = fast::sin(angle);
  return float2(c * v.x - s * v.y, s * v.x + c * v.y);
}

constant float DROP_RELEASE = 0.3;
constant float DROP_SPREAD_END = 0.85;

inline float dropRadius(float age, float finalRadius) {
  float r;
  if (age < DROP_RELEASE) {
    r = finalRadius * (0.12 + 0.18 * age / DROP_RELEASE);
  } else {
    float u = saturate((age - DROP_RELEASE) / (DROP_SPREAD_END - DROP_RELEASE));
    r = finalRadius * (0.30 + 0.70 * sqrt(u));
  }
  return max(r, 3.5);
}

inline float dropImpactFlow(float dist, float age, float finalRadius, float longSide) {
  float amp = 2.4 * finalRadius / (0.06 * longSide);
  if (age < DROP_RELEASE) return 0.0;
  float front = dropRadius(age, finalRadius);
  float sf = (dist - front) / max(0.5 * finalRadius, 2.0);
  float frontFlow = 0.8 * fast::exp(-sf * sf) * step(0.4 * front, dist)
                    * (1.0 - smoothstep(DROP_SPREAD_END - 0.15, DROP_SPREAD_END, age));
  float t = max(age - DROP_SPREAD_END + 0.15, 0.0);
  float sr = dist / (finalRadius * 1.7);
  float recoil =
      2.0 * sr * fast::exp(-sr * sr) * 0.2 * fast::exp(-t / 0.8) * -fast::cos(t * 7.0) * smoothstep(0.0, 0.2, t);
  return (frontFlow + recoil) * amp;
}

inline float dropSwellFlow(float dist, float age, float finalRadius, float longSide) {
  if (age < DROP_RELEASE) return 0.0;
  float amp = 2.4 * finalRadius / (0.06 * longSide);
  float s = dist / (3.0 * finalRadius);
  float envelope = smoothstep(DROP_RELEASE, DROP_RELEASE + 0.15, age)
                   * (age < DROP_SPREAD_END ? 1.0 : fast::exp(-(age - DROP_SPREAD_END) / 0.5));
  return 0.5 * amp * s * fast::exp(-s * s) * 1.65 * envelope;
}

inline float wallDistance(float2 p, float2 halfExtent, float radius) {
  float2 edges = halfExtent - abs(p);
  return min(radius - length(p), min(edges.x, edges.y));
}

struct SealedWall {
  float share;
  float2 slope;
};

inline SealedWall sealedWall(float2 p, float2 halfExtent, float radius) {
  SealedWall wall;
  float2 sides = p / halfExtent;
  float across = max(1.0 - sides.x * sides.x, 0.0);
  float along = max(1.0 - sides.y * sides.y, 0.0);
  float dish = max(1.0 - dot(p, p) / (radius * radius), 0.0);
  wall.share = across * along * dish;
  wall.slope =
      -2.0
      * (along * dish * float2(p.x / (halfExtent.x * halfExtent.x), 0.0)
         + across * dish * float2(0.0, p.y / (halfExtent.y * halfExtent.y)) + across * along * p / (radius * radius));
  return wall;
}

kernel void liquidSimAmbient(texture2d<float, access::write> across [[texture(0)]],
                             texture2d<float, access::write> along [[texture(1)]],
                             constant AdvectParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= across.get_width() || gid.y >= across.get_height()) return;
  float2 extent = params.simSize / max(params.simSize.x, params.simSize.y);
  float2 p = ((float2(gid) + 0.5) / float2(across.get_width(), across.get_height()) - 0.5) * extent;
  SealedWall wall = sealedWall(p, extent * 0.5, params.dishRadius);
  float4 flowX = float4(0.0);
  float4 flowY = float4(0.0);
  for (int k = 0; k < 4; k++) {
    float2 tilt = rotate2(params.tilt, LAYER_TILT_ANGLE[k]) * LAYER_TILT_SCALE[k];
    float2 swirlCoord = p * 2.4 + params.time * 0.08 + float2(3.1, 1.7) * float(k);
    float2 fineCoord = p * 2.6 - params.time * 0.05 + float2(1.3, 6.2) * float(k);
    float strength = params.swirl * LAYER_SWIRL_SCALE[k];
    float2 swirl = (liquidCurl(swirlCoord) + 0.15 * liquidCurl(fineCoord)) * strength;
    float stream = tilt.x * p.y - tilt.y * p.x
                   + (shaderSimplex2D(swirlCoord) / 2.4 + 0.15 * shaderSimplex2D(fineCoord) / 2.6) * strength;
    float2 ambient = wall.share * (tilt + swirl) + stream * float2(wall.slope.y, -wall.slope.x);
    flowX[k] = ambient.x;
    flowY[k] = ambient.y;
  }
  across.write(flowX, gid);
  along.write(flowY, gid);
}

kernel void liquidSimAdvect(texture2d<float, access::sample> phaseIn [[texture(0)]],
                            texture2d<float, access::write> phaseOut [[texture(1)]],
                            texture2d<float, access::sample> across [[texture(2)]],
                            texture2d<float, access::sample> along [[texture(3)]],
                            constant AdvectParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  uint w = phaseOut.get_width();
  uint h = phaseOut.get_height();
  if (gid.x >= w || gid.y >= h) return;

  constexpr sampler bilinear(filter::linear, address::mirrored_repeat);
  float2 size = params.simSize;
  float longSide = max(size.x, size.y);
  float2 px = float2(gid) + 0.5;
  float2 uv = px / size;
  float2 p = (uv - 0.5) * size / longSide;
  float close = smoothstep(0.0, 0.05, wallDistance(p, size * 0.5 / longSide, params.dishRadius));
  constexpr sampler smoothly(filter::linear, address::clamp_to_edge);
  float4 flowX = across.sample(smoothly, uv);
  float4 flowY = along.sample(smoothly, uv);

  float2 pushVel = float2(0.0);
  for (int i = 0; i < 4; i++) {
    float4 st = params.dropState[i];
    if (st.w < 0.5) continue;
    float2 dropPx = params.drops[i].xy * longSide + size * 0.5;
    float2 toHere = px - dropPx;
    float d = length(toHere);
    float2 dir = d > 1e-3 ? toHere / d : float2(0.0);
    pushVel += dir * dropImpactFlow(d, st.z, st.x, longSide);
  }
  pushVel *= params.frames;

  float4 result = float4(0.0);
  for (int k = 0; k < 4; k++) {
    float2 press = p * params.press * LAYER_PRESS_SCALE[k];

    float2 swell = float2(0.0);
    for (int i = 0; i < 4; i++) {
      float4 st = params.dropState[i];
      if (st.w < 0.5 || st.y < 0.0 || int(params.drops[i].w + 0.5) != k) continue;
      float2 dropPx = params.drops[i].xy * longSide + size * 0.5;
      float2 toHere = px - dropPx;
      float d = length(toHere);
      float2 dir = d > 1e-3 ? toHere / d : float2(0.0);
      swell += dir * dropSwellFlow(d, st.z, st.x, longSide) * st.w;
    }

    float2 vel = float2(flowX[k], flowY[k]) * params.frames + close * (press + pushVel + swell * params.frames);
    float2 srcUV = (px - vel) / size;
    float phi = sampleCatmullRom(phaseIn, bilinear, srcUV, size)[k];
    result[k] = clamp(phi, -1.0, 1.0);
  }

  for (int i = 0; i < 4; i++) {
    float4 st = params.dropState[i];
    if (st.w < 0.5 || st.z > DROP_SPREAD_END) continue;
    int layer = int(params.drops[i].w + 0.5);
    float2 dropPx = params.drops[i].xy * longSide + size * 0.5;
    float d = length(px - dropPx);
    float blob = tanh(clamp((dropRadius(st.z, st.x) - d) / (SQRT2 * params.eps), -8.0, 8.0));
    if (st.y > 0.0) {
      result[layer] = max(result[layer], blob);
    } else {
      result = min(result, float4(-blob));
    }
  }

  float fromGlass = params.dishRadius * longSide - length(px - 0.5 * size);
  result = min(result, tanh(clamp(fromGlass / (SQRT2 * params.eps), -8.0, 8.0)));
  phaseOut.write(result, gid);
}

constant uint PIPETTE_PROBES = 5;
constant uint LANDING_PROBES = 32;

inline float2 landingSpot(uint index, float2 reach) {
  float angle = float(index) * 2.3999632;
  return float2(cos(angle), sin(angle)) * sqrt((float(index) + 0.5) / float(LANDING_PROBES)) * reach;
}

kernel void liquidSimProbe(texture2d<float, access::sample> phase [[texture(0)]],
                           texture2d<float, access::sample> surface [[texture(1)]], device float4 *probe [[buffer(1)]],
                           constant ProbeParams &params [[buffer(0)]], uint tid [[thread_position_in_grid]]) {
  if (tid >= PIPETTE_PROBES + LANDING_PROBES) return;
  constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
  float2 toView = max(params.simSize.x, params.simSize.y) / params.simSize;
  float2 offsets[5] = { float2(0.0), float2(1.0, 0.0), float2(-1.0, 0.0), float2(0.0, 1.0), float2(0.0, -1.0) };
  if (tid < PIPETTE_PROBES) {
    probe[tid] = phase.sample(bilinear, (params.center + offsets[tid] * params.offset) * toView + 0.5);
    return;
  }
  float2 spot = landingSpot(tid - PIPETTE_PROBES, params.reach);
  float shallowest = 1e3;
  for (int i = 0; i < 5; i++) {
    shallowest = min(shallowest, surface.sample(bilinear, (spot + offsets[i] * params.offset) * toView + 0.5).x);
  }
  probe[tid] = phase.sample(bilinear, spot * toView + 0.5);
  probe[tid + LANDING_PROBES] = float4(shallowest);
}

kernel void liquidSimResample(texture2d<float, access::sample> phaseIn [[texture(0)]],
                              texture2d<float, access::write> phaseOut [[texture(1)]],
                              uint2 gid [[thread_position_in_grid]]) {
  uint w = phaseOut.get_width();
  uint h = phaseOut.get_height();
  if (gid.x >= w || gid.y >= h) return;
  constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
  float2 uv = (float2(gid) + 0.5) / float2(w, h);
  float2 inSize = float2(phaseIn.get_width(), phaseIn.get_height());
  float4 phi = sampleCatmullRom(phaseIn, bilinear, uv, inSize);
  phaseOut.write(clamp(phi, -1.0, 1.0), gid);
}

inline float4 phaseAt(texture2d<float, access::read> t, int2 c, int2 maxC) {
  return t.read(uint2(clamp(c, int2(0), maxC)));
}

inline float4 chemicalPotential(texture2d<float, access::read> t, int2 c, int2 maxC, float eps2) {
  float4 phi = phaseAt(t, c, maxC);
  float4 lap = phaseAt(t, c + int2(1, 0), maxC) + phaseAt(t, c - int2(1, 0), maxC) + phaseAt(t, c + int2(0, 1), maxC)
               + phaseAt(t, c - int2(0, 1), maxC) - 4.0 * phi;
  return phi * phi * phi - phi - eps2 * lap;
}

constant uint reduceMaxGroupThreads = 256;

inline float4 simdSumToLaneZero(float4 v, uint lane, uint simdIndex, uint simdWidth, uint groupThreads) {
  uint lanes = min(simdWidth, groupThreads - simdIndex * simdWidth);
  uint span = 1;
  while (span < lanes) span <<= 1;
  for (uint offset = span >> 1; offset > 0; offset >>= 1) {
    float4 other = simd_shuffle_down(v, ushort(offset));
    if (lane + offset < lanes) v += other;
  }
  return v;
}

[[max_total_threads_per_threadgroup(reduceMaxGroupThreads)]]
kernel void
liquidSimReduceTiles(texture2d<float, access::read> phase [[texture(0)]], device float4 *tiles [[buffer(1)]],
                     uint2 gid [[thread_position_in_grid]], uint2 tgid [[threadgroup_position_in_grid]],
                     uint2 tgCount [[threadgroups_per_grid]], uint tid [[thread_index_in_threadgroup]],
                     uint simdLane [[thread_index_in_simdgroup]], uint simdIndex [[simdgroup_index_in_threadgroup]],
                     uint simdCount [[simdgroups_per_threadgroup]], uint simdWidth [[threads_per_simdgroup]],
                     uint2 groupSize [[threads_per_threadgroup]]) {
  threadgroup float4 partial[reduceMaxGroupThreads];

  float4 v = float4(0.0);
  if (gid.x < phase.get_width() && gid.y < phase.get_height()) {
    float4 phi = phase.read(gid);
    v = phi * phi * phi - phi;
  }
  v = simdSumToLaneZero(v, simdLane, simdIndex, simdWidth, groupSize.x * groupSize.y);
  if (simdLane == 0) partial[simdIndex] = v;
  threadgroup_barrier(mem_flags::mem_threadgroup);

  if (tid == 0) {
    float4 s = float4(0.0);
    for (uint i = 0; i < simdCount; i++) s += partial[i];
    tiles[tgid.y * tgCount.x + tgid.x] = s;
  }
}

[[max_total_threads_per_threadgroup(reduceMaxGroupThreads)]]
kernel void
liquidSimReduceFinal(device const float4 *tiles [[buffer(1)]], device float4 *lambda [[buffer(2)]],
                     constant ReduceParams &params [[buffer(0)]], uint tid [[thread_index_in_threadgroup]],
                     uint simdLane [[thread_index_in_simdgroup]], uint simdIndex [[simdgroup_index_in_threadgroup]],
                     uint simdCount [[simdgroups_per_threadgroup]], uint simdWidth [[threads_per_simdgroup]],
                     uint groupThreads [[threads_per_threadgroup]]) {
  threadgroup float4 partial[reduceMaxGroupThreads];

  float4 s = float4(0.0);
  for (uint i = tid; i < params.tileCount; i += groupThreads) s += tiles[i];
  s = simdSumToLaneZero(s, simdLane, simdIndex, simdWidth, groupThreads);
  if (simdLane == 0) partial[simdIndex] = s;
  threadgroup_barrier(mem_flags::mem_threadgroup);

  if (tid == 0) {
    float4 total = float4(0.0);
    for (uint i = 0; i < simdCount; i++) total += partial[i];
    lambda[0] = total * params.invCellCount;
  }
}

constant float PHASE_LIMIT = 1.25;

inline uint relaxHash(uint value) {
  value ^= value >> 16;
  value *= 0x7feb352du;
  value ^= value >> 15;
  value *= 0x846ca68bu;
  value ^= value >> 16;
  return value;
}

inline float stochasticRoundToHalf(float value, float uniform) {
  half nearest = half(value);
  float residual = value - float(nearest);
  if (residual == 0.0) return float(nearest);
  half neighbour;
  if (nearest == half(0.0)) {
    neighbour = as_type<half>(ushort(residual > 0.0 ? 0x0001 : 0x8001));
  } else {
    ushort bits = as_type<ushort>(nearest);
    bool awayFromZero = (residual > 0.0) == (nearest > half(0.0));
    neighbour = as_type<half>(ushort(awayFromZero ? bits + 1 : bits - 1));
  }
  float gap = float(neighbour) - float(nearest);
  return uniform < residual / gap ? float(neighbour) : float(nearest);
}

inline float4 stochasticRoundToHalf(float4 value, float4 uniforms) {
  return float4(stochasticRoundToHalf(value.x, uniforms.x), stochasticRoundToHalf(value.y, uniforms.y),
                stochasticRoundToHalf(value.z, uniforms.z), stochasticRoundToHalf(value.w, uniforms.w));
}

kernel void liquidSimRelax(texture2d<float, access::read> phaseIn [[texture(0)]],
                           texture2d<float, access::write> phaseOut [[texture(1)]],
                           constant RelaxParams &params [[buffer(0)]], device const float4 *lambda [[buffer(1)]],
                           uint2 gid [[thread_position_in_grid]]) {
  int w = int(phaseOut.get_width());
  int h = int(phaseOut.get_height());
  if (int(gid.x) >= w || int(gid.y) >= h) return;

  int2 c = int2(gid);
  int2 maxC = int2(w - 1, h - 1);
  float eps2 = params.eps2;

  float4 here = phaseIn.read(gid);
  float4 muC;
  float4 lapMu;
  if (all(c >= 2) && all(c <= maxC - 2)) {
    uint2 g = gid;
    float4 right = phaseIn.read(g + uint2(1, 0));
    float4 left = phaseIn.read(g - uint2(1, 0));
    float4 below = phaseIn.read(g + uint2(0, 1));
    float4 above = phaseIn.read(g - uint2(0, 1));
    float4 diagonals = phaseIn.read(g + uint2(1, 1)) + phaseIn.read(g - uint2(1, 1))
                       + phaseIn.read(uint2(g.x + 1, g.y - 1)) + phaseIn.read(uint2(g.x - 1, g.y + 1));
    float4 far = phaseIn.read(g + uint2(2, 0)) + phaseIn.read(g - uint2(2, 0)) + phaseIn.read(g + uint2(0, 2))
                 + phaseIn.read(g - uint2(0, 2));
    float4 sides = right + left + below + above;
    float4 well = right * right * right + left * left * left + below * below * below + above * above * above - sides;
    muC = here * here * here - here - eps2 * (sides - 4.0 * here);
    lapMu = well - eps2 * (4.0 * here + 2.0 * diagonals + far - 4.0 * sides) - 4.0 * muC;
  } else {
    muC = chemicalPotential(phaseIn, c, maxC, eps2);
    lapMu = chemicalPotential(phaseIn, clamp(c + int2(1, 0), int2(0), maxC), maxC, eps2)
            + chemicalPotential(phaseIn, clamp(c - int2(1, 0), int2(0), maxC), maxC, eps2)
            + chemicalPotential(phaseIn, clamp(c + int2(0, 1), int2(0), maxC), maxC, eps2)
            + chemicalPotential(phaseIn, clamp(c - int2(0, 1), int2(0), maxC), maxC, eps2) - 4.0 * muC;
  }

  float4 dphi = params.mobility * lapMu + params.acMobility * (lambda[0] - muC);
  float4 phi = clamp(here + params.dt * dphi, -PHASE_LIMIT, PHASE_LIMIT);
  uint cellSeed = relaxHash(gid.x + relaxHash(gid.y + relaxHash(params.roundingSeed)));
  float4 uniforms;
  for (int k = 0; k < 4; k++) {
    cellSeed = relaxHash(cellSeed);
    uniforms[k] = float(cellSeed >> 8) * (1.0 / 16777216.0);
  }
  phaseOut.write(stochasticRoundToHalf(phi, uniforms), gid);
}

struct DyeLayer {
  float coverage;
  float body;
  float rim;
  float fringe;
  float shadow;
  float lit;
  float ndl;
};

inline DyeLayer resolveLayer(float phi, float phiShadowNear, float phiShadowFar, float2 gradPx, float eps,
                             float simLongSide, float pixel, float rimWidth, float3 lightDir) {
  float c = clamp(phi, -0.995, 0.995);
  float sdPx = SQRT2 * eps * 0.5 * log((1.0 + c) / (1.0 - c));
  float inside = sdPx / simLongSide;

  DyeLayer L;
  L.coverage = smoothstep(-pixel, pixel, inside);
  L.body = smoothstep(0.0, 0.9, phi);
  float edge = fast::exp(-inside / rimWidth * 1.6);
  L.rim = L.coverage * saturate((edge - 0.1) / 0.9);
  L.fringe = L.coverage * smoothstep(rimWidth * 0.5, rimWidth * 1.0, inside)
             * (1.0 - smoothstep(rimWidth * 1.3, rimWidth * 2.6, inside));
  float near = smoothstep(-0.7, 0.7, phiShadowNear);
  float far = smoothstep(-0.7, 0.7, phiShadowFar);
  L.shadow = (0.6 * near + 0.4 * far) * (1.0 - L.coverage);

  float gradLen = max(length(gradPx), 1e-4);
  float2 outward = -gradPx / gradLen;
  L.lit = saturate(dot(outward, normalize(lightDir.xy)) * 0.5 + 0.5);
  float3 nrm = fast::normalize(float3(-gradPx * 3.5, 1.0));
  L.ndl = saturate(dot(nrm, lightDir));
  return L;
}

inline float schlick(float cosine) {
  float away = 1.0 - saturate(cosine);
  float away2 = away * away;
  return 0.04 + 0.96 * away2 * away2 * away;
}

inline float lensRiser(float ring, float sharpness) {
  return pow(saturate(0.5 + 0.5 * cos(6.2831853 * ring)), sharpness);
}

struct DishGlass {
  float2 view;
  float inside;
  float clear;
  float outer;
  float across;
  float wall;
  float3 light;
};

struct BeadRay {
  float landing;
  float deviation;
};

inline BeadRay throughBead(float across, float index) {
  float into = asin(clamp(across, -0.999, 0.999));
  float within = asin(clamp(across, -0.999, 0.999) / index);
  float deviation = 2.0 * (into - within);
  float leaving = sin(into) - 2.0 * cos(within) * sin(into - within);
  return { leaving - BEAD_LIFT * tan(clamp(deviation, -1.35, 1.35)), deviation };
}

inline float stageLight(float radius, float outer) {
  return fast::exp(-max(radius - outer, 0.0) / STAGE_SPILL);
}

inline DishGlass throughDish(float2 radial, float circ, float R, float pixel, float wobble) {
  DishGlass glass;
  float halfWidth = 0.5 * GLASS_WIDTH * (1.0 + 0.06 * wobble);
  float middle = R + halfWidth;
  glass.outer = R + 2.0 * halfWidth;
  glass.inside = smoothstep(R - pixel, R + pixel, circ);
  glass.across = clamp((circ - middle) / halfWidth, -1.0, 1.0);

  BeadRay ray = throughBead(glass.across, 1.517);
  float landing = middle + halfWidth * ray.landing;
  glass.clear = smoothstep(R - 0.002, R + 0.002, landing) * glass.inside;

  float cosine = sqrt(max(1.0 - glass.across * glass.across, 0.0));
  float passes = 1.0 - schlick(cosine);
  float aimed = mix(0.30, 1.0, fast::exp(-ray.deviation * ray.deviation * 5.0));
  float edge = 1.0 - smoothstep(0.86, 0.99, abs(glass.across));
  float3 spill = float3(stageLight(middle + halfWidth * throughBead(glass.across, 1.500).landing, glass.outer),
                        stageLight(landing, glass.outer),
                        stageLight(middle + halfWidth * throughBead(glass.across, 1.540).landing, glass.outer));
  float3 tint = float3(0.60, 0.74, 0.86) * mix(1.15, 0.72, cosine);
  glass.light = mix(float3(1.0), spill * tint * passes * passes * aimed * edge, glass.inside);

  float key = dot(radial, KEY_LIGHT);
  float foot = R - WALL_WIDTH;
  glass.wall = saturate((circ - foot) / WALL_WIDTH);
  float onWall = smoothstep(foot - pixel, foot + pixel, circ) * (1.0 - glass.inside);
  float wallShade = mix(0.80, 0.42, glass.wall) * (1.0 - 0.45 * key);
  float waterline = (glass.wall - 0.30) / 0.10;
  wallShade += 0.10 * fast::exp(-waterline * waterline) * (1.0 - 0.6 * key);
  glass.light *= mix(1.0, wallShade, onWall);

  float shadow = smoothstep(foot - 0.030, foot + 0.004, length(radial * circ + KEY_LIGHT * 0.022));
  glass.light *= mix(1.0 - 0.62 * shadow * saturate(key * 1.4 + 0.25), 1.0, max(onWall, glass.inside));

  float3 normal = float3(radial * glass.across, cosine);
  float facing = dot(normal, fast::normalize(float3(KEY_LIGHT, 0.75)));
  glass.light *= mix(1.0, 0.30 + 0.95 * saturate(facing), glass.inside);

  float bend = pow(saturate(circ / R), 8.0) * 0.004;
  float seen = circ < foot ? circ - bend : foot - 0.004 - 0.9 * (circ - foot);
  glass.view = radial * (circ < R ? seen : min(landing, foot));
  return glass;
}

inline float beadGlint(float2 radial, float across, float3 light, float sharpness) {
  float3 normal = float3(radial * across, sqrt(max(1.0 - across * across, 0.0)));
  float3 halfway = fast::normalize(fast::normalize(light) + float3(0.0, 0.0, 1.0));
  return pow(saturate(dot(normal, halfway)), sharpness);
}

inline float pooledDepth(float2 p, float2 halfExtent, float radius, float2 slosh, float level) {
  float2 edges = halfExtent - abs(p);
  float rim = radius - length(p);
  float wall = min(rim, min(edges.x, edges.y));
  float2 outward =
      wall == rim ? p / max(length(p), 1e-4) : (edges.x < edges.y ? float2(sign(p.x), 0.0) : float2(0.0, sign(p.y)));
  float pool = max(dot(slosh, outward), 0.0) * fast::exp(-max(wall, 0.0) / WALL_POOL_WIDTH);
  return clamp(level + WALL_POOL * pool, DISH_FILM_DEPTH, 2.8);
}

inline float vnoise(texture2d<float, access::sample> lattice, float2 p) {
  constexpr sampler tiled(filter::linear, address::repeat);
  float2 i = floor(p);
  float2 f = p - i;
  return lattice.sample(tiled, (i + 0.5 + f * f * (3.0 - 2.0 * f)) / 256.0).x * 2.0 - 1.0;
}

inline float3 highlightRolloff(float3 c, float white) {
  float range = max(white - 1.0, 1e-4);
  return saturate(c) + range * (1.0 - exp(-max(c - 1.0, 0.0) / range));
}

inline float3 agedFilm(float3 c, float white) {
  c *= float3(1.05, 0.98, 0.80);
  c = c * (1.0 + c * (1.0 / 1.44)) / (1.0 + c);
  float l = dot(c, float3(0.299, 0.587, 0.114));
  c = mix(c, float3(l), 0.1);
  c = c * 0.94 + float3(0.055, 0.04, 0.018);
  c += (l - 0.5) * float3(0.03, 0.015, -0.03);
  return highlightRolloff(c, white);
}

struct BubbleLook {
  float cover;
  float shadow;
  float glint;
  float3 through;
};

inline float3 turnHue(float3 colour, float angle) {
  const float3 grey = float3(0.57735);
  float c = cos(angle), s = sin(angle);
  return clamp(colour * c + cross(grey, colour) * s + grey * dot(grey, colour) * (1.0 - c), 0.03, 1.0);
}

inline float3 bubbleDye(float roll, constant float4 *plate) {
  float choice = roll * 8.0;
  int pick = int(choice);
  float inner = fract(choice);
  float3 dye = pick == 0   ? float3(0.96, 0.97, 0.93)
               : pick < 3  ? plate[1].rgb
               : pick == 3 ? plate[3].rgb
               : pick < 6  ? plate[0].rgb
               : pick == 6 ? plate[2].rgb
                           : plate[4].rgb;
  float shift = (inner - 0.5) * (pick == 5 || pick == 2 ? 2.4 : 0.9);
  return max(turnHue(dye, pick == 0 ? 0.0 : shift), 0.02);
}

inline uint bubbleAt(texture2d<float, access::read> map, float2 uv) {
  float2 size = float2(map.get_width(), map.get_height());
  return uint(map.read(uint2(clamp(floor(uv * size), float2(0.0), size - 1.0))).x + 0.5);
}

inline BubbleLook resolveBubble(Bubble bubble, float2 here, float pixel, constant float4 *plate) {
  BubbleLook look;
  float2 offset = here - bubble.position;
  BubbleShape shape = bubbleShape(bubble, offset);
  float opacity = bubbleOpacity(bubble);
  float radius = shape.radius;
  float s = saturate(shape.away / radius);
  const float2 light = float2(-0.607, -0.795);
  float towards = dot(shape.arm / max(shape.away, 1e-5), light);

  float strength = mix(0.30, 1.25, fract(bubble.core * 7.0));
  float dome = sqrt(max(1.0 - s * s, 0.0));
  float3 through = pow(bubbleDye(bubble.tint, plate), strength * (0.75 + 0.35 * dome));
  float wall = smoothstep(max(1.0 - 0.0028 / radius, 0.45), 1.0, s);

  if (bubble.core > BUBBLE_CORE && bubble.radius > 0.0045) {
    float coreRadius = mix(0.38, 0.68, fract(bubble.core * 23.0));
    float2 lean = float2(cos(bubble.core * 91.0), sin(bubble.core * 91.0)) * 0.20;
    float inCore = length(shape.arm / radius - lean) / coreRadius;
    float soft = mix(0.42, 0.05, smoothstep(0.007, 0.018, bubble.radius));
    float3 heart = pow(bubbleDye(fract(bubble.core * 13.0 + 0.37), plate), 0.65);
    float inside = 1.0 - smoothstep(1.0 - soft, 1.0 + soft * 0.3, inCore);
    through = mix(through, heart, inside);
    through *= 1.0 - 0.28 * (1.0 - soft) * fast::exp(-pow((inCore - 1.0) / 0.10, 2.0));
  }

  through *= 1.0 - wall * (0.55 - 0.25 * saturate(-towards));
  through *= 1.08 - 0.16 * s * s + 0.10 * s * (1.0 - wall) * -towards;

  float2 glintArm = shape.arm / radius - light * 0.52;
  look.cover = (1.0 - smoothstep(-pixel, pixel, shape.away - radius)) * opacity;
  look.shadow = opacity * (1.0 - smoothstep(-0.0012, 0.0036, shape.away - 0.0022 * towards - radius));
  look.glint = 0.16 * fast::exp(-dot(glintArm, glintArm) * 40.0);
  look.through = through;
  return look;
}

inline float4 samplePhase(texture2d<float, access::sample> phase, sampler s, float2 uv, float2 size) {
  float2 grid = uv * size;
  float2 corner = floor(grid - 0.5) + 0.5;
  float2 f = grid - corner;
  float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
  float2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
  float2 w3 = f * f * (-0.5 + 0.5 * f);
  float2 inner = w1 + w2;
  float2 low = (corner - 1.0) / size;
  float2 high = (corner + 2.0) / size;
  float2 middle = (corner + w2 / inner) / size;
  float centre = inner.x * inner.y;
  float4 cross = float4(w0.x * inner.y, w3.x * inner.y, inner.x * w0.y, inner.x * w3.y);
  float4 sum = phase.sample(s, middle) * centre;
  sum += phase.sample(s, float2(low.x, middle.y)) * cross.x;
  sum += phase.sample(s, float2(high.x, middle.y)) * cross.y;
  sum += phase.sample(s, float2(middle.x, low.y)) * cross.z;
  sum += phase.sample(s, float2(middle.x, high.y)) * cross.w;
  return sum / (centre + cross.x + cross.y + cross.z + cross.w);
}

kernel void liquidLightRender(texture2d<float, access::write> output [[texture(0)]],
                              texture2d<float, access::sample> phase [[texture(1)]],
                              texture2d<float, access::sample> waves [[texture(2)]],
                              texture2d<float, access::sample> lattice [[texture(3)]],
                              texture2d<float, access::read> trail [[texture(4)]],
                              texture2d<float, access::read> bubbleMap [[texture(5)]],
                              device const Bubble *bubbles [[buffer(1)]],
                              constant LiquidLightParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  uint w = output.get_width();
  uint h = output.get_height();
  if (gid.x >= w || gid.y >= h) return;

  constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
  float2 size = float2(w, h);
  float longSide = max(size.x, size.y);
  float2 uv = (float2(gid) + 0.5) / size;
  float2 p = (uv - 0.5) * size / longSide;
  float pixel = 1.4 / longSide;
  float time = params.time;

  float R = params.apertureRadius;
  float circ = fast::length(p);
  if (circ > R + 1.06 * GLASS_WIDTH + 1.5 * pixel) {
    output.write(float4(0.0, 0.0, 0.0, 1.0), gid);
    return;
  }
  float2 radial = circ > 1e-4 ? p / circ : float2(0.0);
  float reach = saturate(circ / R);
  DishGlass glass = throughDish(radial, circ, R, pixel, vnoise(lattice, radial * 4.0 + 7.3));
  float2 viewUV = glass.view * longSide / size + 0.5;

  float4 surface = sampleSmoothSurface(waves, bilinear, viewUV);
  float fromWall = max(R - WALL_WIDTH - circ, 0.0) / MENISCUS_LENGTH;
  float climb = MENISCUS_HEIGHT * fast::exp(-fromWall) * saturate(surface.x) * (1.0 - glass.inside);
  surface += float4(climb, radial * climb / MENISCUS_LENGTH, climb / (MENISCUS_LENGTH * MENISCUS_LENGTH));

  float ring = circ / LENS_PITCH;
  float facet = sin(6.2831853 * ring) - 0.25 * sin(12.5663706 * ring);
  float2 lensBend = -radial * facet * LENS_PITCH * (0.03 + 0.10 * reach * reach) * (1.0 - glass.inside);
  float2 rippleDisp = -surface.yz * WAVE_REFRACTION;
  float caustic = -surface.w * WAVE_FOCUS;

  float2 shimmer =
      float2(vnoise(lattice, p * 6.0 + time * 1.5), vnoise(lattice, p * 6.0 + float2(3.1, 7.4) - time * 1.3)) * 0.0012
      + lensBend + rippleDisp;
  float2 suv = viewUV + shimmer * longSide / size;

  float2 simSize = params.simSize;
  float2 texel = 1.0 / simSize;
  float4 phi = samplePhase(phase, bilinear, suv, simSize);
  float4 gx =
      (phase.sample(bilinear, suv + float2(texel.x, 0.0)) - phase.sample(bilinear, suv - float2(texel.x, 0.0))) * 0.5;
  float4 gy =
      (phase.sample(bilinear, suv + float2(0.0, texel.y)) - phase.sample(bilinear, suv - float2(0.0, texel.y))) * 0.5;

  const float3 lightDir = float3(-0.42, -0.55, 0.722);
  float2 shadowDir = -normalize(lightDir.xy);
  float rimWidth = 0.003 + params.bass * 0.0006;
  float mottle = vnoise(lattice, p * 9.0 + time * 0.05) * 0.5 + vnoise(lattice, p * 23.0 - time * 0.03) * 0.25;

  DyeLayer layers[4];
  for (int k = 0; k < 4; k++) {
    float2 offset = shadowDir * (0.004 + 0.003 * float(k)) * longSide / size;
    float phiNear = phase.sample(bilinear, suv - offset * 0.5)[k];
    float phiFar = phase.sample(bilinear, suv - offset)[k];
    layers[k] = resolveLayer(phi[k], phiNear, phiFar, float2(gx[k], gy[k]), params.eps, max(simSize.x, simSize.y),
                             pixel * mix(1.0, 6.0, glass.inside), rimWidth, lightDir);
  }

  float depth = pooledDepth(glass.view, size * 0.5 / longSide, R, params.slosh, surface.x);
  float film = smoothstep(0.0, 0.6, depth);

  float3 T = float3(1.0);
  float3 additive = float3(0.0);
  float covSum = 0.0;
  float spec = 0.0;
  float gaps = 1.0;
  for (int k = 0; k < 4; k++) {
    DyeLayer L = layers[k];
    float3 dye = params.plate[k].rgb;

    float thickness = 0.85 + 0.25 * L.body + 0.15 * mottle;
    float3 dyeT = pow(dye, max(thickness, 0.3) * depth);
    T *= mix(float3(1.0), dyeT, L.coverage);

    float3 deep = dye * dye * 0.7;
    T *= mix(float3(1.0), deep, film * L.rim * (0.8 - 0.25 * L.lit));
    T *= 1.0 + film * L.fringe * (0.06 + 0.12 * L.lit);
    T *= mix(float3(1.0), dye * 0.55 + 0.1, film * L.shadow * (0.5 + 0.1 * float(k)));

    float sheen = L.ndl * L.ndl * L.ndl;
    sheen *= sheen;
    float hot = sheen * sheen * sheen * sheen * sheen * sheen * sheen * sheen;
    float above = 1.0;
    for (int j = k + 1; j < 4; j++) above *= 1.0 - layers[j].coverage * 0.7;
    spec += (sheen * 0.04 + hot * 0.22) * L.coverage * (1.0 - L.rim) * above;

    additive += dye * L.coverage * film;
    covSum += L.coverage * film;
    gaps *= 1.0 - L.coverage;
  }

  float4 water = params.plate[4];
  float3 waterT = pow(water.rgb, depth);
  T *= mix(float3(1.0), waterT, water.w * gaps);

  uint nearest = bubbleAt(bubbleMap, suv);
  if (nearest > 0) {
    float2 here = (suv - 0.5) * size / longSide;
    float wet = saturate(depth / 0.3) * (1.0 - glass.inside);
    Bubble bubble = bubbles[nearest - 1];
    uint host = uint(bubble.host + 0.5);
    if (host > 0 && bubbleAlive(bubbles[host - 1])) {
      BubbleLook outside = resolveBubble(bubbles[host - 1], here, pixel, params.plate);
      outside.cover *= wet;
      T *= 1.0 - 0.22 * outside.shadow * film * (1.0 - outside.cover) * (1.0 - glass.inside);
      T = mix(T, outside.through * pow(max(T, 0.004), 0.17), outside.cover);
      spec = spec * (1.0 - outside.cover) + outside.glint * outside.cover;
    }
    BubbleLook look = resolveBubble(bubble, here, pixel, params.plate);
    look.cover *= wet;
    T *= 1.0 - 0.22 * look.shadow * film * (1.0 - look.cover) * (1.0 - glass.inside);
    T = mix(T, look.through * pow(max(T, 0.004), 0.17), look.cover);
    spec = spec * (1.0 - look.cover) + look.glint * look.cover;
  }

  float outer = glass.outer;
  float beam = 1.0 - smoothstep(outer - 1.5 * pixel, outer + 1.5 * pixel, circ);
  float rimward = smoothstep(R * 0.45, R, circ) * (1.0 - 0.85 * glass.inside);
  float3 lamp = params.plate[5].rgb;
  lamp = mix(lamp, lamp * float3(0.78, 0.76, 0.72), rimward);
  float hotspot = fast::exp(-circ * circ / (R * R) * 2.2);
  float flicker = 1.0 + 0.012 * fast::sin(time * 37.0) + 0.012 * vnoise(lattice, float2(time * 9.0, 0.5));
  lamp *= (1.0 + hotspot * 0.14 + params.bass * 0.10) * flicker;

  float spreadColour = 0.07 * reach;
  float sharpness = mix(7.0, 3.0, reach);
  float3 risers = float3(lensRiser(ring - spreadColour, sharpness), lensRiser(ring, sharpness),
                         lensRiser(ring + spreadColour, sharpness));
  lamp *= 1.0 - risers * (0.03 + 0.15 * reach * reach);
  lamp *= 1.0 + clamp(caustic, -0.4, 0.5);

  T = mix(T, float3(1.0), glass.clear * 0.5);
  lamp *= glass.light;

  float lumaT = dot(T, float3(0.333));
  float3 scatter = covSum > 0.0 ? additive / max(covSum, 1.0) : float3(0.0);
  float3 result = lamp * (T + 0.2 * scatter * (1.0 - lumaT)) + lamp * spec;

  float3 key = float3(KEY_LIGHT, 0.9);
  float glints = 0.85 * beadGlint(radial, glass.across, key, 220.0) + 0.20 * beadGlint(radial, glass.across, key, 24.0)
                 + 0.40 * beadGlint(radial, glass.across, float3(0.35, 1.1, 1.0), 320.0)
                 + 0.35 * beadGlint(radial, glass.across, float3(0.9, -0.9, 0.9), 420.0);
  result += float3(0.94, 0.97, 1.0) * glints * glass.inside;

  float weave = vnoise(lattice, float2(gid) * 0.33) * 0.015 + vnoise(lattice, float2(gid) * 0.09) * 0.012;
  result *= 1.0 + weave;
  result += params.plate[5].rgb * 0.03;

  result = agedFilm(result, params.whiteLevel);

  float grain = shaderHash21(float2(gid) + fract(time * 13.7) * 97.0) - 0.5;
  result += grain * 0.02;

  result *= beam;

  result = clamp(result, 0.0, params.whiteLevel);
  if (params.retention > 0.0) result = mix(result, max(trail.read(gid).rgb, 0.0), params.retention);
  output.write(float4(result, 1.0), gid);
}

constant float4 BLUR_SAMPLES[16] = {
  float4(0.697581f, 0.716505f, 0.176777f, 0.992218f),   float4(-0.840742f, -0.541437f, 0.306186f, 0.931558f),
  float4(0.211276f, -0.977432f, 0.395285f, 0.824084f),  float4(0.642915f, 0.765938f, 0.467707f, 0.680319f),
  float4(-0.999893f, -0.014610f, 0.529150f, 0.522046f), float4(0.758020f, -0.652232f, 0.583095f, 0.371577f),
  float4(-0.119523f, 0.992831f, 0.631614f, 0.243117f),  float4(-0.582199f, -0.813048f, 0.676123f, 0.144862f),
  float4(0.970273f, 0.242007f, 0.717137f, 0.078662f),   float4(-0.813781f, 0.581171f, 0.755190f, 0.038988f),
  float4(0.274818f, -0.961502f, 0.790569f, 0.017639f),  float4(0.478860f, 0.877891f, 0.823754f, 0.007262f),
  float4(-0.988253f, 0.152809f, 0.854990f, 0.002714f),  float4(0.865665f, -0.500622f, 0.884529f, 0.000921f),
  float4(-0.329257f, 0.944240f, 0.912576f, 0.000283f),  float4(-0.406217f, 0.913776f, 0.939150f, 0.000079f),
};

constant int BLUR_TAPS = 9;

kernel void liquidGlassBlur(texture2d<float, access::read> input [[texture(0)]],
                            texture2d<float, access::write> output [[texture(1)]],
                            constant BlurParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  const int w = int(input.get_width());
  const int h = int(input.get_height());
  if (int(gid.x) >= w || int(gid.y) >= h) return;

  float2 fromCentre = (float2(gid) + 0.5 - 0.5 * float2(w, h)) / float(max(w, h));
  float widest = (params.bloomRadius + params.maxBlurRadius) / float(max(w, h));
  if (length(fromCentre) > params.apertureRadius + 1.06 * GLASS_WIDTH + widest) {
    output.write(float4(0.0, 0.0, 0.0, 1.0), gid);
    return;
  }

  const int2 maxXY = int2(w - 1, h - 1);
  const half4 sharp_h = half4(clamp(input.read(gid), 0.0, params.whiteLevel));

  float2 uv = (float2(gid) + 0.5) / float2(w, h);
  float2 norm = (uv - 0.5) * 2.0;
  float dist = length(norm);

  float dynamicInner = params.innerRadius - params.bass * 0.15;
  float dynamicOuter = params.outerRadius - params.bass * 0.1;
  dynamicOuter = max(dynamicOuter, dynamicInner + 0.01);

  float blurStrength = smoothstep(dynamicInner, dynamicOuter, dist);
  blurStrength *= blurStrength;
  blurStrength *= 1.0 - 0.9 * smoothstep(params.apertureRadius - 0.04, params.apertureRadius, length(fromCentre));

  float radius = params.bloomRadius + blurStrength * params.maxBlurRadius * (1.0 + params.bass * 0.3);

  float rndAngle = fract(sin(dot(float2(gid), float2(12.9898, 78.233))) * 43758.5453) * 6.2831853;
  float rc = fast::cos(rndAngle), rs = fast::sin(rndAngle);

  half4 accum = half4(0.0h);
  half totalWeight = 0.0h;

  const int2 centeri = int2(gid);
  for (int i = 0; i < BLUR_TAPS; i++) {
    float4 s = BLUR_SAMPLES[i];
    float2 o = float2(s.x * rc - s.y * rs, s.x * rs + s.y * rc);
    float2 offset = o * (s.z * radius);

    int2 sp = clamp(centeri + int2(round(offset)), int2(0), maxXY);

    half weight = half(s.w);
    accum += half4(input.read(uint2(sp))) * weight;
    totalWeight += weight;
  }

  half4 blurred_h = accum / max(totalWeight, 1e-4h);
  half4 result_h = mix(sharp_h, blurred_h, half(blurStrength));

  half3 bloom = max(blurred_h.rgb - 0.55h, 0.0h) * half(params.bloomStrength);
  result_h.rgb += bloom;

  float rimCA = smoothstep(0.35, 1.3, dist);
  if (rimCA > 0.01) {
    float2 radialDir = dist > 1e-4 ? norm / dist : float2(1.0, 0.0);
    float shift = 1.0 + rimCA * 2.5;
    int2 offR = clamp(centeri + int2(round(radialDir * shift)), int2(0), maxXY);
    int2 offB = clamp(centeri - int2(round(radialDir * shift)), int2(0), maxXY);
    half rCh = half(input.read(uint2(offR)).r);
    half bCh = half(input.read(uint2(offB)).b);
    half mixAmt = half(rimCA * 0.6);
    result_h.r = mix(result_h.r, rCh, mixAmt);
    result_h.b = mix(result_h.b, bCh, mixAmt);
  }

  half luma = dot(result_h.rgb, half3(0.2126h, 0.7152h, 0.0722h));
  half desatAmount = half(blurStrength * max(0.12 - params.mid * 0.1, 0.03));
  result_h.rgb = mix(result_h.rgb, half3(luma), desatAmount);

  float3 encoded = highlightRolloff(float3(result_h.rgb), params.whiteLevel);
  float3 linear = mix(encoded / 12.92, pow((encoded + 0.055) / 1.055, 2.4), step(0.04045, encoded));
  output.write(float4(linear, 1.0), gid);
}
