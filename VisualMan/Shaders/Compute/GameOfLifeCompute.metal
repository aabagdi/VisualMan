//
//  GameOfLifeCompute.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 4/12/26.
//

#include <metal_stdlib>
using namespace metal;

struct GameOfLifeParams {
  float bass;
  float mid;
  uint simWidth;
  uint simHeight;
  uint frameCount;
  float spawnRate;
  uint gliderSpawn;
  uint gliderX;
  uint gliderY;
  uint gliderVariant;
  float lineBlend;
  float lengthScale;
  float2 tilt;
};

struct GameOfLifeRippleParams {
  float4 touches[8];
  uint touchCount;
  float dt;
  uint gridWidth;
  uint gridHeight;
  float settleRate;
  float lengthScale;
  float bendKernel[225];
};

constant float LCD_CHARGE_PER_STEP = 1.0 / 32.0;
constant float LCD_DECAY_PER_STEP = 0.45;

constant float RIPPLE_CELL_SIZE = 0.25;
constant float RIPPLE_WAVE_SPEED = 17.0;
constant float RIPPLE_FLOW_RELAXATION = 0.25;
constant float RIPPLE_SEAL_WIDTH = 3.0;
constant float RIPPLE_SEAL_DRAG = 10.0;
constant float RIPPLE_FILM_MOBILITY = 1.5;
constant float RIPPLE_UNLOADED_STIFFNESS = 0.6;
constant float RIPPLE_PLATE_LENGTH = 0.7;
constant float RIPPLE_CONTACT_EDGE = 0.3;
constant float RIPPLE_MAX_DENT = 0.45;
constant float RIPPLE_DISTURB_RATE = 2.5;
constant float RIPPLE_DISTURB_RECOVERY = 0.8;
constant float LCD_STN_GAP_MIN = 0.4;
constant float LCD_STN_GAP_STEP = 0.025;
constant int LCD_STN_REST_INDEX = 24;
constant float LCD_STN_STRENGTH = 0.7;
constant float LCD_STN_ON_RETARDATION = 0.47;
constant float3 LCD_STN_COLORS[49] = {
  float3(0.144, 0.074, 0.083),
  float3(0.125, 0.060, 0.118),
  float3(0.111, 0.047, 0.166),
  float3(0.102, 0.038, 0.224),
  float3(0.101, 0.036, 0.292),
  float3(0.104, 0.046, 0.368),
  float3(0.111, 0.073, 0.449),
  float3(0.116, 0.115, 0.534),
  float3(0.119, 0.168, 0.618),
  float3(0.119, 0.230, 0.698),
  float3(0.114, 0.298, 0.773),
  float3(0.108, 0.371, 0.839),
  float3(0.109, 0.447, 0.892),
  float3(0.127, 0.525, 0.932),
  float3(0.168, 0.602, 0.955),
  float3(0.228, 0.676, 0.962),
  float3(0.302, 0.746, 0.950),
  float3(0.385, 0.809, 0.922),
  float3(0.474, 0.864, 0.876),
  float3(0.565, 0.910, 0.816),
  float3(0.656, 0.945, 0.743),
  float3(0.745, 0.968, 0.659),
  float3(0.829, 0.979, 0.567),
  float3(0.906, 0.978, 0.468),
  float3(0.974, 0.964, 0.366),
  float3(1.000, 0.940, 0.261),
  float3(1.000, 0.904, 0.158),
  float3(1.000, 0.859, 0.084),
  float3(1.000, 0.806, 0.121),
  float3(1.000, 0.744, 0.217),
  float3(1.000, 0.677, 0.319),
  float3(1.000, 0.604, 0.419),
  float3(1.000, 0.526, 0.515),
  float3(1.000, 0.445, 0.604),
  float3(1.000, 0.361, 0.685),
  float3(0.962, 0.276, 0.756),
  float3(0.900, 0.196, 0.814),
  float3(0.830, 0.143, 0.859),
  float3(0.753, 0.152, 0.889),
  float3(0.666, 0.215, 0.904),
  float3(0.566, 0.296, 0.903),
  float3(0.447, 0.379, 0.888),
  float3(0.286, 0.460, 0.859),
  float3(0.000, 0.536, 0.819),
  float3(0.000, 0.608, 0.770),
  float3(0.000, 0.673, 0.712),
  float3(0.000, 0.732, 0.651),
  float3(0.000, 0.784, 0.587),
  float3(0.000, 0.827, 0.527)
};
constant float LCD_DISTURB_RETARDATION = 0.12;
constant float LCD_SMEAR_DARKNESS = 0.5;
constant float LCD_DISTURB_RESPONSE = 2.0;
constant float LCD_CROSSTALK_COLUMN = 0.3;
constant float LCD_CROSSTALK_ROW = 0.3;
constant float LCD_CROSSTALK_DRIVER_FLOOR = 0.25;
constant float LCD_CROSSTALK_PRESS_GAIN = 3.0;
constant float LCD_CROSSTALK_MAX = 0.6;
constant float LCD_PRESS_SWITCH_START = 0.02;
constant float LCD_PRESS_SWITCH_FULL = 0.22;
constant float LCD_PRESS_DARKNESS = 0.8;
constant float LCD_BULGE_FADE_START = 0.02;
constant float LCD_BULGE_FADE_FULL = 0.17;
constant float LCD_TILT_EYE_DISTANCE = 2.3;
constant float LCD_VIEW_STRENGTH = 1.3;
constant float LCD_VIEW_RANGE = 0.85;
constant float LCD_VIEW_GAPS = 49.0;
constant float LCD_VIEW_DIRECTIONS = 17.0;
constant int RIPPLE_BEND_RADIUS = 14;
constant float LCD_WARMTH_HEAT_SECONDS = 1.5;
constant float LCD_WARMTH_COOL_SECONDS = 5.0;
constant float LCD_WARMTH_DIFFUSION = 0.02;
constant float LCD_WARMTH_CONTACT_LOAD = 0.04;
constant float LCD_WARMTH_DARKNESS = 0.45;
constant float LCD_WARMTH_RETARDATION = 0.05;
constant float LCD_WARMTH_RESPONSE = 1.0;
constant float LCD_SPACER_PITCH = 0.125;
constant float LCD_SPACER_RADIUS = 0.022;
constant float LCD_SPACER_FILL = 0.5;
constant float LCD_SPACER_SQUEEZE_START = 0.1;
constant float LCD_SPACER_SQUEEZE_FULL = 0.32;
constant float LCD_SPACER_SQUEEZE_RAMP = 0.08;
constant float LCD_SPACER_STRENGTH = 0.55;
constant float LCD_CELL_MAX_STRETCH = 1.04;

