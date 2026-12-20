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
    // Stationary background UV — whole wallpaper NEVER slides or warps!
    vec2 baseUv = coverUv(qt_TexCoord0);
    vec2 cursor = vec2(clamp(offsetX, -1.1, 1.1), clamp(offsetY, -1.1, 1.1));
    vec2 maxShift = cursor * strength;
    float shiftLen = length(maxShift);

    if (shiftLen < 0.00015) {
        vec4 c0 = texture(wallTex, baseUv);
        fragColor = vec4(c0.rgb * c0.a, c0.a) * qt_Opacity;
        return;
    }

    // Localized 3D swivel ONLY around the detected character / focal subject center
    vec2 focusPivot = vec2(clamp(focusX, 0.1, 0.9), clamp(focusY, 0.1, 0.9));
    vec2 relFocus = baseUv - focusPivot;
    float subjectTilt = (relFocus.x * cursor.x + relFocus.y * cursor.y) * tiltStrength;

    // 10-step front-to-back ray-march strictly over focal subject (rayH = 1.0 -> 0.0; rayH = 0 stays anchored at baseUv)
    const int STEPS = 10;
    float stepSize = 1.0 / float(STEPS);

    float rayH = 1.0;
    vec2 localShift = maxShift + relFocus * subjectTilt;
    vec2 prevUv = clamp(baseUv - localShift * rayH, vec2(0.001), vec2(0.999));
    float prevDepth = texture(depthTex, prevUv).r;
    float prevDiff = rayH - prevDepth;

    vec2 hitUv = baseUv;
    float hitDepth = 0.0;
    bool hitSubject = false;

    if (prevDiff <= 0.0 && prevDepth > 0.12) {
        hitUv = prevUv;
        hitDepth = prevDepth;
        hitSubject = true;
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
                hitDepth = mix(prevDepth, d, w);
                hitSubject = true;
                break;
            }

            prevUv = currUv;
            prevDepth = d;
            prevDiff = diff;
        }
    }

    vec4 col;
    float finalDepth = 0.0;

    if (hitSubject) {
        col = texture(wallTex, hitUv);
        finalDepth = hitDepth;
    } else {
        // Check if baseUv was originally covered by the unshifted character (disoccluded gap!)
        float staticDepth = texture(depthTex, baseUv).r;
        if (staticDepth > 0.10) {
            // Clean Disocclusion Inpainting: step along -localShift out past the silhouette into true background!
            vec2 dir = normalize(localShift);
            vec2 cleanUv = clamp(baseUv - localShift * 1.15, vec2(0.001), vec2(0.999));
            for (int k = 1; k <= 6; ++k) {
                vec2 probe = clamp(baseUv - localShift * (1.0 + float(k) * 0.32) - dir * (float(k) * 0.004), vec2(0.001), vec2(0.999));
                float pd = texture(depthTex, probe).r;
                cleanUv = probe;
                if (pd < 0.08) {
                    break;
                }
            }
            // Soft 3-tap background blend so uncovered gap behind character has zero seam
            vec2 perp = vec2(-dir.y, dir.x) * 0.0025;
            vec4 cA = texture(wallTex, cleanUv);
            vec4 cB = texture(wallTex, clamp(cleanUv + perp, vec2(0.001), vec2(0.999)));
            vec4 cC = texture(wallTex, clamp(cleanUv - perp, vec2(0.001), vec2(0.999)));
            vec4 inpainted = cA * 0.5 + (cB + cC) * 0.25;
            float blendMask = smoothstep(0.08, 0.26, staticDepth);
            col = mix(texture(wallTex, baseUv), inpainted, blendMask);
        } else {
            // Pure background pixel — stays 100% crisp and stationary!
            col = texture(wallTex, baseUv);
        }
    }

    vec3 rgb = col.rgb;

    // Subtle 3D rim & surface relief ONLY on the focal character/subject (zero effect on background!)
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

    fragColor = vec4(rgb * col.a, col.a) * qt_Opacity;
}
