uniform sampler2D u_tex;
uniform vec4 u_uv_rect;
uniform int u_swizzle;
uniform float u_opacity;

void main() {
    vec4 c = texture(u_tex, u_uv_rect.xy + clamp(v_uv, 0.0, 1.0) * u_uv_rect.zw);
    if (u_swizzle == 1) c = c.bgra;
    frag_color = c * u_opacity * clip_mask();
}
