internal class Gd.Program {
    public uint id;
    private HashTable<string, int> locations = new HashTable<string, int> (str_hash, str_equal);

    public Program (string header, string vertex, string fragment) throws Error {
        var vs = compile (GL.VERTEX_SHADER, header + load ("prelude.vert") + load (vertex));
        var fs = compile (GL.FRAGMENT_SHADER, header + load ("prelude.frag") + load (fragment));
        id = GL.create_program ();
        GL.attach_shader (id, vs);
        GL.attach_shader (id, fs);
        GL.bind_attrib_location (id, 0, "a_pos");
        GL.bind_attrib_location (id, 1, "a_seg");
        GL.bind_attrib_location (id, 2, "a_color");
        GL.link_program (id);
        GL.delete_shader (vs);
        GL.delete_shader (fs);
        int ok;
        GL.get_programiv (id, GL.LINK_STATUS, out ok);
        if (ok == 0) {
            var log = new uint8[4096];
            int len;
            GL.get_program_info_log (id, log.length, out len, log);
            throw new IOError.FAILED ("Linking %s: %s", fragment, (string) log);
        }
    }

    private static string load (string name) throws Error {
        var bytes = resources_lookup_data ("/be/alexandervanhee/gradia/shaders/" + name, ResourceLookupFlags.NONE);
        return (string) bytes.get_data () + "\n";
    }

    private static uint compile (uint type, string source) throws Error {
        var shader = GL.create_shader (type);
        GL.shader_source (shader, 1, { source }, null);
        GL.compile_shader (shader);
        int ok;
        GL.get_shaderiv (shader, GL.COMPILE_STATUS, out ok);
        if (ok == 0) {
            var log = new uint8[4096];
            int len;
            GL.get_shader_info_log (shader, log.length, out len, log);
            throw new IOError.FAILED ("Compiling shader: %s", (string) log);
        }
        return shader;
    }

    public int loc (string name) {
        int l;
        if (!locations.lookup_extended (name, null, out l)) {
            l = GL.get_uniform_location (id, name);
            locations.insert (name, l);
        }
        return l;
    }

    public void set_int (string name, int v) {
        GL.uniform1i (loc (name), v);
    }

    public void set_float (string name, float v) {
        GL.uniform1f (loc (name), v);
    }

    public void set_vec2 (string name, float x, float y) {
        GL.uniform2f (loc (name), x, y);
    }

    public void set_rect (string name, Graphene.Rect r) {
        GL.uniform4f (loc (name), r.get_x (), r.get_y (), r.get_width (), r.get_height ());
    }

    public void set_color (string name, Gdk.RGBA c) {
        GL.uniform4f (loc (name), c.red * c.alpha, c.green * c.alpha, c.blue * c.alpha, c.alpha);
    }
}

internal class Gd.Target {
    public uint fbo;
    public uint texture;
    public int width;
    public int height;
    public int used_width;
    public int used_height;
    public bool reusable;
    public int fd = -1;
    public uint32 fourcc;
    public uint64 modifier;
    public uint stride;
    public uint offset;
    public Gbm.BufferObject? bo;

    public Target (int width, int height) {
        this.width = width;
        this.height = height;
        used_width = width;
        used_height = height;
        uint[] t = { 0 };
        GL.gen_textures (1, t);
        texture = t[0];
        GL.bind_texture (GL.TEXTURE_2D, texture);
        GL.tex_image_2d (GL.TEXTURE_2D, 0, GL.RGBA8, width, height, 0, GL.RGBA, GL.UNSIGNED_BYTE, null);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_MIN_FILTER, GL.LINEAR);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_MAG_FILTER, GL.LINEAR);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_WRAP_S, GL.CLAMP_TO_EDGE);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_WRAP_T, GL.CLAMP_TO_EDGE);
        uint[] f = { 0 };
        GL.gen_framebuffers (1, f);
        fbo = f[0];
        GL.bind_framebuffer (GL.FRAMEBUFFER, fbo);
        GL.framebuffer_texture_2d (GL.FRAMEBUFFER, GL.COLOR_ATTACHMENT0, GL.TEXTURE_2D, texture, 0);
        if (GL.check_framebuffer_status (GL.FRAMEBUFFER) != GL.FRAMEBUFFER_COMPLETE)
            warning ("Incomplete framebuffer %dx%d", width, height);
    }

    public bool attach_image (void* image) {
        GL.bind_texture (GL.TEXTURE_2D, texture);
        EGL.image_target_texture_2d (GL.TEXTURE_2D, image);
        GL.bind_framebuffer (GL.FRAMEBUFFER, fbo);
        GL.framebuffer_texture_2d (GL.FRAMEBUFFER, GL.COLOR_ATTACHMENT0, GL.TEXTURE_2D, texture, 0);
        return GL.check_framebuffer_status (GL.FRAMEBUFFER) == GL.FRAMEBUFFER_COMPLETE;
    }

    public void bind_and_clear () {
        GL.bind_framebuffer (GL.FRAMEBUFFER, fbo);
        GL.viewport (0, 0, used_width, used_height);
        GL.clear_color (0, 0, 0, 0);
        GL.clear (GL.COLOR_BUFFER_BIT);
    }

    public void bind () {
        GL.bind_framebuffer (GL.FRAMEBUFFER, fbo);
        GL.viewport (0, 0, used_width, used_height);
    }

    public float used_u () {
        return (float) used_width / width;
    }

    public float used_v () {
        return (float) used_height / height;
    }

    public void destroy () {
        GL.delete_framebuffers (1, { fbo });
        GL.delete_textures (1, { texture });
        if (fd >= 0)
            Posix.close (fd);
    }
}
