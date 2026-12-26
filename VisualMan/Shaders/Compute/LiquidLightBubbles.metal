//
//  LiquidLightBubbles.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

#include <metal_stdlib>
#include "../Utilities/LiquidLightBubble.h"
#include "../Utilities/ShaderUtils.h"
using namespace metal;

struct BubbleParams {
  float2 extent;
  float2 uphill;
  float dt;
  float dishRadius;
  float seed;
  uint count;
  uint seeded;
  uint firstBirth;
  uint birthCount;
  uint startsFresh;
  float4 births[8];
};

constant float BUBBLE_FIRMNESS = 0.35;
constant float BUBBLE_BURST = 0.9;
constant float BUBBLE_ATTRACTION = 0.0005;
constant float RIM_ATTRACTION = 0.004;
constant float ENGULF_SHARE = 0.35;
constant float ENGULF_SECONDS = 0.45;
constant float CAPILLARY_LENGTH = 0.03;
constant float BUBBLE_TRAP = 0.014;
constant float BUBBLE_RISE = 0.06;
constant float BUBBLE_MARGIN = 0.006;
constant float BUBBLE_FILM = 0.0024;
constant uint BUBBLE_TILE = 16;
constant uint BUBBLES_PER_TILE = 31;

struct BubbleTile {
  uint count;
  uint members[BUBBLES_PER_TILE];
};

inline float capillaryPull(float x) {
  return fast::exp(-x) * (1.0 / x + 0.6);
}

inline float bubbleSize(float2 key) {
  float sort = shaderHash21(key + 2.9);
  float size = shaderHash21(key + 3.1);
  if (sort > 0.95) return mix(0.019, 0.030, size);
  if (sort > 0.83) return mix(0.010, 0.018, size);
  return 0.0026 + 0.0080 * pow(size, 1.5);
}

inline Bubble bornBubble(float2 position, float radius, float life, float2 key) {
  Bubble bubble;
  bubble.position = position;
  bubble.radius = radius > 0.0 ? radius : bubbleSize(key);
  bubble.angle = 6.2831853 * shaderHash21(key + 6.1);
  bubble.halfLength = 0.0;
  bubble.bend = 0.0;
  float form = shaderHash21(key + 7.7);
  float amount = shaderHash21(key + 9.4);
  if (form > 0.90) {
    float slim = bubble.radius > 0.018 ? 0.62 : 0.82;
    bubble.halfLength = bubble.radius * mix(0.6, bubble.radius > 0.006 ? 1.7 : 1.0, amount * amount);
    bubble.radius *= slim;
    bubble.bend = 0.7 * max(abs(shaderHash21(key + 10.6) * 2.0 - 1.0) - 0.35, 0.0)
                  * (shaderHash21(key + 11.9) < 0.5 ? -1.0 : 1.0);
  } else if (form > 0.62) {
    bubble.halfLength = bubble.radius * mix(0.10, 0.5, amount);
  }
  float floppy = smoothstep(0.006, 0.022, bubble.radius);
  bubble.wobble = floppy * mix(0.03, 0.17, shaderHash21(key + 12.7));
  bubble.age = 0.0;
  bubble.life = life;
  bubble.tint = shaderHash21(key + 5.3);
  bubble.core = shaderHash21(key + 14.2);
  bubble.host = 0.0;
  return bubble;
}

inline Bubble seededBubble(uint id, constant BubbleParams &params) {
  float2 key = float2(float(id) + 1.7, params.seed);
  float2 clusterKey = float2(float(id % 41) + 40.3, params.seed + 9.0);
  float2 cluster = (shaderHash22(clusterKey) - 0.5) * 2.0;
  float2 reach = min(params.extent * 0.5, float2(params.dishRadius)) * 0.82;
  float2 spread = (shaderHash22(key) - 0.5) + (shaderHash22(key + 21.0) - 0.5);
  Bubble bubble = bornBubble(cluster * reach + spread * 0.12, 0.0, 70.0 + 60.0 * shaderHash21(key + 8.9), key);
  bubble.age = 1.0 + 0.7 * bubble.life * shaderHash21(key + 13.0);
  if (id >= params.seeded) bubble.life = 0.0;
  return bubble;
}

inline float hostedLimit(Bubble host, float radius) {
  return max(host.radius * bubbleGrown(host) * (1.0 - host.wobble) - radius - 0.0012, 0.0);
}

