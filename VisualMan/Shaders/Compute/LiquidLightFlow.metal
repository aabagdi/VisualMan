//
//  LiquidLightFlow.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/25/26.
//

#include <metal_stdlib>
#include "../Utilities/ShaderUtils.h"
using namespace metal;

struct FlowParams {
  float2 simSize;
  float2 cell;
  float4 pullX;
  float4 pullY;
  float dishRadius;
  float startScale;
  float frames;
  float softening;
  float cohesion;
  float cohesionRadius;
  float swirl;
  float restore;
  float carryRadius;
  float glassReach;
};

constant float FLOW_JACOBI = 0.8;
constant float4 LAYER_HEAT_SCALE = float4(-0.8, -0.4, 0.5, 1.0);
constant float CONVECTION_SPEED = 0.25;
constant float4 LAYER_SWIRL_LAG = float4(1.0, 0.8, 0.65, 0.9);

struct FlowOpenings {
  float left;
  float right;
  float up;
  float down;
};

inline float flowOpenness(float2 position, constant FlowParams &params) {
  float inside = params.dishRadius - length(position - params.simSize * 0.5);
  return saturate(inside * 2.0 / (params.cell.x + params.cell.y) + 0.5);
}

inline FlowOpenings flowOpenings(int2 c, int2 size, constant FlowParams &params) {
  float2 centre = (float2(c) + 0.5) * params.cell;
  float2 reach = params.cell * 0.5;
  FlowOpenings open;
  open.left = c.x > 0 ? flowOpenness(centre - float2(reach.x, 0.0), params) : 0.0;
  open.right = c.x < size.x - 1 ? flowOpenness(centre + float2(reach.x, 0.0), params) : 0.0;
  open.up = c.y > 0 ? flowOpenness(centre - float2(0.0, reach.y), params) : 0.0;
  open.down = c.y < size.y - 1 ? flowOpenness(centre + float2(0.0, reach.y), params) : 0.0;
  return open;
}

inline float flowDiagonal(FlowOpenings open, float2 weight) {
  return (open.left + open.right) * weight.x + (open.up + open.down) * weight.y;
}

inline float4 flowNeighbours(texture2d<float, access::read> pressure, int2 c, FlowOpenings open, float2 weight) {
  float4 sum = float4(0.0);
  if (open.left > 0.0) sum += open.left * weight.x * pressure.read(uint2(c - int2(1, 0)));
  if (open.right > 0.0) sum += open.right * weight.x * pressure.read(uint2(c + int2(1, 0)));
  if (open.up > 0.0) sum += open.up * weight.y * pressure.read(uint2(c - int2(0, 1)));
  if (open.down > 0.0) sum += open.down * weight.y * pressure.read(uint2(c + int2(0, 1)));
  return sum;
}

kernel void liquidFlowSoften(texture2d<float, access::sample> phase [[texture(0)]],
                             texture2d<float, access::write> concentration [[texture(1)]],
                             constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= concentration.get_width() || gid.y >= concentration.get_height()) return;
  constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
  float2 centre = (float2(gid) + 0.5) * params.cell;
  float4 sum = float4(0.0);
  float total = 0.0;
  for (int j = -2; j <= 2; j++) {
    for (int i = -2; i <= 2; i++) {
      float2 offset = float2(i, j) * params.cell;
      float weight = fast::exp(-dot(offset, offset) / (2.0 * params.softening * params.softening));
      sum += weight * clamp(phase.sample(bilinear, (centre + offset) / params.simSize), -1.0, 1.0);
      total += weight;
    }
  }
  concentration.write(0.5 * sum / total, gid);
}

inline float4 flowFaceConcentration(texture2d<float, access::read> concentration, int2 c, int2 step, int2 size) {
  int2 neighbour = clamp(c + step, int2(0), size - 1);
  return 0.5 * (concentration.read(uint2(c)) + concentration.read(uint2(neighbour)));
}

constant int FLOW_GATHER_TAPS = 6;

inline float taperedWeight(float t) {
  float inside = 1.0 - t * t;
  return fast::exp(-3.125 * t * t) * inside * inside;
}

