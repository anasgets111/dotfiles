// Glass lighting inside the node's own shape, for `effect.shader`.
// Premultiplied, from `theme.rgba`.
uniform vec4 fill;
uniform vec4 sheen;
uniform vec4 shade;
uniform float edge_width;
// The bevel follows the curve of this diameter.
uniform float diameter;

void main() {
    float surface = mantle_sdf(v_uv * u_size);
    float aa = max(fwidth(surface), 0.001);
    float depth = max(-surface, 0.0);
    float rim = 1.0 - smoothstep(edge_width, edge_width + aa, depth);
    // GL's y derivative points upward; the shape's coordinates point downward.
    vec2 gradient = vec2(dFdx(surface), -dFdy(surface));
    vec2 normal = gradient / max(length(gradient), 0.001);
    float direction = dot(normal, normalize(vec2(-0.35, -1.0)));
    float facing = max(direction, 0.0);
    float bounce = max(-direction, 0.0);
    float bevel = exp(-depth / (diameter * 0.12));
    float reflection = rim * (0.15 + 0.85 * pow(facing, 3.0) + 0.35 * pow(bounce, 5.0))
        + 0.12 * bevel * facing;
    vec4 light = sheen * reflection;
    vec4 dark = shade * rim * max(normal.y, 0.0) * 0.18;
    vec4 glass = light + fill * (0.75 + 0.25 * bevel) * (1.0 - light.a);
    glass = dark + glass * (1.0 - dark.a);
    fragColor = glass * (1.0 - smoothstep(-aa * 0.5, aa * 0.5, surface));
}
