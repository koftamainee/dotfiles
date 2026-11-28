#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D backdrop;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 panelSize;
    vec2 outputSize;
    float progress;
    float zoom;
    vec4 glassTint;
};

float roundedRect(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * panelSize;
    vec2 halfSize = panelSize * 0.5 - 0.6;
    float distance = roundedRect(p, halfSize, 26.0);
    float mask = 1.0 - smoothstep(-0.8, 0.5, distance);
    if (mask <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 normal = normalize(vec2(
        roundedRect(p + vec2(1.0, 0.0), halfSize, 26.0) - distance,
        roundedRect(p + vec2(0.0, 1.0), halfSize, 26.0) - distance
    ) + vec2(0.0001));
    float bevel = exp(-abs(distance + 4.0) / 7.0);
    vec2 uv = 0.5 + (p * zoom - normal * bevel * 7.0 * progress) / outputSize;
    vec2 chroma = normal * (bevel * 0.65 * progress) / outputSize;

    vec3 sampled = vec3(0.0);
    float weightSum = 0.0;
    for (int y = -3; y <= 3; y++) {
        for (int x = -3; x <= 3; x++) {
            vec2 offset = vec2(float(x), float(y));
            float weight = exp(-dot(offset, offset) * 0.19);
            sampled += texture(backdrop, uv + offset * 3.0 * progress / outputSize).rgb * weight;
            weightSum += weight;
        }
    }
    sampled /= weightSum;
    sampled.r += (texture(backdrop, uv + chroma).r - texture(backdrop, uv).r) * 0.12;
    sampled.b += (texture(backdrop, uv - chroma).b - texture(backdrop, uv).b) * 0.12;

    vec3 color = mix(sampled, glassTint.rgb, 0.67);
    float rim = exp(-abs(distance + 0.9) / 1.45);
    float highlight = max(0.0, dot(normal, normalize(vec2(-0.55, -1.0))));
    color += rim * (0.085 + 0.34 * highlight) * vec3(0.91, 0.95, 1.0);
    color += bevel * highlight * 0.035;

    float alpha = mask * qt_Opacity;
    fragColor = vec4(color * alpha, alpha);
}