inline float flowFaceDepth(texture2d<float, access::read> surface, int2 c, int2 step, int2 size) {
  int2 neighbour = clamp(c + step, int2(0), size - 1);
  float depth = 0.5 * (surface.read(uint2(c)).x + surface.read(uint2(neighbour)).x);
  return max(depth, DISH_FILM_DEPTH);
}

inline float4 gatherNeighbourhood(texture2d<float, access::sample> concentration, uint2 gid, float2 axis,
                                  constant FlowParams &params) {
  constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
  float2 size = float2(concentration.get_width(), concentration.get_height());
  float2 centre = (float2(gid) + 0.5) * params.cell;
  float spacing = 2.5 * params.cohesionRadius / float(FLOW_GATHER_TAPS);
  float4 sum = float4(0.0);
  float total = 0.0;
  for (int i = -FLOW_GATHER_TAPS; i <= FLOW_GATHER_TAPS; i++) {
    float reach = float(i) * spacing;
    float2 position = centre + axis * reach;
    if (any(position < 0.0) || any(position > params.simSize)) continue;
    float weight = taperedWeight(float(i) / float(FLOW_GATHER_TAPS + 1));
    sum += weight * concentration.sample(bilinear, position / params.cell / size);
    total += weight;
  }
  return sum / total;
}

kernel void liquidFlowGatherAcross(texture2d<float, access::sample> concentration [[texture(0)]],
                                   texture2d<float, access::write> gathered [[texture(1)]],
                                   constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= gathered.get_width() || gid.y >= gathered.get_height()) return;
  gathered.write(gatherNeighbourhood(concentration, gid, float2(1.0, 0.0), params), gid);
}

kernel void liquidFlowGatherAlong(texture2d<float, access::sample> concentration [[texture(0)]],
                                  texture2d<float, access::write> gathered [[texture(1)]],
                                  constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= gathered.get_width() || gid.y >= gathered.get_height()) return;
  gathered.write(gatherNeighbourhood(concentration, gid, float2(0.0, 1.0), params), gid);
}

kernel void liquidFlowForce(texture2d<float, access::read> concentration [[texture(0)]],
                            texture2d<float, access::read> gathered [[texture(1)]],
                            texture2d<float, access::write> forceX [[texture(2)]],
                            texture2d<float, access::write> forceY [[texture(3)]],
                            texture2d<float, access::read> surface [[texture(4)]],
                            constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  int2 size = int2(forceX.get_width(), forceX.get_height());
  int2 c = int2(gid);
  if (any(c >= size)) return;
  FlowOpenings open = flowOpenings(c, size, params);
  float2 arm = (float2(c) + 0.5) * params.cell - params.simSize * 0.5;
  float4 here = gathered.read(gid);
  float4 across = float4(0.0);
  float4 along = float4(0.0);
  if (open.right > 0.0) {
    float4 slope = (gathered.read(uint2(c + int2(1, 0))) - here) / params.cell.x;
    across = open.right * flowFaceConcentration(concentration, c, int2(1, 0), size)
                 * (params.pullX + params.cohesion * slope)
             - open.right * params.swirl * arm.y * LAYER_SWIRL_LAG;
  }
  if (open.down > 0.0) {
    float4 slope = (gathered.read(uint2(c + int2(0, 1))) - here) / params.cell.y;
    along =
        open.down * flowFaceConcentration(concentration, c, int2(0, 1), size) * (params.pullY + params.cohesion * slope)
        + open.down * params.swirl * arm.x * LAYER_SWIRL_LAG;
  }
  across *= flowFaceDepth(surface, c, int2(1, 0), size);
  along *= flowFaceDepth(surface, c, int2(0, 1), size);
  forceX.write(across, gid);
  forceY.write(along, gid);
}

kernel void liquidFlowSource(texture2d<float, access::read> forceX [[texture(0)]],
                             texture2d<float, access::read> forceY [[texture(1)]],
                             texture2d<float, access::write> source [[texture(2)]],
                             constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= source.get_width() || gid.y >= source.get_height()) return;
  float4 left = gid.x > 0 ? forceX.read(gid - uint2(1, 0)) : float4(0.0);
  float4 above = gid.y > 0 ? forceY.read(gid - uint2(0, 1)) : float4(0.0);
  float4 divergence = (forceX.read(gid) - left) / params.cell.x + (forceY.read(gid) - above) / params.cell.y;
  source.write(divergence, gid);
}

