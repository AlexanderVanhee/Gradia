uniform sampler2D u_tex;
uniform vec4 u_src;
uniform vec2 u_used;
flat out vec4 v_background;
flat out vec4 v_foreground;
flat out int v_visible;

const int GRID = 10;

float luma(vec4 c) {
    return dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
}

void main() {
    place_quad();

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
    v_background = vec4(0.0);
    v_foreground = vec4(0.0);
    v_visible = count > 0.0 ? 1 : 0;
    if (v_visible == 0)
        return;

    v_background = sum / count;
    bool dark_text = luma(v_background) - luma(darkest) > luma(lightest) - luma(v_background);
    v_foreground = dark_text ? darkest : lightest;
}