inline float2 hostedArm(Bubble host, float2 p) {
  float2 axis = bubbleAxis(host);
  float halfLength = host.halfLength * bubbleGrown(host);
  float2 offset = p - host.position;
  return offset - axis * clamp(dot(offset, axis), -halfLength, halfLength);
}

inline bool engulfs(Bubble host, Bubble guest) {
  if (host.host > 0.0 || host.core > BUBBLE_CORE || host.age < 2.0 * BUBBLE_GROWTH) return false;
  if (guest.age < 2.0 * BUBBLE_GROWTH || guest.radius + guest.halfLength > 0.55 * host.radius) return false;
  return shaderHash21(float2(host.tint * 71.0, guest.tint * 53.0) + 3.7) < ENGULF_SHARE;
}

struct BubbleContact {
  float2 mine;
  float2 apart;
};

inline BubbleContact closestBubble(float2 p, float2 axis, float halfLength, float2 q, float2 otherAxis,
                                   float otherLength) {
  float along = clamp(dot(q - p, axis), -halfLength, halfLength);
  float otherAlong = clamp(dot(p + axis * along - q, otherAxis), -otherLength, otherLength);
  along = clamp(dot(q + otherAxis * otherAlong - p, axis), -halfLength, halfLength);
  otherAlong = clamp(dot(p + axis * along - q, otherAxis), -otherLength, otherLength);
  BubbleContact contact;
  contact.mine = axis * along;
  contact.apart = p + contact.mine - q - otherAxis * otherAlong;
  return contact;
}

inline float bubbleEdges(float4 phi) {
  float4 band = 1.0 - min(phi * phi, 1.0);
  return max(max(band.x, band.y), max(band.z, band.w));
}