kernel void liquidFlowSmooth(texture2d<float, access::read> pressureIn [[texture(0)]],
                             texture2d<float, access::read> source [[texture(1)]],
                             texture2d<float, access::write> pressureOut [[texture(2)]],
                             constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  int2 size = int2(source.get_width(), source.get_height());
  int2 c = int2(gid);
  if (any(c >= size)) return;

  float2 weight = 1.0 / (params.cell * params.cell);
  FlowOpenings open = flowOpenings(c, size, params);
  float diagonal = flowDiagonal(open, weight);
  if (diagonal <= 0.0) {
    pressureOut.write(float4(0.0), gid);
    return;
  }
  float4 rhs = source.read(gid);
  if (params.startScale <= 0.0) {
    pressureOut.write(-FLOW_JACOBI * rhs / diagonal, gid);
    return;
  }
  float4 current = pressureIn.read(gid) * params.startScale;
  float4 neighbours = flowNeighbours(pressureIn, c, open, weight) * params.startScale;
  pressureOut.write(mix(current, (neighbours - rhs) / diagonal, FLOW_JACOBI), gid);
}

kernel void liquidFlowRestrict(texture2d<float, access::read> pressure [[texture(0)]],
                               texture2d<float, access::read> source [[texture(1)]],
                               texture2d<float, access::write> coarseSource [[texture(2)]],
                               constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= coarseSource.get_width() || gid.y >= coarseSource.get_height()) return;
  int2 size = int2(source.get_width(), source.get_height());
  float2 weight = 1.0 / (params.cell * params.cell);

  float4 residual = float4(0.0);
  for (int j = 0; j < 2; j++) {
    for (int i = 0; i < 2; i++) {
      int2 c = int2(gid) * 2 + int2(i, j);
      FlowOpenings open = flowOpenings(c, size, params);
      float diagonal = flowDiagonal(open, weight);
      if (diagonal <= 0.0) continue;
      residual +=
          source.read(uint2(c)) - flowNeighbours(pressure, c, open, weight) + diagonal * pressure.read(uint2(c));
    }
  }
  coarseSource.write(residual * 0.25, gid);
}

kernel void liquidFlowProlong(texture2d<float, access::read> coarsePressure [[texture(0)]],
                              texture2d<float, access::read> pressureIn [[texture(1)]],
                              texture2d<float, access::write> pressureOut [[texture(2)]],
                              constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  int2 size = int2(pressureOut.get_width(), pressureOut.get_height());
  int2 coarseSize = int2(coarsePressure.get_width(), coarsePressure.get_height());
  int2 c = int2(gid);
  if (any(c >= size)) return;

  int2 parent = c / 2;
  int2 side = (c & 1) * 2 - 1;
  float4 correction = float4(0.0);
  float total = 0.0;
  for (int j = 0; j < 2; j++) {
    for (int i = 0; i < 2; i++) {
      int2 q = parent + int2(i, j) * side;
      if (any(q < 0) || any(q >= coarseSize)) continue;
      float2 centre = (float2(q) + 0.5) * params.cell * 2.0;
      float share = (i == 0 ? 0.75 : 0.25) * (j == 0 ? 0.75 : 0.25) * flowOpenness(centre, params);
      correction += share * coarsePressure.read(uint2(q));
      total += share;
    }
  }
  float4 current = pressureIn.read(gid);
  pressureOut.write(total > 0.0 ? current + correction / total : current, gid);
}

