//
//  RecordShader.metal
//  VisualMan
//
//  Created by Aadit Bagdi on 12/8/26.
//

#include <metal_stdlib>
using namespace metal;

constant bool recordHDR [[function_constant(0)]];
constant bool recordSourceLinear [[function_constant(1)]];
constant bool recordSourceP3 [[function_constant(2)]];

struct RecordVertexOut {
  float4 position [[position]];
  float2 uv;
};

constant float recordHLGReferenceWhite = 0.2649;
constant float recordHLGKnee = 0.75;

static float3 recordDecodeSource(float3 c) {
  if (recordSourceLinear) {
    return c;
  }
  return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045);
}

static float3 recordToOutputPrimaries(float3 c) {
  if (recordHDR) {
    if (recordSourceP3) {
      return float3x3(float3(0.753833, 0.045744, -0.001210),
                      float3(0.198597, 0.941777, 0.017604),
                      float3(0.047570, 0.012479, 0.983606)) * c;
    }
    return float3x3(float3(0.627404, 0.069097, 0.016391),
                    float3(0.329283, 0.919540, 0.088013),
                    float3(0.043313, 0.011362, 0.895595)) * c;
  }
  if (recordSourceP3) {
    return float3x3(float3(1.224940, -0.042057, -0.019638),
                    float3(-0.224940, 1.042057, -0.078636),
                    float3(0.0, 0.0, 1.098274)) * c;
  }
  return c;
}

static float3 recordHLG(float3 linear) {
  float3 e = max(linear, 0.0) * recordHLGReferenceWhite;
  float3 over = max(e - recordHLGKnee, 0.0);
  float headroom = 1.0 - recordHLGKnee;
  e = min(e, recordHLGKnee) + headroom * (1.0 - exp(-over / headroom));
  const float a = 0.17883277;
  const float b = 0.28466892;
  const float c = 0.55991073;
  return select(a * log(max(12.0 * e - b, 1e-6)) + c, sqrt(3.0 * e), e <= 1.0 / 12.0);
}

static float3 recordRec709(float3 linear) {
  float3 l = saturate(linear);
  return select(1.099 * pow(l, 0.45) - 0.099, 4.5 * l, l < 0.018);
}

static float3 recordEncode(float3 sourceColor) {
  float3 linear = recordToOutputPrimaries(recordDecodeSource(sourceColor));
  return recordHDR ? recordHLG(linear) : recordRec709(linear);
}

static float3 recordLumaWeights() {
  return recordHDR ? float3(0.2627, 0.6780, 0.0593) : float3(0.2126, 0.7152, 0.0722);
}

static float recordQuantize(float code) {
  return recordHDR ? round(code) * 64.0 / 65535.0 : round(code) / 255.0;
}

[[vertex]]
RecordVertexOut recordVertex(uint vid [[vertex_id]]) {
  RecordVertexOut out;
  float2 positions[3] = {
    float2(-1.0, -1.0),
    float2( 3.0, -1.0),
    float2(-1.0,  3.0)
  };
  out.position = float4(positions[vid], 0.0, 1.0);
  out.uv = float2(positions[vid].x * 0.5 + 0.5,
                  1.0 - (positions[vid].y * 0.5 + 0.5));
  return out;
}

[[fragment]]
float4 recordLumaFragment(RecordVertexOut in [[stage_in]],
                          texture2d<float> src [[texture(0)]]) {
  constexpr sampler s(filter::linear, address::clamp_to_edge);
  float3 rgb = recordEncode(src.sample(s, in.uv).rgb);
  float y = dot(rgb, recordLumaWeights());
  float code = recordHDR ? 64.0 + 876.0 * y : 16.0 + 219.0 * y;
  return float4(recordQuantize(code), 0.0, 0.0, 1.0);
}

[[fragment]]
float4 recordChromaFragment(RecordVertexOut in [[stage_in]],
                            texture2d<float> src [[texture(0)]]) {
  constexpr sampler s(filter::linear, address::clamp_to_edge);
  float2 dx = dfdx(in.uv) * 0.25;
  float2 dy = dfdy(in.uv) * 0.25;
  float3 rgb = (recordEncode(src.sample(s, in.uv - dx - dy).rgb)
                + recordEncode(src.sample(s, in.uv + dx - dy).rgb)
                + recordEncode(src.sample(s, in.uv - dx + dy).rgb)
                + recordEncode(src.sample(s, in.uv + dx + dy).rgb)) * 0.25;
  float3 k = recordLumaWeights();
  float y = dot(rgb, k);
  float cb = (rgb.b - y) / (2.0 * (1.0 - k.b));
  float cr = (rgb.r - y) / (2.0 * (1.0 - k.r));
  float2 code = recordHDR ? 512.0 + 896.0 * float2(cb, cr) : 128.0 + 224.0 * float2(cb, cr);
  return float4(recordQuantize(code.x), recordQuantize(code.y), 0.0, 1.0);
}
