uniform sampler2D u_tex;
uniform vec4 u_rect;
uniform vec4 u_src;
uniform vec2 u_blocks;
uniform vec2 u_used;

const int SAMPLES = 8;

void main() {
    vec2 local = (v_canvas - u_rect.xy) / u_rect.zw;
    if (any(lessThan(local, vec2(0.0))) || any(greaterThan(local, vec2(1.0)))) {
        frag_color = vec4(0.0);
        return;
    }
    vec2 cell_size = u_rect.zw / u_blocks;
    vec2 cell_origin = u_rect.xy + min(floor(local * u_blocks), u_blocks - 1.0) * cell_size;
    ivec2 texels = ivec2(u_used);
    vec4 sum = vec4(0.0);
    float count = 0.0;

    for (int y = 0; y < SAMPLES; y++) {
        for (int x = 0; x < SAMPLES; x++) {
            vec2 w = to_world(cell_origin + (vec2(x, y) + 0.5) / float(SAMPLES) * cell_size);
            if (any(lessThan(w, u_src.xy)) || any(greaterThanEqual(w, u_src.xy + u_src.zw)))
                continue;
            vec2 uv = (w - u_src.xy) / u_src.zw;
            sum += texelFetch(u_tex, clamp(ivec2(uv * vec2(texels)), ivec2(0), texels - 1), 0);
            count += 1.0;
        }
    }
    vec4 color = count > 0.0 ? sum / count : vec4(0.0);
    frag_color = color * clip_mask();
}
