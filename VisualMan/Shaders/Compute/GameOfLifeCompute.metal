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
};

struct GameOfLifeRippleParams {
  float4 touches[8];
  uint touchCount;
  float dt;
  uint gridWidth;
  uint gridHeight;
};

constant float LCD_CHARGE_PER_STEP = 1.0 / 32.0;
constant float LCD_DECAY_PER_STEP = 0.45;

constant float RIPPLE_CELL_SIZE = 0.25;
constant float RIPPLE_WAVE_SPEED = 30.0;
constant float RIPPLE_FLOW_RELAXATION = 0.02;
constant float RIPPLE_SEAL_WIDTH = 3.0;
constant float RIPPLE_SEAL_DRAG = 10.0;
constant float RIPPLE_FILM_MOBILITY = 1.5;
constant float RIPPLE_UNLOADED_STIFFNESS = 0.6;
constant float RIPPLE_PLATE_LENGTH = 0.7;
constant float RIPPLE_CONTACT_EDGE = 0.3;
constant float RIPPLE_MAX_DENT = 0.45;
constant float RIPPLE_DISTURB_RATE = 0.8;
constant float RIPPLE_DISTURB_RECOVERY = 0.6;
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
constant float LCD_PRESS_SWITCH_START = 0.02;
constant float LCD_PRESS_SWITCH_FULL = 0.22;
constant float LCD_PRESS_DARKNESS = 0.8;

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

inline float2 rippleFaceFlux(float flux, float gapA, float gapB, float pressureA, float pressureB,
                             float dt, float drag) {
  float film = clamp(1.0 + 0.5 * (gapA + gapB), 0.3, 1.5);
  float gradient = (pressureB - pressureA) / RIPPLE_CELL_SIZE;
  float drive = RIPPLE_WAVE_SPEED * RIPPLE_WAVE_SPEED * film * gradient;
  float next = (flux - dt * drive) / (1.0 + dt * drag / (RIPPLE_FLOW_RELAXATION * film * film));
  return float2(next, next - RIPPLE_FILM_MOBILITY * film * film * film * gradient);
}

inline float3 lcdStnColor(float relative) {
  float position = clamp((relative - LCD_STN_GAP_MIN) / LCD_STN_GAP_STEP, 0.0, 47.999);
  int index = int(position);
  return mix(LCD_STN_COLORS[index], LCD_STN_COLORS[index + 1], position - float(index));
}

inline float lcdRelativeRetardation(float gap, float disturbance) {
  return (1.0 + gap) * (1.0 - LCD_DISTURB_RETARDATION * disturbance);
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

  float newCharge = newAlive ? min(charge + LCD_CHARGE_PER_STEP, 1.0) : charge * LCD_DECAY_PER_STEP;
  if (newCharge < 1.0 / 255.0) newCharge = 0.0;

  output.write(half4(half(newAlive ? 1.0 : 0.0), half(newCharge), 0.0h, 1.0h), gid);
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
    float distance = sqrt(outside * outside + RIPPLE_CONTACT_EDGE * RIPPLE_CONTACT_EDGE);
    dent += touch.w * plateDeflection(distance / RIPPLE_PLATE_LENGTH);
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
  float2 cell = (float2(gid) + 0.5) * RIPPLE_CELL_SIZE;
  float2 extent = float2(float(w), float(h)) * RIPPLE_CELL_SIZE;
  float2 toEdge = min(cell, extent - cell);
  float seal = 1.0 - smoothstep(0.0, RIPPLE_SEAL_WIDTH, min(toEdge.x, toEdge.y));
  float drag = 1.0 + RIPPLE_SEAL_DRAG * seal;

  float2 faceLeft = 0.0, faceRight = 0.0, faceDown = 0.0, faceUp = 0.0;

  if (gid.x > 0u) {
    faceLeft = rippleFaceFlux(centre.y, left.x, centre.x, pressureLeft, pressureCentre, dt, drag);
  }
  if (gid.x < w - 1u) {
    faceRight = rippleFaceFlux(right.y, centre.x, right.x, pressureCentre, pressureRight, dt, drag);
  }
  if (gid.y > 0u) {
    faceDown = rippleFaceFlux(centre.z, down.x, centre.x, pressureDown, pressureCentre, dt, drag);
  }
  if (gid.y < h - 1u) {
    faceUp = rippleFaceFlux(up.z, centre.x, up.x, pressureCentre, pressureUp, dt, drag);
  }
  float fluxLeft = faceLeft.x, fluxDown = faceDown.x;
  float totalLeft = faceLeft.y, totalRight = faceRight.y, totalDown = faceDown.y, totalUp = faceUp.y;

  float gap = centre.x - dt * ((totalRight - totalLeft) + (totalUp - totalDown)) / RIPPLE_CELL_SIZE;
  gap = clamp(gap, -0.7, 0.7);

  float flow = length(0.5 * float2(totalLeft + totalRight, totalDown + totalUp));
  float disturbance = centre.w + dt * (RIPPLE_DISTURB_RATE * flow * (1.0 - centre.w)
                                       - centre.w / RIPPLE_DISTURB_RECOVERY);
  disturbance = saturate(disturbance);

  output.write(float4(gap, fluxLeft, fluxDown, disturbance), gid);
}

