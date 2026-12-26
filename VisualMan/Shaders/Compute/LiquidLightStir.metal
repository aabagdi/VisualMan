//
//  LiquidLightStir.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#include <metal_stdlib>
#include "../Utilities/ShaderUtils.h"
using namespace metal;

struct StirParams {
  float2 extent;
  float tineRadius;
  float dishRadius;
  uint strokeCount;
  uint pad0;
  uint pad1;
  uint pad2;
  float4 strokes[4];
};

constant float STIR_STEP = 0.3;
constant int STIR_MAX_STEPS = 24;
constant float STIR_REACH = 12.0;
constant float STIR_WALL_REACH = 5.0;

inline float2 mixwellBrush(float2 r, float2 motion, float tine) {
  float r2 = max(dot(r, r), 1e-12);
  float t2 = tine * tine;
  float reach2 = r2 + t2;
  float reach3 = reach2 * sqrt(reach2);
  float distance = sqrt(r2);
  float along = 1.0 - distance * (r2 + 2.0 * t2) / reach3;
  float radial = t2 / (distance * reach3);
  return along * motion + radial * dot(r, motion) * r;
}

inline float2 stirFlow(float2 p, float2 tip, float2 motion, constant StirParams &params) {
  float2 wallX = float2(tip.x < 0.0 ? -1.0 : 1.0, 0.0);
  float2 wallY = float2(0.0, tip.y < 0.0 ? -1.0 : 1.0);
  float2 imageX = float2(wallX.x * params.extent.x - tip.x, tip.y);
  float2 imageY = float2(tip.x, wallY.y * params.extent.y - tip.y);
  float fromCentre = length(tip);
  float2 rim = fromCentre > 1e-4 ? tip / fromCentre : float2(1.0, 0.0);
  float2 imageRim = tip + 2.0 * (params.dishRadius - fromCentre) * rim;

  float nearWall = STIR_WALL_REACH * params.tineRadius;
  float2 flow = mixwellBrush(p - tip, motion, params.tineRadius);
  if (0.5 * params.extent.x - abs(tip.x) < nearWall) {
    flow += mixwellBrush(p - imageX, float2(-motion.x, motion.y), params.tineRadius);
  }
  if (0.5 * params.extent.y - abs(tip.y) < nearWall) {
    flow += mixwellBrush(p - imageY, float2(motion.x, -motion.y), params.tineRadius);
  }
  if (params.dishRadius - fromCentre < nearWall) {
    flow += mixwellBrush(p - imageRim, motion - 2.0 * dot(motion, rim) * rim, params.tineRadius);
  }
  return flow;
}

inline float2 reverseStroke(float2 p, float2 from, float2 to, constant StirParams &params) {
  float remaining = length(from - to);
  if (remaining < 1e-6) return p;
  float2 direction = (from - to) / remaining;
  float along = clamp(dot(p - to, direction), 0.0, remaining);
  float away = length(p - (to + direction * along)) / params.tineRadius;
  float nearby = 1.0 - smoothstep(0.7 * STIR_REACH, STIR_REACH, away);
  if (nearby <= 0.0) return p;

  float2 particle = p;
  float2 tip = to;
  for (int i = 0; i < STIR_MAX_STEPS && remaining > 0.0; i++) {
    float reach = max(params.tineRadius, length(particle - tip));
    float travel = i == STIR_MAX_STEPS - 1 ? remaining : min(remaining, STIR_STEP * reach);
    float2 motion = travel * direction;
    float2 halfway = particle + 0.5 * stirFlow(particle, tip, motion, params);
    particle += stirFlow(halfway, tip + 0.5 * motion, motion, params);
    tip += motion;
    remaining -= travel;
  }
  return mix(p, particle, nearby);
}

kernel void liquidStir(texture2d<float, access::sample> phaseIn [[texture(0)]],
                       texture2d<float, access::write> phaseOut [[texture(1)]],
                       constant StirParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= phaseOut.get_width() || gid.y >= phaseOut.get_height()) return;
  constexpr sampler bilinear(filter::linear, address::mirrored_repeat);
  float2 size = float2(phaseOut.get_width(), phaseOut.get_height());
  float2 start = ((float2(gid) + 0.5) / size - 0.5) * params.extent;

  float2 p = start;
  if (length(p) < params.dishRadius) {
    for (int i = int(params.strokeCount) - 1; i >= 0; i--) {
      p = reverseStroke(p, params.strokes[i].xy, params.strokes[i].zw, params);
    }
    float fromCentre = length(p);
    if (fromCentre > params.dishRadius) p *= params.dishRadius / fromCentre;
  }
  if (all(p == start)) {
    phaseOut.write(phaseIn.read(gid), gid);
    return;
  }
  float2 uv = p / params.extent + 0.5;
  phaseOut.write(clamp(sampleCatmullRom(phaseIn, bilinear, uv, size), -1.0, 1.0), gid);
}
