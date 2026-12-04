#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float itemWidth;
    float itemHeight;
    float skewPx;
    float radius;
    float borderWidth;
    float bend;
    vec4 borderColor;
};

layout(binding = 1) uniform sampler2D source;

float sdShearedRoundedBox(vec2 p, vec2 bIn, vec4 radii, float skew)
{
    float sx = skew * 0.5;
    vec2 b = max(bIn - vec2(abs(sx), 0.0), vec2(1.0));
    float det = b.x * b.y;
    float safeDet = max(abs(det), 1.0);
    vec2 q = vec2((b.y * p.x + sx * p.y) / safeDet * b.x,
                  (b.x * p.y) / safeDet * b.y);
    bool top = q.y < 0.0;
    bool left = q.x < 0.0;
    float r = top ? (left ? radii.x : radii.y) : (left ? radii.w : radii.z);
    r = min(r, min(b.x, b.y));
    vec2 d = abs(q) - b + vec2(r);
    return min(max(d.x, d.y), 0.0) + length(max(d, vec2(0.0))) - r;
}

void main()
{
    vec2 size = max(vec2(itemWidth, itemHeight), vec2(2.0));
    vec2 halfSize = size * 0.5;
    vec2 p = (qt_TexCoord0 - 0.5) * size;

    float b = clamp(bend, -2.4, 2.4);
    float yn = p.y / max(halfSize.y, 1.0);
    vec2 loc = p;
    // Ryoku jelly/bow edge deformation proportional to horizontal scroll velocity
    loc.x -= b * min(halfSize.x, 120.0) * 0.48 * yn * yn;
    loc.y *= 1.0 + abs(b) * 0.10 * (1.0 - clamp(abs(loc.x / max(halfSize.x, 1.0)), 0.0, 1.0));

    // Slight inset so bowed corners never clip against the quad bounds
    float margin = 6.0;
    vec2 boxHalf = max(halfSize - vec2(margin), vec2(2.0));
    float d = sdShearedRoundedBox(loc, boxHalf, vec4(radius), skewPx);

    float fillAlpha = 1.0 - smoothstep(-0.75, 0.75, d);
    if (fillAlpha <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 uv = clamp(loc / (boxHalf * 2.0) + 0.5, vec2(0.0), vec2(1.0));
    float ca = abs(b) * 0.006;
    vec4 texCol;
    if (ca > 0.0005) {
        texCol.r = texture(source, vec2(clamp(uv.x + ca, 0.0, 1.0), uv.y)).r;
        texCol.g = texture(source, uv).g;
        texCol.b = texture(source, vec2(clamp(uv.x - ca, 0.0, 1.0), uv.y)).b;
        texCol.a = texture(source, uv).a;
    } else {
        texCol = texture(source, uv);
    }

    vec3 rgb = texCol.rgb;
    if (borderWidth > 0.01) {
        float borderMask = (1.0 - smoothstep(-0.75, 0.75, d)) * smoothstep(-borderWidth - 0.75, -borderWidth + 0.75, d);
        rgb = mix(rgb, borderColor.rgb, borderMask * borderColor.a);
    }

    fragColor = vec4(rgb * fillAlpha, fillAlpha) * qt_Opacity;
}