kernel void liquidFlowVelocity(texture2d<float, access::read> force [[texture(0)]],
                               texture2d<float, access::read> pressure [[texture(1)]],
                               texture2d<float, access::write> velocity [[texture(2)]],
                               texture2d<float, access::read> surface [[texture(3)]],
                               constant FlowParams &params [[buffer(0)]], constant uint &axis [[buffer(1)]],
                               uint2 gid [[thread_position_in_grid]]) {
  int2 size = int2(velocity.get_width(), velocity.get_height());
  int2 c = int2(gid);
  if (any(c >= size)) return;
  FlowOpenings open = flowOpenings(c, size, params);
  float opening = axis == 0 ? open.right : open.down;
  if (opening <= 0.0) {
    velocity.write(float4(0.0), gid);
    return;
  }
  int2 next = axis == 0 ? int2(1, 0) : int2(0, 1);
  float4 slope = (pressure.read(uint2(c + next)) - pressure.read(gid)) / params.cell[axis];
  velocity.write((force.read(gid) - opening * slope) / flowFaceDepth(surface, c, next, size), gid);
}

constant int CARRY_TAPS = 6;

inline float4 carryNeighbourhood(texture2d<float, access::sample> carry, uint2 gid, float2 axis, bool weighsDepth,
                                 constant FlowParams &params) {
  constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
  float2 size = float2(carry.get_width(), carry.get_height());
  float2 centre = (float2(gid) + 0.5) * params.cell;
  float spacing = 2.5 * params.carryRadius / float(CARRY_TAPS);
  float4 sum = float4(0.0);
  for (int i = -CARRY_TAPS; i <= CARRY_TAPS; i++) {
    float reach = float(i) * spacing;
    float2 position = centre + axis * reach;
    if (any(position < 0.0) || any(position > params.simSize)) continue;
    float weight = taperedWeight(float(i) / float(CARRY_TAPS + 1));
    float4 found = carry.sample(bilinear, position / params.cell / size);
    if (weighsDepth) {
      float depth =
          max(found.z, 1e-3) * saturate((params.dishRadius - length(position - 0.5 * params.simSize)) / spacing + 0.5);
      found = float4(found.xy * depth, 0.0, depth);
    }
    sum += weight * found;
  }
  return sum;
}

kernel void liquidFlowCarryAcross(texture2d<float, access::sample> drift [[texture(0)]],
                                  texture2d<float, access::write> gathered [[texture(1)]],
                                  constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= gathered.get_width() || gid.y >= gathered.get_height()) return;
  gathered.write(carryNeighbourhood(drift, gid, float2(1.0, 0.0), true, params), gid);
}

kernel void liquidFlowCarryAlong(texture2d<float, access::sample> gathered [[texture(0)]],
                                 texture2d<float, access::write> carry [[texture(1)]],
                                 texture2d<float, access::read> drift [[texture(2)]],
                                 constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= carry.get_width() || gid.y >= carry.get_height()) return;
  float4 sum = carryNeighbourhood(gathered, gid, float2(0.0, 1.0), false, params);
  float2 velocity = sum.xy / max(sum.w, 1e-6);
  float2 position = (float2(gid) + 0.5) * params.cell;
  float2 arm = position - 0.5 * params.simSize;
  float distance = max(length(arm), 1e-3);
  float2 outward = arm / distance;
  float2 toSides = 0.5 * params.simSize - abs(arm);
  velocity *= smoothstep(0.0, params.glassReach, toSides);
  float sealed = 1.0 - smoothstep(0.0, params.glassReach, params.dishRadius - distance);
  velocity -= sealed * dot(velocity, outward) * outward;
  carry.write(float4(velocity, drift.read(gid).z, 0.0), gid);
}

struct FlowSample {
  float4 x;
  float4 y;
};

inline FlowSample sampleFlow(texture2d<float, access::sample> velocityX, texture2d<float, access::sample> velocityY,
                             float2 position, float2 cell) {
  constexpr sampler rightFaces(filter::linear, s_address::clamp_to_zero, t_address::clamp_to_edge);
  constexpr sampler lowerFaces(filter::linear, s_address::clamp_to_edge, t_address::clamp_to_zero);
  float2 size = float2(velocityX.get_width(), velocityX.get_height());
  float2 grid = position / cell;
  FlowSample flow;
  flow.x = velocityX.sample(rightFaces, (grid - float2(0.5, 0.0)) / size);
  flow.y = velocityY.sample(lowerFaces, (grid - float2(0.0, 0.5)) / size);
  return flow;
}