kernel void gameOfLifeRender(texture2d<half, access::read>  sim     [[texture(0)]],
                             texture2d<float, access::write> output  [[texture(1)]],
                             texture2d<float, access::read>  gap     [[texture(2)]],
                             constant GameOfLifeParams &params       [[buffer(0)]],
                             uint2 gid [[thread_position_in_grid]]) {
  const uint outW = output.get_width();
  const uint outH = output.get_height();
  if (gid.x >= outW || gid.y >= outH) return;

  bool landscape = outW > outH;
  uint mapW = landscape ? params.simHeight : params.simWidth;
  uint mapH = landscape ? params.simWidth  : params.simHeight;

  uint cellPx = max(1u, min(outW / mapW, outH / mapH));
  uint gridW = cellPx * mapW;
  uint gridH = cellPx * mapH;
  uint offX = (outW - gridW) / 2u;
  uint offY = (outH - gridH) / 2u;

  const float3 backlight   = float3(0.605, 0.680, 0.295);
  const float3 pixelDark   = float3(0.180, 0.210, 0.110);
  const float3 gridLine    = float3(0.480, 0.540, 0.240);
  const float3 shadowTint  = float3(0.380, 0.430, 0.190);
  const float3 bezelColor  = float3(0.350, 0.400, 0.180);

  float2 screenUV = float2(float(gid.x), float(gid.y)) / float2(float(outW), float(outH));
  float2 vD = screenUV - float2(0.5, 0.5);
  float vignette = 1.0 - 0.35 * dot(vD, vD) * 4.0;
  vignette = saturate(vignette);

  if (gid.x < offX || gid.y < offY || gid.x >= offX + gridW || gid.y >= offY + gridH) {
    output.write(float4(bezelColor * vignette * 0.8, 1.0), gid);
    return;
  }

  uint lx = gid.x - offX;
  uint ly = gid.y - offY;
  uint cx = lx / cellPx;
  uint cy = ly / cellPx;
  uint sx = landscape ? cy : cx;
  uint sy = landscape ? cx : cy;
  sx = min(sx, params.simWidth  - 1u);
  sy = min(sy, params.simHeight - 1u);

  uint lpx = lx % cellPx;
  uint lpy = ly % cellPx;
  float cellPxF = float(cellPx);

  bool onGridLine = (lpx == 0u) || (lpy == 0u);

  float2 mapPos = (float2(float(lx), float(ly)) + 0.5) / cellPxF;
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
  bool pressed = abs(gapState.x) > 2e-4 || gapState.y > 2e-3;
  float retardation = lcdRelativeRetardation(gapState.x, gapState.y);
  float3 shift = pressed
    ? (lcdStnColor(retardation) - LCD_STN_COLORS[LCD_STN_REST_INDEX]) * LCD_STN_STRENGTH : float3(0.0);
  float3 pressedDark = pressed ? lcdStnColor(retardation * LCD_STN_ON_RETARDATION) : pixelDark;
  float pressSwitch = pressed
    ? smoothstep(LCD_PRESS_SWITCH_START, LCD_PRESS_SWITCH_FULL, -gapState.x) * LCD_PRESS_DARKNESS : 0.0;
  float3 lit = mix(max(backlight + shift, 0.0), pressedDark, pressSwitch);
  float3 segmentDark = mix(pixelDark, pressedDark, pressSwitch);
  float contrastLoss = pressed ? saturate(-gapState.x * 1.6 + gapState.y * 0.8) * 0.75 : 0.0;

  half4 cell = sim.read(uint2(sx, sy));
  bool alive = cell.r > 0.5h;
  float charge = float(cell.g);

  if (onGridLine) {
    output.write(float4(saturate(mix(max(gridLine + shift * 0.8, 0.0), pressedDark, pressSwitch) * vignette), 1.0), gid);
    return;
  }

  float3 color;

  if (alive) {
    float darkness = lcdDarkness(charge);
    darkness = min(darkness + params.bass * 0.08, 0.95) * (1.0 - contrastLoss);
    float3 segColor = mix(lit, segmentDark, darkness);

    float2 inner = float2(float(lpx), float(lpy)) / cellPxF;
    float depthShade = 1.0 - saturate((inner.x + inner.y - 1.0) * 0.8) * 0.20;
    float depthLight = saturate((1.0 - inner.x - inner.y) * 0.6) * 0.08;
    segColor *= depthShade;
    segColor += depthLight;

    color = segColor * vignette;
  } else {
    const uint shadowPx = max(2u, cellPx / 3u);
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
    color = mix(baseColor, mix(max(shadowTint + shift * 0.63, 0.0), pressedDark, pressSwitch) * vignette, shadowStrength * (1.0 - contrastLoss));

    float ghost = saturate(charge * 6.0);
    if (ghost > 0.0) {
      float3 ghostColor = mix(lit, segmentDark, 0.92 * (1.0 - contrastLoss)) * vignette;
      color = mix(color, ghostColor, ghost * 0.6);
    }
  }

  float rowLine = 1.0 - 0.012 * float(gid.y % 2u);
  color *= rowLine;

  output.write(float4(saturate(color), 1.0), gid);
}
