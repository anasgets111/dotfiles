// A vessel in the clock panel's System section: the box's width is the capacity, the liquid's level
// how full, an optional lighter `upper` layer sits on it (RAM's reclaimable cache) and a `mark` edge
// runs `mark_level` down from its surface (what a shared GPU holds of RAM). The surface
// makes whole cycles per `u_progress` loop, so the wrap never jumps. The parent `rect` rounds it.
// Premultiplied, from `theme.rgba`.
uniform vec4 fill;
uniform vec4 upper;
uniform vec4 track;
uniform float level;
uniform float upper_level;
uniform float phase;
uniform vec4 mark;
uniform float mark_level;

vec4 over(vec4 top, vec4 under, float coverage) {
    top *= coverage;
    return top + under * (1.0 - top.a);
}

float below(float y, float surface) {
    return smoothstep(surface - 0.8, surface + 0.8, y);
}

void main() {
    vec2 p = v_uv * u_size;
    float t = u_progress * 6.2831853;
    vec4 colour = track;
    if (upper_level > level) {
        float surface = u_size.y * (1.0 - upper_level) + 1.2 * sin(p.x * 0.1 - t + phase);
        colour = over(upper, colour, below(p.y, surface));
    }
    if (level > 0.0) {
        float surface = u_size.y * (1.0 - level) + 1.4 * sin(p.x * 0.12 + 2.0 * t + phase);
        colour = over(fill, colour, below(p.y, surface));
    }
    if (mark_level > 0.0) {
        float top = u_size.y * (1.0 - level);
        float edge = step(u_size.x - 4.0, p.x) * step(p.x, u_size.x - 2.0);
        colour = over(mark, colour, edge * step(top + 2.0, p.y) * step(p.y, top + 2.0 + u_size.y * mark_level));
    }
    fragColor = colour;
}
