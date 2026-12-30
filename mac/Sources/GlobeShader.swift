/// The globe shader, ported from cobe 2.0.1 (MIT, (c) 2021 Shu Ding, see Resources/cobe-LICENSE.txt).
/// Same maths as the web app's globe, so both look alike. Compiled at launch: no Metal toolchain needed to build.
let globeShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Globe {
  float2 size;      // pixels
  float phi, theta;
  float4 base;
  float4 glow;
  float brightness, diffuse, dark, opacity;
  float samples, elevation;
};
struct Marker { float4 posSize; float4 color; };

constant float PI = 3.141593;

static float3x3 view(float a, float b) {
  float c = cos(a), d = cos(b), e = sin(a), f = sin(b);
  return float3x3(d, f*e, -f*c,  0, c, e,  f, d*-e, d*c);
}

// Nearest point of a Fibonacci sphere lattice; `dist` is how far away it is.
static float3 lattice(float3 c, float k, thread float &dist) {
  c = c.xzy;
  float q = max(2.0, floor(log2(2.236068*k*PI*max(1.0 - c.z*c.z, 1e-9)) * 0.72021));
  float2 g = floor(pow(1.618034, q)/2.236068*float2(1, 1.618034) + 0.5);
  float2 d = fract((g + 1.0)*0.618034)*6.283185 - 3.883222;
  float2 e = -2.0*g;
  float2 f = float2(atan2(c.y, c.x), c.z - 1.0);
  float2 r = floor(float2(e.y*f.x - d.y*(f.y*k + 1.0), -e.x*f.x + d.x*(f.y*k + 1.0)) / (d.x*e.y - e.x*d.y));
  float best = PI;
  float3 found = float3(0);
  for (int h = 0; h < 4; h++) {
    float j = dot(g, r + float2(h % 2, h / 2));
    if (j > k) continue;
    // j * golden ratio, summed bit by bit to keep precision.
    float a = j, b = 0.0;
    if (a >= 16384.) { a -= 16384.; b += .868872; }
    if (a >= 8192.) { a -= 8192.; b += .934436; }
    if (a >= 4096.) { a -= 4096.; b += .467218; }
    if (a >= 2048.) { a -= 2048.; b += .733609; }
    if (a >= 1024.) { a -= 1024.; b += .866804; }
    if (a >= 512.) { a -= 512.; b += .433402; }
    if (a >= 256.) { a -= 256.; b += .216701; }
    if (a >= 128.) { a -= 128.; b += .108351; }
    if (a >= 64.) { a -= 64.; b += .554175; }
    if (a >= 32.) { a -= 32.; b += .777088; }
    if (a >= 16.) { a -= 16.; b += .888544; }
    if (a >= 8.) { a -= 8.; b += .944272; }
    if (a >= 4.) { a -= 4.; b += .472136; }
    if (a >= 2.) { a -= 2.; b += .236068; }
    if (a >= 1.) { a -= 1.; b += .618034; }
    float l = fract(b)*6.283185, i = 1.0 - 2.0*j/k, m = sqrt(max(1.0 - i*i, 0.0));
    float3 p = float3(cos(l)*m, sin(l)*m, i);
    float dd = length(c - p);
    if (dd < best) { best = dd; found = p; }
  }
  dist = best;
  return found.xzy;
}

vertex float4 globeVertex(uint id [[vertex_id]]) {
  return float4(float2((id << 1) & 2, id & 2)*2.0 - 1.0, 0, 1);
}

fragment float4 globeFragment(float4 pos [[position]], constant Globe &u [[buffer(0)]],
                              texture2d<float> map [[texture(0)]]) {
  constexpr sampler nearestRepeat(filter::nearest, address::repeat);
  float2 b = pos.xy/u.size*2.0 - 1.0;
  b.y = -b.y; // Metal counts rows from the top, GL from the bottom
  b.x *= u.size.x/u.size.y;
  float a = dot(b, b), f;
  float4 l = float4(0);
  if (a <= 0.64) {
    float g;
    float3 h = normalize(float3(b, sqrt(0.64 - a)));
    float i = h.z;
    float3 d = lattice(h*view(u.theta, u.phi), u.samples, g);
    float j = asin(clamp(d.y, -1.0, 1.0));
    float e = acos(clamp(-d.x/cos(j), -1.0, 1.0));
    e = d.z < 0.0 ? -e : e;
    float land = map.sample(nearestRepeat, float2(e*0.5/PI, -(j/PI + 0.5))).r;
    float dots = 1.0 - smoothstep(0.0, 8e-3, g);
    float q = land*dots*pow(i, u.diffuse)*u.brightness;
    float3 rgb = u.base.rgb*(mix((1.0 - q)*pow(i, 0.4), q, u.dark) + 0.1) + pow(1.0 - i, 4.0)*u.glow.rgb;
    l = float4(rgb, 1)*(1.0 + u.opacity)*0.5;
    float t = saturate(0.2/min(a - 0.64, -1e-6));
    f = (1.0 - a)*(1.0 - a)*t*t*(3.0 - 2.0*t);
  } else {
    float r = sqrt(0.2/(a - 0.64));
    f = smoothstep(0.5, 1.0, r/(r + 1.0));
  }
  return saturate(l + float4(f*u.glow.rgb, f));
}

struct MarkerOut { float4 pos [[position]]; float2 m; float3 color; };

vertex MarkerOut markerVertex(uint id [[vertex_id]], uint inst [[instance_id]],
                              constant Globe &u [[buffer(0)]], constant Marker *markers [[buffer(1)]]) {
  float2 n = float2(id & 1, id >> 1)*2.0 - 1.0;
  float4 mk = markers[inst].posSize;
  float c = cos(u.theta), d = sin(u.theta), e = cos(u.phi), f = sin(u.phi);
  float3 a = mk.xyz*(0.8 + u.elevation);
  float3 l = float3(e*a.x + f*a.z, f*d*a.x + c*a.y - e*d*a.z, -f*c*a.x + d*a.y + e*c*a.z);
  MarkerOut o;
  o.m = n;
  o.color = markers[inst].color.rgb;
  o.pos = (l.z < 0.0 && length(l.xy) < 0.8) ? float4(2, 2, 0, 1)
        : float4((l.xy + n*mk.w*2.0)*float2(u.size.y/u.size.x, 1), 0, 1);
  return o;
}

fragment float4 markerFragment(MarkerOut in [[stage_in]]) {
  float r = length(in.m), w = fwidth(r)*0.5;
  float a = 1.0 - smoothstep(0.25 - w, 0.25 + w, r); // cobe cuts a hard edge; this one is anti-aliased
  if (a <= 0.0) discard_fragment();
  return float4(in.color, a);
}
"""