inline float hash(uint2 p, uint seed) {
  uint h = p.x * 374761393u + p.y * 668265263u + seed * 1013904223u;
  h = (h ^ (h >> 13)) * 1274126177u;
  return float(h & 0x00FFFFFFu) / float(0x00FFFFFFu);
}

inline float lcdDarkness(float age) {
  float t = saturate(age * 6.0);
  return mix(0.55, 0.92, t);
}

inline float plateDeflection(float x) {
  if (x >= 6.5) return 0.0;
  float xc = clamp(x, 1e-3, 6.0);
  float q = xc * xc * 0.25;
  float ber = 0.0, bei = 0.0, series = 0.0;
  float term = 1.0, harmonic = 0.0;
  for (int k = 0; k < 14; k++) {
    if (k > 0) {
      term *= q / float(k * k);
      harmonic += 1.0 / float(k);
    }
    int m = k & 3;
    if (m == 0) {
      ber += term;
    } else if (m == 1) {
      bei += term;
      series += term * harmonic;
    } else if (m == 2) {
      ber -= term;
    } else {
      bei -= term;
      series -= term * harmonic;
    }
  }
  float kei = -(log(xc * 0.5) + 0.5772156649) * bei - 0.7853981634 * ber + series;
  return -kei * 1.2732395447 * saturate((6.5 - x) / 1.5);
}

inline float rippleSpring(float gap) {
  return gap > 0.0 ? gap * RIPPLE_UNLOADED_STIFFNESS : gap;
}

inline float rippleSealDrag(float2 point, float2 extent, float lengthScale) {
  float2 toEdge = min(point, extent - point);
  float seal = 1.0 - smoothstep(0.0, RIPPLE_SEAL_WIDTH * lengthScale, min(toEdge.x, toEdge.y));
  return 1.0 + RIPPLE_SEAL_DRAG * seal;
}

inline float2 rippleFaceFlux(float flux, float gapA, float gapB, float pressureA, float pressureB,
                             float dt, float drag, float lengthScale) {
  float film = clamp(1.0 + 0.5 * (gapA + gapB), 0.3, 1.5);
  float gradient = (pressureB - pressureA) / RIPPLE_CELL_SIZE;
  float speed = RIPPLE_WAVE_SPEED * lengthScale;
  float drive = speed * speed * film * gradient;
  float next = (flux - dt * drive) / (1.0 + dt * drag / (RIPPLE_FLOW_RELAXATION * film * film));
  return float2(next, next - RIPPLE_FILM_MOBILITY * lengthScale * lengthScale * film * film * film * gradient);
}

inline float3 lcdStnColor(float relative) {
  float position = clamp((relative - LCD_STN_GAP_MIN) / LCD_STN_GAP_STEP, 0.0, 47.999);
  int index = int(position);
  return mix(LCD_STN_COLORS[index], LCD_STN_COLORS[index + 1], position - float(index));
}

inline float lcdRelativeRetardation(float gap, float disturbance, float warmth) {
  return (1.0 + gap) * (1.0 - LCD_DISTURB_RETARDATION * disturbance) * (1.0 - LCD_WARMTH_RETARDATION * warmth);
}

inline float2 lcdViewRay(float2 point, float2 tilt) {
  float3 eye = float3(tilt, sqrt(max(1.0 - dot(tilt, tilt), 0.05))) * LCD_TILT_EYE_DISTANCE;
  return normalize(eye - float3(point, 0.0)).xy;
}

