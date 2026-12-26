uniform sampler2D u_tex;
uniform vec4 u_rect;
uniform vec4 u_src;
uniform vec2 u_blocks;
uniform vec2 u_used;
uniform int u_seed;

const int GRID = 10;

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

float luma(vec4 c) {
    return dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
    vec2 local = (v_canvas - u_rect.xy) / u_rect.zw;
    if (any(lessThan(local, vec2(0.0))) || any(greaterThan(local, vec2(1.0)))) {
        frag_color = vec4(0.0);
        return;
    }

    ivec2 texels = ivec2(u_used);
    vec4 sum = vec4(0.0);
    vec4 darkest = vec4(1.0);
    vec4 lightest = vec4(0.0);
    float count = 0.0;
    for (int y = 0; y < GRID; y++) {
        for (int x = 0; x < GRID; x++) {
            vec2 w = to_world(u_rect.xy + (vec2(x, y) + 0.5) / float(GRID) * u_rect.zw);
            if (any(lessThan(w, u_src.xy)) || any(greaterThanEqual(w, u_src.xy + u_src.zw)))
                continue;
            vec2 uv = (w - u_src.xy) / u_src.zw;
            vec4 s = texelFetch(u_tex, clamp(ivec2(uv * vec2(texels)), ivec2(0), texels - 1), 0);
            sum += s;
            count += 1.0;
            if (luma(s) < luma(darkest))
                darkest = s;
            if (luma(s) > luma(lightest))
                lightest = s;
        }
    }
    if (count == 0.0) {
        frag_color = vec4(0.0);
        return;
    }

    vec4 background = sum / count;
    bool dark_text = luma(background) - luma(darkest) > luma(lightest) - luma(background);
    vec4 foreground = dark_text ? darkest : lightest;

    ivec2 cell = ivec2(min(floor(local * u_blocks), u_blocks - 1.0));
    float noise = 0.5 * value_noise(vec2(cell) * 0.5) + 0.5 * hash(cell + 7919);
    float band = cell.y % 3 == 2 ? 0.25 : 1.0;
    frag_color = mix(background, foreground, (0.04 + 0.4 * noise) * band) * clip_mask();
}
