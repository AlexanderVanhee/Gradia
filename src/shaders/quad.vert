in vec2 a_pos;
in vec4 a_seg;
uniform vec4 u_view;
uniform vec4 u_rect;
uniform float u_pad;
uniform int u_instanced;
uniform vec3 u_xf0;
uniform vec3 u_xf1;
out vec2 v_canvas;
out vec2 v_world;
out vec2 v_uv;
out vec4 v_seg;
flat out int v_index;

void main() {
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
    v_index = gl_InstanceID;
    v_world = vec2(dot(u_xf0, vec3(v_canvas, 1.0)), dot(u_xf1, vec3(v_canvas, 1.0)));
    gl_Position = vec4((v_world - u_view.xy) / u_view.zw * 2.0 - 1.0, 0.0, 1.0);
}