inline float3 lcdViewColor(texture3d<float, access::sample> table, float relative, float2 ray) {
  constexpr sampler trilinear(filter::linear, address::clamp_to_edge);
  float gapIndex = clamp((relative - LCD_STN_GAP_MIN) / LCD_STN_GAP_STEP, 0.0, LCD_VIEW_GAPS - 1.0);
  float2 direction = (clamp(ray / LCD_VIEW_RANGE, -1.0, 1.0) * 0.5 + 0.5) * (LCD_VIEW_DIRECTIONS - 1.0);
  float3 position = (float3(gapIndex, direction) + 0.5)
    / float3(LCD_VIEW_GAPS, LCD_VIEW_DIRECTIONS, LCD_VIEW_DIRECTIONS);
  return table.sample(trilinear, position, level(0.0)).rgb;
}

inline uint rippleMirror(int index, uint count) {
  int period = 2 * int(count);
  int wrapped = ((index % period) + period) % period;
  return uint(wrapped < int(count) ? wrapped : period - 1 - wrapped);
}

inline float lcdSpacerSpeckle(float2 position, float squeeze, float pixelSize, float lengthScale) {
  if (squeeze <= LCD_SPACER_SQUEEZE_START) return 0.0;
  float pitch = LCD_SPACER_PITCH * lengthScale;
  float2 lattice = max(position, 0.0) / pitch;
  float2 base = floor(lattice);
  uint2 bead = uint2(base);
  if (hash(bead, 9173u) > LCD_SPACER_FILL) return 0.0;
  float radius = min(max(LCD_SPACER_RADIUS * lengthScale, pixelSize) / pitch, 0.5);
  float2 centre = mix(float2(radius), float2(1.0 - radius), float2(hash(bead, 2741u), hash(bead, 5519u)));
  float onset = mix(LCD_SPACER_SQUEEZE_START, LCD_SPACER_SQUEEZE_FULL, hash(bead, 7307u));
  float reveal = smoothstep(onset, onset + LCD_SPACER_SQUEEZE_RAMP, squeeze);
  return reveal * (1.0 - smoothstep(0.5 * radius, radius, length(lattice - base - centre)));
}

inline bool gliderCell(uint2 gid, constant GameOfLifeParams &params) {
  if (params.gliderSpawn == 0u) return false;
  uint w = params.simWidth, h = params.simHeight;
  uint lx = (gid.x + w - params.gliderX) % w;
  uint ly = (gid.y + h - params.gliderY) % h;
  if (lx > 2u || ly > 2u) return false;
  if (params.gliderVariant & 1u) lx = 2u - lx;
  if (params.gliderVariant & 2u) ly = 2u - ly;
  uint bit = ly * 3u + lx;
  const uint pattern = (1u << 1) | (1u << 5) | (1u << 6) | (1u << 7) | (1u << 8);
  return (pattern & (1u << bit)) != 0u;
}

kernel void gameOfLifeStep(texture2d<half, access::read>  input   [[texture(0)]],
                           texture2d<half, access::write> output  [[texture(1)]],
                           texture2d<float, access::read> gap     [[texture(2)]],
                           texture2d<float, access::read> warmth  [[texture(3)]],
                           constant GameOfLifeParams &params      [[buffer(0)]],
                           uint2 gid [[thread_position_in_grid]],
                           uint2 tid [[thread_position_in_threadgroup]],
                           uint2 tgid [[threadgroup_position_in_grid]]) {
  const uint w = params.simWidth;
  const uint h = params.simHeight;

  constexpr uint TILE = 18;
  threadgroup half2 tile[TILE * TILE];

  int tileOriginX = int(tgid.x * 16) - 1;
  int tileOriginY = int(tgid.y * 16) - 1;

  uint localIdx = tid.y * 16 + tid.x;
  for (uint idx = localIdx; idx < TILE * TILE; idx += 256) {
    uint tx = idx % TILE;
    uint ty = idx / TILE;
    int gx = tileOriginX + int(tx);
    int gy = tileOriginY + int(ty);
    gx = ((gx % int(w)) + int(w)) % int(w);
    gy = ((gy % int(h)) + int(h)) % int(h);
    half4 c = input.read(uint2(uint(gx), uint(gy)));
    tile[idx] = half2(c.r, c.g);
  }

  threadgroup_barrier(mem_flags::mem_threadgroup);

  if (gid.x >= w || gid.y >= h) return;

  uint lx = tid.x + 1;
  uint ly = tid.y + 1;
  uint myIdx = ly * TILE + lx;

  half2 cell = tile[myIdx];
  bool alive = cell.x > 0.5h;
  float charge = float(cell.y);

  int neighbors = 0;
  for (int dy = -1; dy <= 1; dy++) {
    for (int dx = -1; dx <= 1; dx++) {
      if (dx == 0 && dy == 0) continue;
      half2 n = tile[(ly + dy) * TILE + (lx + dx)];
      if (n.x > 0.5h) neighbors++;
    }
  }

  bool newAlive = alive ? (neighbors == 2 || neighbors == 3) : (neighbors == 3);

  if (!newAlive && params.bass > 0.15) {
    float rng = hash(gid, params.frameCount);
    float threshold = 1.0 - params.spawnRate * params.bass;
    if (rng > threshold) {
      newAlive = true;
    }
  }

  if (!newAlive && alive && params.mid > 0.3) {
    if (neighbors >= 4 && neighbors <= 6) {
      float rng = hash(gid, params.frameCount + 7777u);
      if (rng < params.mid * 0.3) {
        newAlive = true;
      }
    }
  }

  if (gliderCell(gid, params)) {
    newAlive = true;
  }

  uint2 gapMax = uint2(gap.get_width() - 1u, gap.get_height() - 1u);
  uint2 gapLow = min(gid * 4u + 1u, gapMax);
  uint2 gapHigh = min(gid * 4u + 2u, gapMax);
  float4 gapState = 0.25 * (gap.read(gapLow) + gap.read(uint2(gapHigh.x, gapLow.y))
                            + gap.read(uint2(gapLow.x, gapHigh.y)) + gap.read(gapHigh));
  float warm = 0.25 * (warmth.read(gapLow).x + warmth.read(uint2(gapHigh.x, gapLow.y)).x
                       + warmth.read(uint2(gapLow.x, gapHigh.y)).x + warmth.read(gapHigh).x);
  float film = 1.0 + gapState.x;
  float response = clamp(film * film * (1.0 + LCD_DISTURB_RESPONSE * gapState.w)
                         * (1.0 + LCD_WARMTH_RESPONSE * warm), 0.25, 4.0);

  float newCharge = newAlive
    ? min(charge + LCD_CHARGE_PER_STEP / response, 1.0)
    : charge * pow(LCD_DECAY_PER_STEP, 1.0 / response);
  if (newCharge < 1.0 / 255.0) newCharge = 0.0;

  output.write(half4(half(newAlive ? 1.0 : 0.0), half(newCharge), 0.0h, 1.0h), gid);
}

