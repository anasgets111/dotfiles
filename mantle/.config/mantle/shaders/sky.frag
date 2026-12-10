// The clock panel masthead's sky: a window on the right that fades into the card, so text on the left
// never sits on the scene. The sun or moon rides today's real path; `condition` adds clouds, rain or
// snow. Every motion is a whole number of cycles per `u_progress` loop, so the wrap never jumps.
//
// ponytail: `fade_from` is sized for the longest date line at the panel's width; a layout-measured
// text edge would need the engine to hand a node's geometry to a shader.
// Premultiplied, from `theme.rgba`.
uniform vec4 ground;
uniform vec4 blue;
uniform vec4 teal;
uniform vec4 dusk;
uniform vec4 glow;
uniform vec4 sun_color;
uniform vec4 night;
uniform vec4 cloud;
uniform vec4 moon;
uniform vec4 star;
uniform vec4 line_color;
uniform float dark;
// 0 clear, 1 overcast or fog, 2 rain or storm, 3 snow, 4 no reading, 5 partly cloudy.
uniform float condition;
uniform float has_sun;
uniform float day;
uniform float travelled;

const float PI = 3.14159265;
const float fade_from = 0.6;
const float fade_to = 0.74;

float hash(float n) {
    return fract(sin(n * 127.1) * 43758.5453);
}

float disc(vec2 p, vec2 centre, float radius) {
    float aa = 0.75;
    return 1.0 - smoothstep(radius - aa, radius + aa, length(p - centre));
}

float segment(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h);
}

