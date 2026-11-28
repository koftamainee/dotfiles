#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 panelSize;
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

    vec2 gradient = vec2(
        roundedRect(p + vec2(1.0, 0.0), halfSize, 26.0) - distance,
        roundedRect(p + vec2(0.0, 1.0), halfSize, 26.0) - distance
    );
    vec2 normal = gradient / max(length(gradient), 0.0001);
    float highlight = max(0.0, dot(normal, normalize(vec2(-0.55, -1.0))));
    float rim = exp(-abs(distance + 0.9) / 1.45);
    float bevel = exp(-abs(distance + 4.0) / 7.0);

    vec3 color = glassTint.rgb;
    color += rim * (0.10 + 0.39 * highlight) * vec3(0.91, 0.95, 1.0);
    color += bevel * highlight * 0.035;
    float tintOpacity = mix(0.65, 0.73, qt_TexCoord0.y);
    float alpha = mask * qt_Opacity * min(0.95, tintOpacity + rim * 0.15);
    fragColor = vec4(color * alpha, alpha);
}