kernel void gameOfLifeLineLoad(texture2d<half, access::read>        sim   [[texture(0)]],
                               texture2d<float, access::read_write> load  [[texture(1)]],
                               constant GameOfLifeParams &params          [[buffer(0)]],
                               uint2 gid [[thread_position_in_grid]]) {
  const uint w = params.simWidth;
  const uint h = params.simHeight;
  if (gid.y == 2u) {
    if (gid.x > 1u) return;
    bool columns = gid.x == 0u;
    uint total = 0u;
    for (uint y = 0u; y < h; y++) {
      uint previousY = (y + h - 1u) % h;
      int net = 0;
      for (uint x = 0u; x < w; x++) {
        int now = sim.read(uint2(x, y)).r > 0.5h ? 1 : 0;
        int before = sim.read(uint2(x, previousY)).r > 0.5h ? 1 : 0;
        if (columns) {
          total += uint(abs(now - before));
        } else {
          net += now - before;
        }
      }
      if (!columns) total += uint(abs(net));
    }
    float mean = float(total) / float(max(w * h, 1u));
    load.write(float4(mix(load.read(gid).x, mean, params.lineBlend), 0.0, 0.0, 1.0), gid);
    return;
  }
  bool column = gid.y == 0u;
  if (gid.y > 1u || gid.x >= (column ? w : h)) return;

  float activity;
  if (column) {
    uint switches = 0u;
    bool before = sim.read(uint2(gid.x, h - 1u)).r > 0.5h;
    for (uint y = 0u; y < h; y++) {
      bool now = sim.read(uint2(gid.x, y)).r > 0.5h;
      if (now != before) switches++;
      before = now;
    }
    activity = float(switches) / float(max(h, 1u));
  } else {
    uint previousY = (gid.x + h - 1u) % h;
    int net = 0;
    for (uint x = 0u; x < w; x++) {
      net += (sim.read(uint2(x, gid.x)).r > 0.5h ? 1 : 0) - (sim.read(uint2(x, previousY)).r > 0.5h ? 1 : 0);
    }
    activity = float(abs(net)) / float(max(w, 1u));
  }
  float previous = load.read(gid).x;
  load.write(float4(mix(previous, activity, params.lineBlend), 0.0, 0.0, 1.0), gid);
}

kernel void gameOfLifePress(texture2d<half, access::write> press     [[texture(0)]],
                            constant GameOfLifeRippleParams &params  [[buffer(0)]],
                            uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= params.gridWidth || gid.y >= params.gridHeight) return;

  float2 position = (float2(gid) + 0.5) * RIPPLE_CELL_SIZE;
  float dent = 0.0;
  for (uint i = 0; i < params.touchCount; i++) {
    float4 touch = params.touches[i];
    float2 offset = position - touch.xy;
    float outside = max(length(offset) - touch.z, 0.0);
    float edge = RIPPLE_CONTACT_EDGE * params.lengthScale;
    float distance = sqrt(outside * outside + edge * edge);
    dent += touch.w * plateDeflection(distance / (RIPPLE_PLATE_LENGTH * params.lengthScale));
  }
  dent = clamp(dent, -0.05, RIPPLE_MAX_DENT);

  press.write(half4(half(-dent), 0.0h, 0.0h, 1.0h), gid);
}