kernel void liquidBubbleStep(
    device const Bubble *bubblesIn [[buffer(1)]], device Bubble *bubblesOut [[buffer(2)]],
    constant BubbleParams &params [[buffer(0)]], texture2d<float, access::sample> carry [[texture(0)]],
    texture2d<float, access::sample> surface [[texture(1)]], texture2d<float, access::sample> phase [[texture(2)]],
    texture2d<float, access::sample> across [[texture(3)]], texture2d<float, access::sample> along [[texture(4)]],
    texture2d<float, access::sample> spread [[texture(5)]], uint id [[thread_position_in_grid]]) {
  if (id >= params.count) return;
  if (params.startsFresh != 0u) {
    bubblesOut[id] = seededBubble(id, params);
    return;
  }
  uint birth = (id + params.count - params.firstBirth) % params.count;
  if (birth < params.birthCount) {
    float4 born = params.births[birth];
    bubblesOut[id] = bornBubble(born.xy, born.z, born.w, float2(float(id), params.seed));
    return;
  }
  Bubble bubble = bubblesIn[id];
  if (!bubbleAlive(bubble)) {
    bubble.life = 0.0;
    bubblesOut[id] = bubble;
    return;
  }

  constexpr sampler smoothly(filter::linear, address::clamp_to_edge);
  float2 p = bubble.position;
  float2 uv = p / params.extent + 0.5;
  float grown = bubbleGrown(bubble);
  float radius = bubble.radius * grown * (1.0 + 0.7 * bubble.wobble);
  float halfLength = bubble.halfLength * grown;
  float2 axis = bubbleAxis(bubble);
  float depth = surface.sample(smoothly, uv).x;

  float2 velocity = carry.sample(smoothly, uv).xy;
  float2 ambient =
      float2(dot(across.sample(smoothly, uv), float4(0.25)), dot(along.sample(smoothly, uv), float4(0.25)));
  velocity += ambient * 60.0 / 787.0;
  velocity += spread.sample(smoothly, p + 0.5).xy * 0.02;
  velocity += params.uphill * BUBBLE_RISE * min(radius / 0.01, 2.0);

  float2 reach = float2(max(radius, 0.007)) / params.extent;
  float2 trap = float2(bubbleEdges(phase.sample(smoothly, uv + float2(reach.x, 0.0)))
                           - bubbleEdges(phase.sample(smoothly, uv - float2(reach.x, 0.0))),
                       bubbleEdges(phase.sample(smoothly, uv + float2(0.0, reach.y)))
                           - bubbleEdges(phase.sample(smoothly, uv - float2(0.0, reach.y))));
  velocity += BUBBLE_TRAP * trap;

  float2 step = float2(0.012) / params.extent;
  float2 deeper = float2(
      surface.sample(smoothly, uv + float2(step.x, 0.0)).x - surface.sample(smoothly, uv - float2(step.x, 0.0)).x,
      surface.sample(smoothly, uv + float2(0.0, step.y)).x - surface.sample(smoothly, uv - float2(0.0, step.y)).x);
  float stranding = 1.0 - smoothstep(0.2, 0.55, depth);
  velocity += 0.15 * stranding * deeper / max(length(deeper), 0.05);

  float2 crowd = float2(0.0);
  float squeeze = 0.0;
  uint hostIndex = bubble.host > 0.5 ? uint(bubble.host) - 1 : params.count;
  Bubble host = bubble;
  if (hostIndex < params.count) {
    host = bubblesIn[hostIndex];
    if (host.host > 0.5 && uint(host.host) - 1 != id) {
      hostIndex = uint(host.host) - 1;
      host = bubblesIn[hostIndex];
    }
    float reach = 2.5 * (host.radius + host.halfLength + radius);
    if (!bubbleAlive(host) || length(p - host.position) > reach || bubble.radius > 0.8 * host.radius) {
      hostIndex = params.count;
    }
  }
  bool hosted = hostIndex < params.count;
  float turning = 0.0;
  if (halfLength > 0.0) {
    float2 ends = axis * (halfLength + radius) / params.extent;
    float2 shear = carry.sample(smoothly, uv + ends).xy - carry.sample(smoothly, uv - ends).xy;
    turning = params.dt * (axis.x * shear.y - axis.y * shear.x) / (2.0 * (halfLength + radius));
  }
  for (uint i = 0; i < params.count; i++) {
    if (i == id) continue;
    Bubble other = bubblesIn[i];
    if (!bubbleAlive(other)) continue;
    bool otherHosted = other.host > 0.5;
    if (hosted ? (!otherHosted || uint(other.host) - 1 != hostIndex) : otherHosted) continue;
    float otherGrown = bubbleGrown(other);
    float otherRadius = other.radius * otherGrown * (1.0 + 0.7 * other.wobble);
    float otherLength = other.halfLength * otherGrown;
    float2 between = p - other.position;
    float spacing = length(between);
    if (spacing > 4.0 * CAPILLARY_LENGTH) continue;
    BubbleContact contact = closestBubble(p, axis, halfLength, other.position, bubbleAxis(other), otherLength);
    float distance = length(contact.apart);
    float2 fallback = normalize(shaderHash22(float2(float(id), float(i))) - 0.4999) * (id < i ? 1.0 : -1.0);
    float2 direction = distance > 1e-5 ? contact.apart / distance : fallback;
    float overlap = radius + otherRadius + BUBBLE_FILM - distance;
    if (overlap > 0.0 && !hosted && engulfs(other, bubble)) {
      hostIndex = i;
    } else if (overlap > 0.0 && engulfs(bubble, other)) {
      continue;
    } else if (overlap > 0.0) {
      float bulk = radius * (radius + halfLength);
      float otherBulk = otherRadius * (otherRadius + otherLength);
      float2 shove = direction * overlap * otherBulk / (bulk + otherBulk + 1e-7);
      crowd += shove;
      float lever = contact.mine.x * shove.y - contact.mine.y * shove.x;
      turning += BUBBLE_FIRMNESS * lever / (radius * radius + halfLength * halfLength + 1e-7);
      squeeze += max(overlap - BUBBLE_FILM, 0.0);
    } else {
      float mine = radius / 0.01;
      float theirs = otherRadius / 0.01;
      float weight = min(mine * mine * theirs * theirs * theirs, 9.0);
      velocity -= direction * BUBBLE_ATTRACTION * weight * capillaryPull(spacing / CAPILLARY_LENGTH);
    }
  }
  float fromCentre = length(p);
  float toRim = max(params.dishRadius - radius - fromCentre, 0.0);
  float rimPull = min(radius * radius / 1e-4, 3.0) * fast::exp(-toRim / CAPILLARY_LENGTH);
  velocity += RIM_ATTRACTION * rimPull * p / max(fromCentre, 1e-4);

  bool inside = false;
  if (hostIndex < params.count) {
    host = bubblesIn[hostIndex];
    float2 within = hostedArm(host, p);
    float outBy = length(within) - hostedLimit(host, radius);
    inside = outBy < 0.0008;
    if (!inside) velocity -= within / max(length(within), 1e-5) * (outBy + 0.002) / ENGULF_SECONDS;
  }
  velocity *= min(1.0, 0.7 / max(length(velocity), 1e-5));

  p += velocity * params.dt + BUBBLE_FIRMNESS * crowd;
  if (inside) {
    float2 within = hostedArm(host, p);
    float limit = hostedLimit(host, radius);
    float outBy = length(within) - limit;
    if (outBy > 0.0) p -= within / max(length(within), 1e-5) * outBy;
  }
  bubble.host = hostIndex < params.count ? float(hostIndex + 1) : 0.0;
  float2 sides = max(params.extent * 0.5 - radius - halfLength * abs(axis), 0.0);
  p = clamp(p, -sides, sides);
  float out = length(p);
  float rim = params.dishRadius - radius - halfLength * abs(dot(axis, p)) / max(out, 1e-5);
  if (out > rim) p *= rim / out;

  bubble.position = p;
  bubble.angle += clamp(turning, -0.12, 0.12);
  float hurry = depth < 0.12 || squeeze > BUBBLE_BURST * radius ? 30.0 : 1.0;
  bubble.age += params.dt * (bubble.age > BUBBLE_GROWTH ? hurry : 1.0);
  bubblesOut[id] = bubble;
}