kernel void liquidFlowAdvect(texture2d<float, access::sample> phaseIn [[texture(0)]],
                             texture2d<float, access::sample> velocityX [[texture(1)]],
                             texture2d<float, access::sample> velocityY [[texture(2)]],
                             texture2d<float, access::write> phaseOut [[texture(3)]],
                             texture2d<float, access::sample> drift [[texture(4)]],
                             texture2d<float, access::sample> spread [[texture(5)]],
                             constant FlowParams &params [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= phaseOut.get_width() || gid.y >= phaseOut.get_height()) return;

  constexpr sampler bilinear(filter::linear, address::mirrored_repeat);
  float2 position = float2(gid) + 0.5;
  FlowSample start = sampleFlow(velocityX, velocityY, position, params.cell);
  constexpr sampler smoothly(filter::linear, address::clamp_to_edge);
  float scale = max(params.simSize.x, params.simSize.y) / 60.0;
  float3 riding = drift.sample(smoothly, position / params.simSize).xyz;
  float2 carriedHere = riding.xy * scale;
  float2 upstream = position - 0.5 * params.frames * carriedHere;
  float2 carried = drift.sample(smoothly, upstream / params.simSize).xy * scale;
  float longSide = max(params.simSize.x, params.simSize.y);
  float2 arm = position - 0.5 * params.simSize;
  float2 toSides = 0.5 * params.simSize - abs(arm);
  float fromWall = min(params.dishRadius - length(arm), min(toSides.x, toSides.y));
  float2 rolling = sampleSmoothSurface(spread, smoothly, arm / longSide + 0.5).xy;
  rolling *= CONVECTION_SPEED * longSide / 787.0 * smoothstep(0.0, params.glassReach, fromWall);
  float4 result;
  for (int k = 0; k < 4; k++) {
    float2 halfway = upstream - 0.5 * params.frames * float2(start.x[k], start.y[k]);
    FlowSample middle = sampleFlow(velocityX, velocityY, halfway, params.cell);
    float2 from =
        position - params.frames * (carried + rolling * LAYER_HEAT_SCALE[k] + float2(middle.x[k], middle.y[k]));
    result[k] = sampleCatmullRom(phaseIn, bilinear, from / params.simSize, params.simSize)[k];
  }
  float drained = (1.0 - smoothstep(0.03, 0.14, riding.z)) * saturate(params.frames / 45.0);
  result = mix(result, float4(-1.0), drained);
  phaseOut.write(clamp(result, -1.0, 1.0), gid);
}

struct FlowTally {
  float4 volume;
  float4 interface;
  float4 capacity;
};

constant uint FLOW_TALLY_THREADS = 256;

inline float4 tallyLanes(float4 v, uint lane, uint simdIndex, uint simdWidth) {
  uint lanes = min(simdWidth, FLOW_TALLY_THREADS - simdIndex * simdWidth);
  for (uint offset = simdWidth >> 1; offset > 0; offset >>= 1) {
    float4 other = simd_shuffle_down(v, ushort(offset));
    if (lane + offset < lanes) v += other;
  }
  return v;
}