void main() {
    vec2 p = v_uv * u_size;
    float w = u_size.x, h = u_size.y, t = u_progress;
    float x0 = w * (fade_from + fade_to) * 0.5 + 6.0, x1 = w - 14.0, horizon = h - 7.0, peak = 10.0;

    // Without sun times, neither day nor night: a muted sky the condition then tints.
    float elevation = has_sun > 0.5 ? (day > 0.5 ? 1.0 : -1.0) * sin(PI * travelled) : 0.05;
    float lit = smoothstep(-0.15, 0.25, elevation);
    float twilight = has_sun * max(0.0, 1.0 - abs(elevation) / 0.35);
    float dark_sky = 1.0 - smoothstep(-0.3, 0.0, elevation);
    float grey = (condition == 1.0 || condition == 2.0 || condition == 4.0) ? 1.0 : 0.0;
    float wet = condition == 2.0 ? 1.0 : 0.0;
    float snowing = condition == 3.0 ? 1.0 : 0.0;
    float partly = condition == 5.0 ? 1.0 : 0.0;
    float strength = dark > 0.5 ? 1.0 : 0.8;

    vec3 top = mix(ground.rgb, blue.rgb, 0.34 * lit * strength);
    vec3 low = mix(ground.rgb, teal.rgb, 0.26 * lit * strength);
    top = mix(top, dusk.rgb, 0.3 * twilight * strength);
    low = mix(low, glow.rgb, 0.4 * twilight * strength);
    vec3 night_top = dark > 0.5 ? night.rgb : mix(ground.rgb, blue.rgb, 0.3);
    top = mix(top, night_top, 0.8 * dark_sky);
    low = mix(low, mix(ground.rgb, blue.rgb, dark > 0.5 ? 0.14 : 0.24), 0.75 * dark_sky);
    top = mix(top, cloud.rgb, 0.4 * grey);
    low = mix(low, cloud.rgb, 0.32 * grey);
    vec3 colour = mix(top, low, v_uv.y);

    if (dark_sky > 0.05 && grey + snowing < 0.5) {
        for (int i = 0; i < 40; i++) {
            float n = float(i);
            vec2 at = vec2(x0 - 10.0 + hash(n) * (w - x0 + 10.0), hash(n + 99.0) * h * 0.85);
            float twinkle = 0.5 + 0.5 * sin(2.0 * PI * (t * 4.0 + hash(n + 5.0)));
            float size = hash(n + 3.0) > 0.85 ? 1.2 : 0.75;
            float a = (1.0 - 0.5 * partly) * dark_sky * (0.25 + 0.6 * twinkle) * (0.4 + 0.6 * hash(n + 7.0));
            colour = mix(colour, star.rgb, a * disc(p, at, size));
        }
    }

    if (has_sun > 0.5) {
        float u = clamp((p.x - x0) / (x1 - x0), 0.0, 1.0);
        float curve = horizon - (horizon - peak) * sin(PI * u);
        float slope = (horizon - peak) * PI * cos(PI * u) / (x1 - x0);
        float off = abs(p.y - curve) / sqrt(1.0 + slope * slope);
        float dash = step(0.66, fract(p.x / 6.0));
        float inside = step(x0, p.x) * step(p.x, x1);
        colour = mix(colour, line_color.rgb, (day > 0.5 ? 0.22 : 0.14) * inside * dash * (1.0 - smoothstep(0.3, 0.9, off)));
        float rule = step(x0 - 6.0, p.x) * step(p.x, x1 + 6.0) * (1.0 - smoothstep(0.2, 0.8, abs(p.y - horizon - 0.5)));
        colour = mix(colour, line_color.rgb, 0.12 * rule);

        vec2 body = vec2(x0 + (x1 - x0) * travelled, horizon - (horizon - peak) * sin(PI * travelled));
        if (day > 0.5) {
            vec3 tone = mix(sun_color.rgb, glow.rgb, twilight);
            float veil = grey > 0.5 ? 0.45 : 1.0 - 0.2 * partly;
            float halo = 1.0 - smoothstep(0.0, 46.0, length(p - body));
            colour = mix(colour, tone, 0.45 * veil * halo * halo);
            colour = mix(colour, tone, veil * disc(p, body, 7.0));
        } else if (grey < 0.5) {
            float crescent = disc(p, body, 6.5) * (1.0 - disc(p, body + vec2(3.6, -1.8), 5.8));
            colour = mix(colour, moon.rgb, 0.92 * crescent);
        }
    }

    float count = grey > 0.5 ? 7.0 : (snowing > 0.5 ? 5.0 : (partly > 0.5 ? 4.0 : 2.0));
    vec3 puff = dark > 0.5 ? mix(mix(cloud.rgb, moon.rgb, lit * 0.35), night.rgb, dark_sky * 0.5) : mix(ground.rgb, cloud.rgb, 0.25);
    for (int i = 0; i < 7; i++) {
        float n = float(i);
        if (n >= count) break;
        float span = w - x0 + 80.0;
        vec2 at = vec2(x0 - 20.0 + fract(hash(n + 40.0) + t) * span, h * (0.12 + hash(n + 50.0) * 0.5));
        float radius = 22.0 + hash(n + 60.0) * 26.0;
        float a = 1.0 - smoothstep(0.0, radius, length(p - at));
        colour = mix(colour, puff, (grey > 0.5 ? 0.42 : (partly > 0.5 ? 0.32 : 0.22)) * a * a);
    }

    if (wet > 0.5) {
        for (int i = 0; i < 36; i++) {
            float n = float(i);
            float x = x0 - 6.0 + hash(n + 200.0) * (w - x0 + 6.0);
            float length_ = 6.0 + hash(n + 300.0) * 5.0;
            float y = fract(hash(n + 400.0) + t * 24.0) * (h + 16.0) - 8.0;
            float d = segment(p, vec2(x, y), vec2(x - 1.6, y + length_));
            colour = mix(colour, blue.rgb, 0.4 * (1.0 - smoothstep(0.3, 0.9, d)));
        }
    }
    if (snowing > 0.5) {
        for (int i = 0; i < 30; i++) {
            float n = float(i);
            float y = fract(hash(n + 500.0) + t * 4.0) * (h + 8.0) - 4.0;
            float x = x0 - 6.0 + hash(n + 600.0) * (w - x0 + 6.0) + 3.0 * sin(2.0 * PI * (t * 8.0 + hash(n)));
            colour = mix(colour, star.rgb, 0.75 * disc(p, vec2(x, y), 1.1 + hash(n + 700.0) * 0.8));
        }
    }

    float alpha = smoothstep(fade_from * w, fade_to * w, p.x);
    fragColor = vec4(colour * alpha, alpha);
}
