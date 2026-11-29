#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    float phase;
    float dissolve;
    float aspect;
};

layout(binding = 1) uniform sampler2D desktopImage;

vec2 flow(vec2 p, float t) {
    vec2 q = vec2(
        sin(2.0 * p.y + 1.3 * p.x + t) + 0.45 * sin(5.0 * p.x - 3.0 * p.y - 2.0 * t),
        cos(2.3 * p.x - p.y - t) + 0.42 * cos(4.2 * p.y + 2.0 * p.x + 2.0 * t)
    );
    return vec2(
        sin(2.4 * p.y + 1.5 * q.x - t),
        cos(2.7 * p.x + 1.6 * q.y + t)
    ) + 0.35 * q;
}

vec2 mirrored(vec2 uv) {
    return 1.0 - abs(mod(uv, 2.0) - 1.0);
}

vec3 sampleDesktop(vec2 uv) {
    return texture(desktopImage, mirrored(uv)).rgb;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 scale = vec2(aspect, 1.0);
    vec2 p = (uv - 0.5) * scale;
    vec2 stream = flow(3.0 * p, phase);
    vec2 bent = p + 0.27 * dissolve * stream;
    stream = mix(stream, flow(4.2 * bent, phase), 0.53);
    vec2 point = uv + (0.39 * dissolve / scale) * stream;

    vec2 tangent = normalize(vec2(-stream.y, stream.x) + vec2(0.001));
    vec2 ribbon = tangent * (0.027 * dissolve / scale);
    vec2 crossRibbon = vec2(-ribbon.y / aspect, ribbon.x * aspect);
    vec3 ink = sampleDesktop(point) * 0.26;
    ink += (sampleDesktop(point - ribbon) + sampleDesktop(point + ribbon)) * 0.21;
    ink += (sampleDesktop(point - 2.2 * ribbon) + sampleDesktop(point + 2.2 * ribbon)) * 0.09;
    ink += (sampleDesktop(point - crossRibbon) + sampleDesktop(point + crossRibbon)) * 0.07;

    float shimmer = 0.5 + 0.5 * sin(3.5 * stream.x - 2.5 * stream.y + phase);
    vec3 sheen = sampleDesktop(point + 3.4 * ribbon + crossRibbon);
    ink = mix(ink, sheen, dissolve * (0.08 + 0.18 * shimmer));
    fragColor = vec4(ink * qt_Opacity, qt_Opacity);
}