kernel void liquidBubbleTiles(device const Bubble *bubbles [[buffer(1)]], device BubbleTile *tiles [[buffer(2)]],
                              constant BubbleParams &params [[buffer(0)]],
                              texture2d<float, access::read> map [[texture(0)]], uint2 gid [[thread_position_in_grid]],
                              uint2 grid [[threads_per_grid]]) {
  float2 cell = params.extent / float2(map.get_width(), map.get_height());
  float2 low = float2(gid * BUBBLE_TILE) * cell - 0.5 * params.extent;
  float2 high = low + float(BUBBLE_TILE) * cell;
  BubbleTile tile;
  tile.count = 0;
  for (uint i = 0; i < params.count && tile.count < BUBBLES_PER_TILE; i++) {
    Bubble bubble = bubbles[i];
    if (!bubbleAlive(bubble)) continue;
    float2 nearest = clamp(bubble.position, low, high);
    float reach = (bubble.radius * (1.0 + bubble.wobble) + bubble.halfLength * (1.0 + abs(bubble.bend))) * 1.2;
    if (distance(nearest, bubble.position) < reach + BUBBLE_MARGIN) {
      tile.members[tile.count] = i;
      tile.count++;
    }
  }
  tiles[gid.y * grid.x + gid.x] = tile;
}

kernel void liquidBubbleMap(device const Bubble *bubbles [[buffer(1)]], device const BubbleTile *tiles [[buffer(2)]],
                            constant BubbleParams &params [[buffer(0)]],
                            texture2d<float, access::write> map [[texture(0)]], uint2 gid [[thread_position_in_grid]]) {
  uint2 size = uint2(map.get_width(), map.get_height());
  if (any(gid >= size)) return;
  uint across = (size.x + BUBBLE_TILE - 1) / BUBBLE_TILE;
  device const BubbleTile &tile = tiles[gid.y / BUBBLE_TILE * across + gid.x / BUBBLE_TILE];
  float2 here = ((float2(gid) + 0.5) / float2(size) - 0.5) * params.extent;
  float nearest = BUBBLE_MARGIN;
  int rank = 0;
  float found = 0.0;
  for (uint i = 0; i < tile.count; i++) {
    Bubble bubble = bubbles[tile.members[i]];
    BubbleShape shape = bubbleShape(bubble, here - bubble.position);
    float gap = shape.away - shape.radius;
    bool nested = bubble.host > 0.5;
    int standing = nested && gap < 0.0 ? 3 : nested && gap < 0.0036 ? 2 : gap < 0.0 ? 1 : 0;
    if (standing > rank || (standing == rank && gap < nearest)) {
      rank = standing;
      nearest = gap;
      found = float(tile.members[i] + 1);
    }
  }
  map.write(float4(found), gid);
}
