in vec2 v_canvas;
in vec3 v_world_h;
in vec2 v_uv;
in vec4 v_seg;
out vec4 frag_color;
uniform vec3 u_xf0;
uniform vec3 u_xf1;
uniform vec3 u_xf2;
uniform vec4 u_clip;
uniform float u_clip_radius;
uniform vec4 u_local_clip;
uniform float u_local_radius;

float aa(float d) {
    return clamp(0.5 - d / max(fwidth(d), 1e-4), 0.0, 1.0);
}

float sd_round_box(vec2 p, vec2 half_size, float r) {
    vec2 q = abs(p) - half_size + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float clip_mask() {
    vec2 world = v_world_h.xy / v_world_h.z;
    float m = aa(sd_round_box(world - (u_clip.xy + u_clip.zw * 0.5), u_clip.zw * 0.5, u_clip_radius));
    if (u_local_clip.z > 0.0)
        m *= aa(sd_round_box(v_canvas - (u_local_clip.xy + u_local_clip.zw * 0.5), u_local_clip.zw * 0.5, u_local_radius));
    return m;
}

vec2 to_world(vec2 p) {
    vec3 h = vec3(p, 1.0);
    return vec2(dot(u_xf0, h), dot(u_xf1, h)) / max(dot(u_xf2, h), 1e-4);
}
