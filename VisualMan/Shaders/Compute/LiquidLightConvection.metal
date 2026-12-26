//
//  LiquidLightConvection.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

#include <metal_stdlib>
#include "../Utilities/ShaderUtils.h"
using namespace metal;

struct ConvectionParams {
  float dt;
  float drive;
  float time;
  float dishRadius;
  float cellsAcross;
  uint startsCold;
};

constant float HEXAGON_BIAS = 1.0;
constant float COLD_WALL = 4.0;
constant float DRIVE_VARIATION = 0.25;
constant float THERMAL_NOISE = 0.1;

inline float warmRise(texture2d<float, access::read> rise, int2 c) {
  int2 size = int2(rise.get_width(), rise.get_height());
  return rise.read(uint2(clamp(c, int2(0), size - 1))).x;
}

inline float riseLaplacian(texture2d<float, access::read> rise, int2 c) {
  float sides = warmRise(rise, c + int2(1, 0)) + warmRise(rise, c - int2(1, 0)) + warmRise(rise, c + int2(0, 1))
                + warmRise(rise, c - int2(0, 1));
  float corners = warmRise(rise, c + int2(1, 1)) + warmRise(rise, c + int2(1, -1)) + warmRise(rise, c + int2(-1, 1))
                  + warmRise(rise, c - int2(1, 1));
  return (4.0 * sides + corners - 20.0 * warmRise(rise, c)) / 6.0;
}

kernel void liquidConvectionStep(texture2d<float, access::read> riseIn [[texture(0)]],
                                 texture2d<float, access::write> riseOut [[texture(1)]],
                                 constant ConvectionParams &params [[buffer(0)]],
                                 uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= riseOut.get_width() || gid.y >= riseOut.get_height()) return;
  if (params.startsCold != 0u) {
    riseOut.write(float4(0.02 * (shaderHash21(float2(gid) + 0.37) - 0.5)), gid);
    return;
  }
  int2 c = int2(gid);
  float2 p = (float2(gid) + 0.5) / float(riseOut.get_width()) - 0.5;
  float wave = 6.2831853 * params.cellsAcross / float(riseOut.get_width());
  float wave2 = wave * wave;
  float here = warmRise(riseIn, c);
  float level = here + riseLaplacian(riseIn, c) / wave2;
  float around = 0.0;
  const int2 sides[4] = { int2(1, 0), int2(-1, 0), int2(0, 1), int2(0, -1) };
  const int2 corners[4] = { int2(1, 1), int2(1, -1), int2(-1, 1), int2(-1, -1) };
  for (int i = 0; i < 4; i++) {
    int2 side = c + sides[i];
    int2 corner = c + corners[i];
    around += 4.0 * (warmRise(riseIn, side) + riseLaplacian(riseIn, side) / wave2);
    around += warmRise(riseIn, corner) + riseLaplacian(riseIn, corner) / wave2;
  }
  float curved = level + (around - 20.0 * level) / 6.0 / wave2;

  float wander = shaderSimplex2D(p * 3.0 + float2(0.034, -0.026) * params.time);
  float jostle = shaderHash21(float2(gid) + 61.7 * fract(params.time * 7.13)) - 0.5;
  float drive = params.drive - DRIVE_VARIATION * (0.5 - 0.5 * wander);
  drive = mix(-COLD_WALL, drive, smoothstep(0.0, 0.03, params.dishRadius - length(p)));
  float change = drive * here - curved + HEXAGON_BIAS * here * here - here * here * here + THERMAL_NOISE * jostle;
  riseOut.write(float4(clamp(here + params.dt * change, -2.0, 2.0)), gid);
}

kernel void liquidConvectionSpread(texture2d<float, access::read> rise [[texture(0)]],
                                   texture2d<float, access::write> spread [[texture(1)]],
                                   constant ConvectionParams &params [[buffer(0)]],
                                   uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= spread.get_width() || gid.y >= spread.get_height()) return;
  int2 c = int2(gid);
  float wave = 6.2831853 * params.cellsAcross / float(spread.get_width());
  float2 slope = 0.5
                 * float2(warmRise(rise, c + int2(1, 0)) - warmRise(rise, c - int2(1, 0)),
                          warmRise(rise, c + int2(0, 1)) - warmRise(rise, c - int2(0, 1)))
                 / wave;
  spread.write(float4(-slope, warmRise(rise, c), 0.0), gid);
}