[[max_total_threads_per_threadgroup(FLOW_TALLY_THREADS)]]
kernel void
liquidFlowTallyTiles(texture2d<float, access::read> phase [[texture(0)]],
                     texture2d<float, access::sample> surface [[texture(1)]], constant FlowParams &params [[buffer(0)]],
                     device FlowTally *tiles [[buffer(1)]], uint2 gid [[thread_position_in_grid]],
                     uint2 tgid [[threadgroup_position_in_grid]], uint2 tgCount [[threadgroups_per_grid]],
                     uint tid [[thread_index_in_threadgroup]], uint lane [[thread_index_in_simdgroup]],
                     uint simdIndex [[simdgroup_index_in_threadgroup]], uint simdCount [[simdgroups_per_threadgroup]],
                     uint simdWidth [[threads_per_simdgroup]]) {
  threadgroup FlowTally partial[FLOW_TALLY_THREADS / 4];
  FlowTally tally = { float4(0.0), float4(0.0), float4(0.0) };
  if (gid.x < phase.get_width() && gid.y < phase.get_height()) {
    constexpr sampler smoothly(filter::linear, address::clamp_to_edge);
    float4 phi = clamp(phase.read(gid), -1.0, 1.0);
    float2 position = float2(gid) + 0.5;
    float depth = surface.sample(smoothly, position / params.simSize).x * flowOpenness(position, params);
    tally.volume = depth * (1.0 + phi);
    tally.interface = depth * (1.0 - phi * phi);
    tally.capacity = float4(depth);
  }
  tally.volume = tallyLanes(tally.volume, lane, simdIndex, simdWidth);
  tally.interface = tallyLanes(tally.interface, lane, simdIndex, simdWidth);
  tally.capacity = tallyLanes(tally.capacity, lane, simdIndex, simdWidth);
  if (lane == 0) partial[simdIndex] = tally;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (tid != 0) return;
  FlowTally sum = partial[0];
  for (uint i = 1; i < simdCount; i++) {
    sum.volume += partial[i].volume;
    sum.interface += partial[i].interface;
    sum.capacity += partial[i].capacity;
  }
  tiles[tgid.y * tgCount.x + tgid.x] = sum;
}

[[max_total_threads_per_threadgroup(FLOW_TALLY_THREADS)]]
kernel void
liquidFlowTallyTotal(device const FlowTally *tiles [[buffer(1)]], device FlowTally &total [[buffer(2)]],
                     constant uint &tileCount [[buffer(0)]], uint tid [[thread_index_in_threadgroup]],
                     uint lane [[thread_index_in_simdgroup]], uint simdIndex [[simdgroup_index_in_threadgroup]],
                     uint simdCount [[simdgroups_per_threadgroup]], uint simdWidth [[threads_per_simdgroup]]) {
  threadgroup FlowTally partial[FLOW_TALLY_THREADS / 4];
  FlowTally tally = { float4(0.0), float4(0.0), float4(0.0) };
  for (uint i = tid; i < tileCount; i += FLOW_TALLY_THREADS) {
    tally.volume += tiles[i].volume;
    tally.interface += tiles[i].interface;
    tally.capacity += tiles[i].capacity;
  }
  tally.volume = tallyLanes(tally.volume, lane, simdIndex, simdWidth);
  tally.interface = tallyLanes(tally.interface, lane, simdIndex, simdWidth);
  tally.capacity = tallyLanes(tally.capacity, lane, simdIndex, simdWidth);
  if (lane == 0) partial[simdIndex] = tally;
  threadgroup_barrier(mem_flags::mem_threadgroup);
  if (tid != 0) return;
  FlowTally sum = partial[0];
  for (uint i = 1; i < simdCount; i++) {
    sum.volume += partial[i].volume;
    sum.interface += partial[i].interface;
    sum.capacity += partial[i].capacity;
  }
  total = sum;
}

kernel void liquidFlowRebalance(texture2d<float, access::read> phaseIn [[texture(0)]],
                                texture2d<float, access::write> phaseOut [[texture(1)]],
                                constant FlowParams &params [[buffer(0)]],
                                device const FlowTally *tallies [[buffer(1)]], uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= phaseOut.get_width() || gid.y >= phaseOut.get_height()) return;
  float4 missing = tallies[0].volume - tallies[1].volume;
  float4 share = clamp(missing / max(tallies[1].interface, 1.0), -0.25, 0.25);
  FlowTally filled = tallies[2];
  if (filled.capacity.x > 0.0) {
    float4 target = filled.volume / filled.capacity * tallies[1].capacity;
    float4 owed = clamp((target - tallies[0].volume) / max(tallies[1].interface, 1.0), -1.5, 1.5);
    share += owed * saturate(params.frames * params.restore);
  }
  share *= flowOpenness(float2(gid) + 0.5, params);
  float4 phi = clamp(phaseIn.read(gid), -1.0, 1.0);
  phaseOut.write(clamp(phi + share * (1.0 - phi * phi), -1.0, 1.0), gid);
}