kernel void gameOfLifeGapStep(texture2d<float, access::read>  input   [[texture(0)]],
                              texture2d<half, access::read>   press   [[texture(1)]],
                              texture2d<float, access::write> output  [[texture(2)]],
                              constant GameOfLifeRippleParams &params [[buffer(0)]],
                              uint2 gid [[thread_position_in_grid]]) {
  const uint w = params.gridWidth;
  const uint h = params.gridHeight;
  if (gid.x >= w || gid.y >= h) return;

  uint2 leftId = uint2(gid.x > 0u ? gid.x - 1u : 0u, gid.y);
  uint2 rightId = uint2(min(gid.x + 1u, w - 1u), gid.y);
  uint2 downId = uint2(gid.x, gid.y > 0u ? gid.y - 1u : 0u);
  uint2 upId = uint2(gid.x, min(gid.y + 1u, h - 1u));

  float4 centre = input.read(gid);
  float4 left = input.read(leftId);
  float4 right = input.read(rightId);
  float4 down = input.read(downId);
  float4 up = input.read(upId);

  float pressureCentre = rippleSpring(centre.x) - float(press.read(gid).x);
  float pressureLeft = rippleSpring(left.x) - float(press.read(leftId).x);
  float pressureRight = rippleSpring(right.x) - float(press.read(rightId).x);
  float pressureDown = rippleSpring(down.x) - float(press.read(downId).x);
  float pressureUp = rippleSpring(up.x) - float(press.read(upId).x);

  float dt = params.dt;
  float2 lower = float2(gid) * RIPPLE_CELL_SIZE;
  float2 upper = float2(gid + 1u) * RIPPLE_CELL_SIZE;
  float2 middle = (float2(gid) + 0.5) * RIPPLE_CELL_SIZE;
  float2 extent = float2(float(w), float(h)) * RIPPLE_CELL_SIZE;
  float dragLeft = rippleSealDrag(float2(lower.x, middle.y), extent, params.lengthScale);
  float dragRight = rippleSealDrag(float2(upper.x, middle.y), extent, params.lengthScale);
  float dragDown = rippleSealDrag(float2(middle.x, lower.y), extent, params.lengthScale);
  float dragUp = rippleSealDrag(float2(middle.x, upper.y), extent, params.lengthScale);

  float2 faceLeft = 0.0, faceRight = 0.0, faceDown = 0.0, faceUp = 0.0;

  if (gid.x > 0u) {
    faceLeft = rippleFaceFlux(centre.y, left.x, centre.x, pressureLeft, pressureCentre, dt, dragLeft,
                              params.lengthScale);
  }
  if (gid.x < w - 1u) {
    faceRight = rippleFaceFlux(right.y, centre.x, right.x, pressureCentre, pressureRight, dt, dragRight,
                              params.lengthScale);
  }
  if (gid.y > 0u) {
    faceDown = rippleFaceFlux(centre.z, down.x, centre.x, pressureDown, pressureCentre, dt, dragDown,
                              params.lengthScale);
  }
  if (gid.y < h - 1u) {
    faceUp = rippleFaceFlux(up.z, centre.x, up.x, pressureCentre, pressureUp, dt, dragUp,
                              params.lengthScale);
  }
  float fluxLeft = faceLeft.x, fluxDown = faceDown.x;
  float totalLeft = faceLeft.y, totalRight = faceRight.y, totalDown = faceDown.y, totalUp = faceUp.y;

  float gap = centre.x - dt * ((totalRight - totalLeft) + (totalUp - totalDown)) / RIPPLE_CELL_SIZE;

  float flow = length(0.5 * float2(totalLeft + totalRight, totalDown + totalUp));
  float disturbance = centre.w + dt * (RIPPLE_DISTURB_RATE * flow / params.lengthScale * (1.0 - centre.w)
                                       - centre.w / RIPPLE_DISTURB_RECOVERY);
  disturbance = saturate(disturbance);

  float settle = 1.0 / (1.0 + dt * params.settleRate);
  output.write(float4(gap, fluxLeft, fluxDown, disturbance) * settle, gid);
}

kernel void gameOfLifeBendGather(texture2d<float, access::read>  gap     [[texture(0)]],
                                 texture2d<half, access::read>   press   [[texture(1)]],
                                 texture2d<float, access::write> coarse  [[texture(2)]],
                                 constant GameOfLifeRippleParams &params [[buffer(0)]],
                                 uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= params.gridWidth / 4u || gid.y >= params.gridHeight / 4u) return;

  float total = 0.0;
  for (uint y = 0u; y < 4u; y++) {
    for (uint x = 0u; x < 4u; x++) {
      uint2 texel = gid * 4u + uint2(x, y);
      total += gap.read(texel).x - float(press.read(texel).x);
    }
  }
  coarse.write(float4(total / 16.0, 0.0, 0.0, 1.0), gid);
}

