uniform vec4 u_rect;
uniform int u_kind;
uniform vec4 u_fill;
uniform vec4 u_stroke;
uniform float u_width;
uniform float u_radius;
uniform int u_butt;
uniform int u_rainbow;
uniform int u_invert;
uniform int u_count;
uniform int u_cap_start;
uniform int u_cap_end;
uniform vec4 u_cap0;
uniform vec4 u_cap1;
flat in int v_index;
flat in vec4 v_span;

const float RAINBOW_LENGTH = 300.0;

float sd_ellipse(vec2 p, vec2 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

void main() {
    if (u_kind == 2) {
        vec2 along = v_seg.zw - v_seg.xy;
        float position = dot(v_canvas - v_seg.xy, along) / max(dot(along, along), 1e-5);
        float h = clamp(position, 0.0, 1.0);
        float d = distance(v_canvas, v_seg.xy + along * h) - u_width * 0.5 * mix(v_span.y, v_span.w, h);
        if (u_butt == 1) {
            if (v_index < u_cap_start)
                d = max(d, -dot(v_canvas - u_cap0.xy, u_cap0.zw));
            if (v_index >= u_count - u_cap_end)
                d = max(d, dot(v_canvas - u_cap1.xy, u_cap1.zw));
        }
        vec4 stroke = u_stroke;
        if (u_rainbow == 1) {
            vec3 hue = clamp(abs(mod(fract(mix(v_span.x, v_span.z, position) / RAINBOW_LENGTH) * 6.0 + vec3(0.0, 4.0, 2.0), 6.0) - 3.0) - 1.0, 0.0, 1.0);
            stroke = vec4(hue * u_stroke.a, u_stroke.a);
        }
        frag_color = stroke * aa(d) * clip_mask();
        return;
    }
    vec2 p = v_canvas - (u_rect.xy + u_rect.zw * 0.5);
    float d = u_kind == 1 ? sd_ellipse(p, u_rect.zw * 0.5) : sd_round_box(p, u_rect.zw * 0.5, u_radius);
    if (u_invert == 1)
        d = -d;
    vec4 fill = u_fill * aa(d);
    vec4 stroke = u_width > 0.0 ? u_stroke * aa(abs(d) - u_width * 0.5) : vec4(0.0);
    frag_color = (stroke + fill * (1.0 - stroke.a)) * clip_mask();
}
