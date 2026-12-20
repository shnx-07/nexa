#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float itemWidth;
    float itemHeight;
    float texWidth;
    float texHeight;
    float offsetX;
    float offsetY;
    float strength;
    float tiltStrength;
    float lightStrength;
    float overscan;
    float focusX;
    float focusY;
    float subjectThreshold;
    float feather;
};

layout(binding = 1) uniform sampler2D wallTex;
layout(binding = 2) uniform sampler2D depthTex;

vec2 coverUv(vec2 uv)
{
    float sw = max(itemWidth, 1.0);
    float sh = max(itemHeight, 1.0);
    float tw = max(texWidth, 1.0);
    float th = max(texHeight, 1.0);

    float sAspect = sw / sh;
    float tAspect = tw / th;

    vec2 scale = vec2(1.0);
    if (tAspect > sAspect) {
        scale.x = sAspect / tAspect;
    } else {
        scale.y = tAspect / sAspect;
    }

    float zoom = max(overscan, 1.001);
    vec2 centered = (uv - 0.5) * (scale / zoom) + 0.5;
    return clamp(centered, vec2(0.001), vec2(0.999));
}

void main()
{
    vec2 baseUv = coverUv(qt_TexCoord0);
    vec2 cursor = vec2(clamp(offsetX, -1.1, 1.1), clamp(offsetY, -1.1, 1.1));
    vec2 maxShift = cursor * strength;
    float shiftLen = length(maxShift);

    vec2 hitUv = baseUv;
    float finalDepth = 0.0;

    if (shiftLen < 0.00015) {
        finalDepth = texture(depthTex, baseUv).r;
    } else {
        vec2 focusPivot = vec2(clamp(focusX, 0.1, 0.9), clamp(focusY, 0.1, 0.9));
        vec2 relFocus = baseUv - focusPivot;
        float subjectTilt = (relFocus.x * cursor.x + relFocus.y * cursor.y) * tiltStrength;
        vec2 localShift = maxShift + relFocus * subjectTilt;

        const int STEPS = 10;
        float stepSize = 1.0 / float(STEPS);
        float rayH = 1.0;
        vec2 prevUv = clamp(baseUv - localShift * rayH, vec2(0.001), vec2(0.999));
        float prevDepth = texture(depthTex, prevUv).r;
        float prevDiff = rayH - prevDepth;

        if (prevDiff <= 0.0 && prevDepth > 0.12) {
            hitUv = prevUv;
            finalDepth = prevDepth;
        } else {
            for (int i = 1; i <= STEPS; ++i) {
                rayH = 1.0 - float(i) * stepSize;
                vec2 currUv = clamp(baseUv - localShift * rayH, vec2(0.001), vec2(0.999));
                float d = texture(depthTex, currUv).r;
                float diff = rayH - d;

                if (diff <= 0.0 && d > 0.10) {
                    float denom = max(prevDiff - diff, 0.0001);
                    float w = clamp(prevDiff / denom, 0.0, 1.0);
                    hitUv = mix(prevUv, currUv, w);
                    finalDepth = mix(prevDepth, d, w);
                    break;
                }

                prevUv = currUv;
                prevDepth = d;
                prevDiff = diff;
            }
        }
    }

    float f = max(feather, 0.015);
    float mask = smoothstep(subjectThreshold - f, subjectThreshold + f, finalDepth);
    if (mask <= 0.002) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 col = texture(wallTex, hitUv);
    vec3 rgb = col.rgb;

    if (lightStrength > 0.001 && finalDepth > 0.14) {
        vec2 eps = vec2(1.0 / 640.0, 1.0 / 360.0);
        float dL = texture(depthTex, clamp(hitUv - vec2(eps.x, 0.0), vec2(0.001), vec2(0.999))).r;
        float dR = texture(depthTex, clamp(hitUv + vec2(eps.x, 0.0), vec2(0.001), vec2(0.999))).r;
        float dU = texture(depthTex, clamp(hitUv - vec2(0.0, eps.y), vec2(0.001), vec2(0.999))).r;
        float dD = texture(depthTex, clamp(hitUv + vec2(0.0, eps.y), vec2(0.001), vec2(0.999))).r;

        vec3 normal = normalize(vec3((dL - dR) * 2.8, (dU - dD) * 2.8, 1.0));
        vec2 cursorUv = cursor * 0.5 + 0.5;
        vec3 lightDir = normalize(vec3(cursorUv - qt_TexCoord0, 0.6));
        float ndotl = max(dot(normal, lightDir), 0.0);
        float spec = pow(ndotl, 7.0) * smoothstep(0.15, 0.75, finalDepth);
        rgb = clamp(rgb + vec3(spec * 0.12) * lightStrength, vec3(0.0), vec3(1.0));
    }

    float outAlpha = mask * col.a * qt_Opacity;
    fragColor = vec4(rgb * outAlpha, outAlpha);
}
