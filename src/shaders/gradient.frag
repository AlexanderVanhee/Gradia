uniform vec4 u_rect;
uniform int u_kind;
uniform float u_angle;
uniform int u_count;
uniform float u_pos[8];
uniform vec4 u_col[8];
uniform vec2 u_pts[8];
uniform float u_grain;

vec4 ramp(float t) {
    if (t <= u_pos[0]) return u_col[0];
    for (int i = 1; i < 8; i++) {
        if (i >= u_count) break;
        if (t <= u_pos[i]) {
            float f = (t - u_pos[i - 1]) / max(u_pos[i] - u_pos[i - 1], 1e-5);
            return mix(u_col[i - 1], u_col[i], f);
        }
    }
    return u_col[u_count - 1];
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec4 mesh(vec2 uv) {
    uv += 0.05 * vec2(sin(uv.y * 5.0 + 1.3), sin(uv.x * 4.0 + 0.4));
    uv += 0.025 * vec2(sin(uv.y * 9.0 + 2.1), sin(uv.x * 7.0 + 3.7));
    vec4 sum = vec4(0.0);
    float total = 0.0;
    for (int i = 0; i < 8; i++) {
        if (i >= u_count) break;
        vec2 d = uv - u_pts[i];
        float w = 1.0 / pow(dot(d, d) + 0.02, 1.2);
        sum += w * vec4(u_col[i].rgb * u_col[i].rgb, u_col[i].a);
        total += w;
    }
    vec4 c = sum / total;
    return vec4(sqrt(c.rgb), c.a);
}

void main() {
    vec2 size = u_rect.zw;
    if (u_kind == 3) {
        vec4 c = mesh((v_canvas - u_rect.xy) / size);
        vec3 rgb = c.rgb / max(c.a, 1e-5);
        float noise = hash12(floor(v_canvas) + 0.5) - 0.5;
        float g = 0.5 + noise * 0.7 * u_grain;
        rgb = (1.0 - 2.0 * g) * rgb * rgb + 2.0 * g * rgb + noise / 255.0;
        frag_color = vec4(clamp(rgb, 0.0, 1.0) * c.a, c.a) * clip_mask();
        return;
    }
    vec2 p = v_canvas - (u_rect.xy + size * 0.5);
    float t;
    if (u_kind == 1) {
        t = length(p) / length(size * 0.5);
    } else if (u_kind == 2) {
        float deg = degrees(atan(p.x, -p.y));
        t = fract((deg - 270.0) / 360.0);
    } else {
        float r = radians(u_angle);
        vec2 d = vec2(cos(r), sin(r));
        t = dot(p, d) / (abs(size.x * d.x) + abs(size.y * d.y)) + 0.5;
    }
    frag_color = ramp(clamp(t, 0.0, 1.0)) * clip_mask();
}
