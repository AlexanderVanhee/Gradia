in vec2 a_pos;
in vec4 a_seg;
in vec4 a_span;
uniform vec4 u_view;
uniform vec4 u_rect;
uniform float u_pad;
uniform int u_instanced;
uniform vec3 u_xf0;
uniform vec3 u_xf1;
uniform vec3 u_xf2;
out vec2 v_canvas;
out vec3 v_world_h;
out vec2 v_uv;
out vec4 v_seg;
flat out vec4 v_span;
flat out int v_index;

vec2 to_world(vec2 p) {
    vec3 h = vec3(p, 1.0);
    return vec2(dot(u_xf0, h), dot(u_xf1, h)) / max(dot(u_xf2, h), 1e-4);
}

void place_quad() {
    vec4 r;
    if (u_instanced == 1) {
        vec2 lo = min(a_seg.xy, a_seg.zw) - vec2(u_pad);
        vec2 hi = max(a_seg.xy, a_seg.zw) + vec2(u_pad);
        r = vec4(lo, hi - lo);
    } else {
        r = vec4(u_rect.xy - vec2(u_pad), u_rect.zw + vec2(2.0 * u_pad));
    }
    v_canvas = r.xy + a_pos * r.zw;
    v_uv = (v_canvas - u_rect.xy) / u_rect.zw;
    v_seg = a_seg;
    v_span = a_span;
    v_index = gl_InstanceID;
    vec3 p = vec3(v_canvas, 1.0);
    float w = max(dot(u_xf2, p), 1e-4);
    v_world_h = vec3(dot(u_xf0, p), dot(u_xf1, p), w);
    gl_Position = vec4((v_world_h.xy - u_view.xy * w) / u_view.zw * 2.0 - w, 0.0, w);
}
