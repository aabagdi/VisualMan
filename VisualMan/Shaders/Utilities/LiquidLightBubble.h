//
//  LiquidLightBubble.h
//  VisualMan
//
//  Created by Aadit Bagdi on 12/26/26.
//

#ifndef LiquidLightBubble_h
#define LiquidLightBubble_h

#include <metal_stdlib>
using namespace metal;

struct Bubble {
  float2 position;
  float angle;
  float radius;
  float halfLength;
  float bend;
  float wobble;
  float age;
  float life;
  float tint;
  float core;
  float host;
};

constant float BUBBLE_GROWTH = 0.9;
constant float BUBBLE_POP = 0.14;
constant float BUBBLE_CORE = 0.90;

inline bool bubbleAlive(Bubble bubble) {
  return bubble.life > 0.0 && bubble.age < bubble.life;
}

inline float bubbleGrown(Bubble bubble) {
  float popping = saturate((bubble.age - bubble.life + BUBBLE_POP) / BUBBLE_POP);
  return smoothstep(0.0, BUBBLE_GROWTH, bubble.age) * (1.0 + 0.2 * popping);
}

inline float bubbleOpacity(Bubble bubble) {
  return saturate((bubble.life - bubble.age) / BUBBLE_POP);
}

inline float2 bubbleAxis(Bubble bubble) {
  return float2(cos(bubble.angle), sin(bubble.angle));
}

struct BubbleShape {
  float2 arm;
  float radius;
  float away;
};

inline BubbleShape bubbleShape(Bubble bubble, float2 offset) {
  float grown = max(bubbleGrown(bubble), 1e-3);
  float radius = bubble.radius * grown;
  float halfLength = bubble.halfLength * grown;
  float2 axis = bubbleAxis(bubble);
  float2 local = float2(dot(offset, axis), dot(offset, float2(-axis.y, axis.x)));
  if (halfLength > 0.0) {
    float along = clamp(local.x / (halfLength + radius), -1.0, 1.0);
    local.y -= bubble.bend * halfLength * (along * along - 0.35);
  }
  float2 spine = float2(clamp(local.x, -halfLength, halfLength), 0.0);
  BubbleShape shape;
  shape.arm = local - spine;
  shape.away = length(shape.arm);
  if (bubble.wobble > 0.0) {
    float turn = atan2(local.y, local.x);
    float sway = bubble.age * 0.9 + bubble.tint * 5.0;
    radius *= 1.0
              + bubble.wobble
                    * (0.55 * cos(2.0 * turn + 0.6 * sway) + 0.35 * cos(3.0 * turn - sway)
                       + 0.22 * cos(5.0 * turn + 1.3 * sway + 2.0));
  }
  shape.radius = radius;
  shape.arm = axis * shape.arm.x + float2(-axis.y, axis.x) * shape.arm.y;
  return shape;
}

#endif
