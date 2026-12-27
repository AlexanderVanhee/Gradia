uniform vec4 u_rect;
uniform vec2 u_blocks;
uniform int u_seed;
flat in vec4 v_background;
flat in vec4 v_foreground;
flat in int v_visible;

float hash(ivec2 cell) {
    uint h = uint(cell.x) * 0x8da6b343u ^ uint(cell.y) * 0xd8163841u ^ uint(u_seed) * 0xcb1ab31fu;
    h ^= h >> 16;
    h *= 0x7feb352du;
    h ^= h >> 15;
    return float(h) / 4294967295.0;
}

float value_noise(vec2 p) {
    ivec2 c = ivec2(floor(p));
    vec2 f = smoothstep(0.0, 1.0, fract(p));
    return mix(mix(hash(c), hash(c + ivec2(1, 0)), f.x), mix(hash(c + ivec2(0, 1)), hash(c + ivec2(1, 1)), f.x), f.y);
}

void main() {
    vec2 local = (v_canvas - u_rect.xy) / u_rect.zw;
    if (v_visible == 0 || any(lessThan(local, vec2(0.0))) || any(greaterThan(local, vec2(1.0)))) {
        frag_color = vec4(0.0);
        return;
    }

    ivec2 cell = ivec2(min(floor(local * u_blocks), u_blocks - 1.0));
    float noise = 0.5 * value_noise(vec2(cell) * 0.5) + 0.5 * hash(cell + 7919);
    float band = cell.y % 3 == 2 ? 0.25 : 1.0;
    frag_color = mix(v_background, v_foreground, (0.04 + 0.4 * noise) * band) * clip_mask();
}
