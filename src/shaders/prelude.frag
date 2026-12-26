in vec2 v_canvas;
in vec2 v_world;
in vec2 v_uv;
in vec4 v_seg;
out vec4 frag_color;
uniform vec3 u_xf0;
uniform vec3 u_xf1;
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
    float m = aa(sd_round_box(v_world - (u_clip.xy + u_clip.zw * 0.5), u_clip.zw * 0.5, u_clip_radius));
    if (u_local_clip.z > 0.0)
        m *= aa(sd_round_box(v_canvas - (u_local_clip.xy + u_local_clip.zw * 0.5), u_local_clip.zw * 0.5, u_local_radius));
    return m;
}

vec2 to_world(vec2 p) {
    return vec2(dot(u_xf0, vec3(p, 1.0)), dot(u_xf1, vec3(p, 1.0)));
}