kernel void gameOfLifeBendFilter(texture2d<float, access::read>  coarse  [[texture(0)]],
                                 texture2d<float, access::write> delta   [[texture(1)]],
                                 constant GameOfLifeRippleParams &params [[buffer(0)]],
                                 uint2 gid [[thread_position_in_grid]]) {
  const uint w = params.gridWidth / 4u;
  const uint h = params.gridHeight / 4u;
  if (gid.x >= w || gid.y >= h) return;

  float centre = coarse.read(gid).x;
  float change = 0.0;
  for (int dy = -RIPPLE_BEND_RADIUS; dy <= RIPPLE_BEND_RADIUS; dy++) {
    uint y = rippleMirror(int(gid.y) + dy, h);
    for (int dx = -RIPPLE_BEND_RADIUS; dx <= RIPPLE_BEND_RADIUS; dx++) {
      uint x = rippleMirror(int(gid.x) + dx, w);
      float weight = params.bendKernel[abs(dy) * (RIPPLE_BEND_RADIUS + 1) + abs(dx)];
      change += weight * (coarse.read(uint2(x, y)).x - centre);
    }
  }
  delta.write(float4(change, 0.0, 0.0, 1.0), gid);
}

kernel void gameOfLifeBendApply(texture2d<float, access::read>  input   [[texture(0)]],
                                texture2d<float, access::read>  delta   [[texture(1)]],
                                texture2d<float, access::write> output  [[texture(2)]],
                                constant GameOfLifeRippleParams &params [[buffer(0)]],
                                uint2 gid [[thread_position_in_grid]]) {
  if (gid.x >= params.gridWidth || gid.y >= params.gridHeight) return;

  float2 position = (float2(gid) + 0.5) * 0.25 - 0.5;
  int2 base = int2(floor(position));
  float2 blend = position - float2(base);
  int2 last = int2(int(params.gridWidth / 4u) - 1, int(params.gridHeight / 4u) - 1);
  int2 low = clamp(base, int2(0), last);
  int2 high = clamp(base + 1, int2(0), last);
  float change = mix(mix(delta.read(uint2(low)).x, delta.read(uint2(high.x, low.y)).x, blend.x),
                     mix(delta.read(uint2(low.x, high.y)).x, delta.read(uint2(high)).x, blend.x), blend.y);

  float4 state = input.read(gid);
  state.x += change;
  output.write(state, gid);
}

kernel void gameOfLifeWarmth(texture2d<float, access::read>  input   [[texture(0)]],
                             texture2d<float, access::write> output  [[texture(1)]],
                             constant GameOfLifeRippleParams &params [[buffer(0)]],
                             uint2 gid [[thread_position_in_grid]]) {
  const uint w = params.gridWidth;
  const uint h = params.gridHeight;
  if (gid.x >= w || gid.y >= h) return;

  float centre = input.read(gid).x;
  float left = input.read(uint2(gid.x > 0u ? gid.x - 1u : 0u, gid.y)).x;
  float right = input.read(uint2(min(gid.x + 1u, w - 1u), gid.y)).x;
  float down = input.read(uint2(gid.x, gid.y > 0u ? gid.y - 1u : 0u)).x;
  float up = input.read(uint2(gid.x, min(gid.y + 1u, h - 1u))).x;

  float2 position = (float2(gid) + 0.5) * RIPPLE_CELL_SIZE;
  float contact = 0.0;
  for (uint i = 0; i < params.touchCount; i++) {
    float4 touch = params.touches[i];
    float outside = max(length(position - touch.xy) - touch.z, 0.0);
    contact = max(contact, saturate(touch.w / LCD_WARMTH_CONTACT_LOAD)
                  * (1.0 - smoothstep(0.0, RIPPLE_CONTACT_EDGE * params.lengthScale, outside)));
  }

  float dt = params.dt;
  float spread = LCD_WARMTH_DIFFUSION * params.lengthScale * params.lengthScale
    * (left + right + down + up - 4.0 * centre)
    / (RIPPLE_CELL_SIZE * RIPPLE_CELL_SIZE);
  float next = centre + dt * (spread + contact * (1.0 - centre) / LCD_WARMTH_HEAT_SECONDS
                              - centre / LCD_WARMTH_COOL_SECONDS);
  next = saturate(next) / (1.0 + dt * params.settleRate);

  output.write(float4(next, 0.0, 0.0, 1.0), gid);
}

kernel void gameOfLifeRender(texture2d<half, access::read>  sim     [[texture(0)]],
                             texture2d<float, access::write> output  [[texture(1)]],
                             texture2d<float, access::read>  gap     [[texture(2)]],
                             texture2d<float, access::read>  lineLoad [[texture(3)]],
                             texture2d<float, access::read>  warmth  [[texture(4)]],
                             texture3d<float, access::sample> viewOffTable [[texture(5)]],
                             texture3d<float, access::sample> viewOnTable  [[texture(6)]],
                             constant GameOfLifeParams &params       [[buffer(0)]],
                             uint2 gid [[thread_position_in_grid]]) {
  const uint outW = output.get_width();
  const uint outH = output.get_height();
  if (gid.x >= outW || gid.y >= outH) return;

  bool landscape = outW > outH;
  uint mapW = landscape ? params.simHeight : params.simWidth;
  uint mapH = landscape ? params.simWidth  : params.simHeight;

  float2 fit = float2(float(outW) / float(mapW), float(outH) / float(mapH));
  float2 cellSize = max(max(fit, max(fit.x, fit.y) / LCD_CELL_MAX_STRETCH), 1.0);
  float2 origin = 0.5 * (float2(float(outW), float(outH)) - cellSize * float2(float(mapW), float(mapH)));

  const float3 backlight   = float3(0.605, 0.680, 0.295);
  const float3 pixelDark   = float3(0.180, 0.210, 0.110);
  const float3 gridLine    = float3(0.480, 0.540, 0.240);
  const float3 shadowTint  = float3(0.380, 0.430, 0.190);

  float2 screenUV = float2(float(gid.x), float(gid.y)) / float2(float(outW), float(outH));
  float2 vD = screenUV - float2(0.5, 0.5);
  float vignette = 1.0 - 0.35 * dot(vD, vD) * 4.0;
  vignette = saturate(vignette);

  float2 local = max(float2(gid) - origin, 0.0);
  uint cx = min(uint(local.x / cellSize.x), mapW - 1u);
  uint cy = min(uint(local.y / cellSize.y), mapH - 1u);
  uint sx = landscape ? cy : cx;
  uint sy = landscape ? cx : cy;
  sx = min(sx, params.simWidth  - 1u);
  sy = min(sy, params.simHeight - 1u);

  uint lpx = uint(local.x - float(cx) * cellSize.x);
  uint lpy = uint(local.y - float(cy) * cellSize.y);

  bool onGridLine = (lpx == 0u) || (lpy == 0u);

  float2 mapPos = (local + 0.5) / cellSize;
  float2 gapPos = (landscape ? mapPos.yx : mapPos.xy) / RIPPLE_CELL_SIZE - 0.5;
  int2 gapMax = int2(int(gap.get_width()) - 1, int(gap.get_height()) - 1);
  int2 gapBase = int2(floor(gapPos));
  float2 gapFrac = gapPos - float2(gapBase);
  int2 gap00 = clamp(gapBase, int2(0), gapMax);
  int2 gap11 = clamp(gapBase + 1, int2(0), gapMax);
  float2 state00 = gap.read(uint2(gap00)).xw;
  float2 state10 = gap.read(uint2(gap11.x, gap00.y)).xw;
  float2 state01 = gap.read(uint2(gap00.x, gap11.y)).xw;
  float2 state11 = gap.read(uint2(gap11)).xw;
  float2 gapState = mix(mix(state00, state10, gapFrac.x), mix(state01, state11, gapFrac.x), gapFrac.y);
  float warm = mix(mix(warmth.read(uint2(gap00)).x, warmth.read(uint2(gap11.x, gap00.y)).x, gapFrac.x),
                   mix(warmth.read(uint2(gap00.x, gap11.y)).x, warmth.read(uint2(gap11)).x, gapFrac.x), gapFrac.y);
  bool tilted = dot(params.tilt, params.tilt) > 1e-6;
  bool pressed = abs(gapState.x) > 2e-4 || gapState.y > 2e-3 || warm > 2e-3;
  float retardation = pressed ? lcdRelativeRetardation(gapState.x, gapState.y, warm) : 1.0;
  float3 viewOff = float3(0.0);
  float3 viewOn = float3(0.0);
  if (tilted) {
    float2 point = (float2(gid) + 0.5 - 0.5 * float2(float(outW), float(outH))) / float(max(outW, outH));
    float2 ray = lcdViewRay(point, params.tilt);
    float2 restRay = lcdViewRay(point, float2(0.0));
    viewOff = (lcdViewColor(viewOffTable, retardation, ray) - lcdViewColor(viewOffTable, retardation, restRay))
      * LCD_VIEW_STRENGTH;
    viewOn = (lcdViewColor(viewOnTable, retardation, ray) - lcdViewColor(viewOnTable, retardation, restRay))
      * LCD_VIEW_STRENGTH;
  }
  float3 stnShift = pressed ? lcdStnColor(retardation) - LCD_STN_COLORS[LCD_STN_REST_INDEX] : float3(0.0);
  float3 shift = (stnShift + viewOff) * LCD_STN_STRENGTH;
  float3 pressedDark = pressed ? max(lcdStnColor(retardation * LCD_STN_ON_RETARDATION) + viewOn, 0.0) : pixelDark;
  float pressSwitch = pressed
    ? smoothstep(LCD_PRESS_SWITCH_START, LCD_PRESS_SWITCH_FULL, -gapState.x) * LCD_PRESS_DARKNESS : 0.0;
  float darken = pressed
    ? 1.0 - (1.0 - max(pressSwitch, gapState.y * LCD_SMEAR_DARKNESS)) * (1.0 - warm * LCD_WARMTH_DARKNESS) : 0.0;
  float speckle = pressed
    ? lcdSpacerSpeckle(landscape ? mapPos.yx : mapPos.xy, -gapState.x, 0.9 / min(cellSize.x, cellSize.y),
                       params.lengthScale) * LCD_SPACER_STRENGTH
    : 0.0;
  float3 speckleColor = max(backlight + shift, 0.0) * vignette;
  float3 segmentDark = mix(max(pixelDark + viewOn * LCD_STN_STRENGTH, 0.0), pressedDark, pressSwitch);
  float2 lineRun = (float2(float(sx), float(sy)) + 0.5) / float2(float(params.simWidth), float(params.simHeight));
  float2 lineReach = mix(float2(LCD_CROSSTALK_DRIVER_FLOOR), float2(1.0), lineRun * (2.0 - lineRun));
  float columnQuiet = lineLoad.read(uint2(0u, 2u)).x - lineLoad.read(uint2(sx, 0u)).x;
  float rowQuiet = lineLoad.read(uint2(1u, 2u)).x - lineLoad.read(uint2(sy, 1u)).x;
  float crosstalk = clamp((LCD_CROSSTALK_COLUMN * columnQuiet * lineReach.y
                           + LCD_CROSSTALK_ROW * rowQuiet * lineReach.x)
                          * (1.0 + LCD_CROSSTALK_PRESS_GAIN * saturate(-gapState.x * 4.0)),
                          -LCD_CROSSTALK_MAX, LCD_CROSSTALK_MAX);
  float3 lit = mix(mix(max(backlight + shift, 0.0), pressedDark, darken), segmentDark, crosstalk);
  float bulgeFade = smoothstep(LCD_BULGE_FADE_START, LCD_BULGE_FADE_FULL, gapState.x);
  float contrastLoss = pressed
    ? 1.0 - (1.0 - saturate(-gapState.x * 1.6 + gapState.y * 0.8) * 0.75) * (1.0 - bulgeFade) : 0.0;

  half4 cell = sim.read(uint2(sx, sy));
  bool alive = cell.r > 0.5h;
  float charge = float(cell.g);

  if (onGridLine) {
    float3 lineColor = mix(mix(max(gridLine + shift * 0.8, 0.0), pressedDark, darken), segmentDark, crosstalk) * vignette;
    output.write(float4(saturate(mix(lineColor, speckleColor, speckle)), 1.0), gid);
    return;
  }

  float3 color;

  if (alive) {
    float darkness = lcdDarkness(charge);
    darkness = min(darkness + params.bass * 0.08, 0.95) * (1.0 - contrastLoss);
    float3 segColor = mix(lit, segmentDark, darkness);

    float2 inner = float2(float(lpx), float(lpy)) / cellSize;
    float depthShade = 1.0 - saturate((inner.x + inner.y - 1.0) * 0.8) * 0.20;
    float depthLight = saturate((1.0 - inner.x - inner.y) * 0.6) * 0.08;
    segColor *= depthShade;
    segColor += depthLight;

    color = segColor * vignette;
  } else {
    const uint shadowPx = max(2u, uint(min(cellSize.x, cellSize.y) / 3.0));
    float shadowStrength = 0.0;

    if (lpx < shadowPx) {
      uint ncx = (cx > 0u) ? cx - 1u : mapW - 1u;
      uint nsx = landscape ? cy : ncx;
      uint nsy = landscape ? ncx : cy;
      nsx = min(nsx, params.simWidth - 1u);
      nsy = min(nsy, params.simHeight - 1u);
      half4 leftCell = sim.read(uint2(nsx, nsy));
      if (leftCell.r > 0.5h) {
        float fade = 1.0 - float(lpx) / float(shadowPx);
        shadowStrength = max(shadowStrength, fade * 0.55);
      }
    }

    if (lpy < shadowPx) {
      uint ncy = (cy > 0u) ? cy - 1u : mapH - 1u;
      uint nsx = landscape ? ncy : cx;
      uint nsy = landscape ? cx  : ncy;
      nsx = min(nsx, params.simWidth - 1u);
      nsy = min(nsy, params.simHeight - 1u);
      half4 aboveCell = sim.read(uint2(nsx, nsy));
      if (aboveCell.r > 0.5h) {
        float fade = 1.0 - float(lpy) / float(shadowPx);
        shadowStrength = max(shadowStrength, fade * 0.55);
      }
    }

    if (lpx < shadowPx && lpy < shadowPx) {
      uint ncx = (cx > 0u) ? cx - 1u : mapW - 1u;
      uint ncy = (cy > 0u) ? cy - 1u : mapH - 1u;
      uint nsx = landscape ? ncy : ncx;
      uint nsy = landscape ? ncx : ncy;
      nsx = min(nsx, params.simWidth - 1u);
      nsy = min(nsy, params.simHeight - 1u);
      half4 diagCell = sim.read(uint2(nsx, nsy));
      if (diagCell.r > 0.5h) {
        float fadeX = 1.0 - float(lpx) / float(shadowPx);
        float fadeY = 1.0 - float(lpy) / float(shadowPx);
        shadowStrength = max(shadowStrength, min(fadeX, fadeY) * 0.45);
      }
    }

    float3 baseColor = lit * (1.0 - 0.025) * vignette;
    color = mix(baseColor, mix(max(shadowTint + shift * 0.63, 0.0), pressedDark, darken) * vignette, shadowStrength * (1.0 - contrastLoss));

    float ghost = saturate(charge * 6.0);
    if (ghost > 0.0) {
      float3 ghostColor = mix(lit, segmentDark, 0.92 * (1.0 - contrastLoss)) * vignette;
      color = mix(color, ghostColor, ghost * 0.6);
    }
  }

  color = mix(color, speckleColor, speckle);

  float rowLine = 1.0 - 0.012 * float(gid.y % 2u);
  color *= rowLine;

  output.write(float4(saturate(color), 1.0), gid);
}
