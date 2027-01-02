public class Gd.Renderer : Object, Painter {
    private const int SEGMENT_FLOATS = 8;
    private const int POOL_LIMIT = 6;
    private const int BUCKET = 256;
    private const Gdk.MemoryFormat FORMAT = Gdk.MemoryFormat.R8G8B8A8_PREMULTIPLIED;
    private const int READBACK_ROWS = 256;
    private const int UPLOAD_ROWS = 256;
    private const uint64 UPLOAD_TIMEOUT_NS = 20000000;
    private const string GL_ID_KEY = "gradia-gl-id";

    private static Renderer? instance;
    private static Mutex released_lock;
    private static uint[] released;
    private static bool reclaim_scheduled;

    private Gdk.GLContext context;
    private Program image_program;
    private Program gradient_program;
    private Program shadow_program;
    private Target? spotlight_layer;
    private Program shape_program;
    private Program pixelate_program;
    private uint vao;
    private uint segment_vbo;
    private Target? scratch;

    private Target? base_layer;
    private uint base_serial = uint.MAX;
    private weak Document? base_document;
    private Graphene.Rect base_region;
    private Target? highlight_layer;
    private Target current;

    private HashTable<Gdk.Texture, uint> textures = new HashTable<Gdk.Texture, uint> (direct_hash, direct_equal);
    private HashTable<string, uint> surfaces = new HashTable<string, uint> (str_hash, str_equal);
    private GenericSet<string> surfaces_used = new GenericSet<string> (str_hash, str_equal);
    private HashTable<uint, void*> fences = new HashTable<uint, void*> (direct_hash, direct_equal);
    private HashTable<uint, Target> handed_out = new HashTable<uint, Target> (direct_hash, direct_equal);
    private HashTable<uint, bool> uploaded = new HashTable<uint, bool> (direct_hash, direct_equal);
    private DmabufAllocator? allocator;
    private bool dmabuf_enabled = Environment.get_variable ("SMUDGE_DMABUF") != "0";
    private GenericArray<Target> pool = new GenericArray<Target> ();

    private Document doc;
    private Graphene.Rect view;
    private Graphene.Rect clip;
    private float clip_radius;
    private Graphene.Rect local_clip = Graphene.Rect.zero ();
    private float local_radius;
    private int highlight_depth;
    private Affine transform = Affine.identity ();
    private Projection projection = Projection.none ();

    public void set_transform (Affine t, Projection? p = null) {
        transform = t;
        projection = p ?? Projection.none ();
    }

    public static Renderer get_default () throws Error {
        if (instance == null)
            instance = new Renderer ();
        return instance;
    }

    private Renderer () throws Error {
        context = Gdk.Display.get_default ().create_gl_context ();
        context.realize ();
        context.make_current ();
        int major, minor;
        context.get_version (out major, out minor);
        var es = context.get_use_es ();
        if (es ? major < 3 : (major * 10 + minor) < 33)
            throw new IOError.NOT_SUPPORTED ("Gradia needs OpenGL 3.3 or GLES 3.0, got %d.%d", major, minor);
        var header = es ? "#version 300 es\nprecision highp float;\n" : "#version 330 core\n";

        image_program = new Program (header, "quad.vert", "image.frag");
        gradient_program = new Program (header, "quad.vert", "gradient.frag");
        shadow_program = new Program (header, "quad.vert", "shadow.frag");
        shape_program = new Program (header, "quad.vert", "shape.frag");
        pixelate_program = new Program (header, "pixelate.vert", "pixelate.frag");

        uint[] ids = { 0, 0 };
        GL.gen_vertex_arrays (1, ids);
        vao = ids[0];
        GL.bind_vertex_array (vao);
        GL.gen_buffers (2, ids);
        float[] quad = { 0, 0, 1, 0, 0, 1, 1, 1 };
        GL.bind_buffer (GL.ARRAY_BUFFER, ids[0]);
        GL.buffer_data (GL.ARRAY_BUFFER, quad.length * (ssize_t) sizeof (float), quad, GL.STATIC_DRAW);
        GL.vertex_attrib_pointer (0, 2, GL.FLOAT, GL.FALSE, 0, null);
        GL.enable_vertex_attrib_array (0);
        segment_vbo = ids[1];
        GL.bind_buffer (GL.ARRAY_BUFFER, segment_vbo);
        var stride = SEGMENT_FLOATS * (int) sizeof (float);
        GL.vertex_attrib_pointer (1, 4, GL.FLOAT, GL.FALSE, stride, null);
        GL.vertex_attrib_divisor (1, 1);
        GL.vertex_attrib_pointer (2, 4, GL.FLOAT, GL.FALSE, stride, (void*) (4 * sizeof (float)));
        GL.vertex_attrib_divisor (2, 1);

        GL.bind_vertex_array (vao);
    }

    public Gdk.Texture render (Document document, double scale, Graphene.Rect? region = null) {
        float u, v;
        return render_internal (document, scale, region, false, out u, out v);
    }

    public Gdk.Texture render_preview (Document document, double scale, Graphene.Rect region, out float used_u, out float used_v) {
        return render_internal (document, scale, region, true, out used_u, out used_v);
    }

    public async Gdk.Texture render_pixels (Document document, double scale, Graphene.Rect? region = null) {
        draw_document (document, scale, region, false);
        var target = current;
        var width = target.width;
        var height = target.height;
        var data = new uint8[(size_t) width * height * 4];
        yield wait_for_gpu ();
        for (var y = 0; y < height; y += READBACK_ROWS) {
            target.bind ();
            GL.pixel_storei (GL.PACK_ALIGNMENT, 4);
            GL.read_pixels (0, y, width, int.min (READBACK_ROWS, height - y), GL.RGBA, GL.UNSIGNED_BYTE, &data[(size_t) y * width * 4]);
            Idle.add (render_pixels.callback);
            yield;
            context.make_current ();
        }
        target.destroy ();
        return new Gdk.MemoryTexture (width, height, FORMAT, new Bytes.take ((owned) data), width * 4);
    }

    private async void wait_for_gpu () {
        var fence = GL.fence_sync (GL.SYNC_GPU_COMMANDS_COMPLETE, 0);
        GL.flush ();
        while (GL.client_wait_sync (fence, 0, 0) == GL.TIMEOUT_EXPIRED) {
            Timeout.add (2, wait_for_gpu.callback);
            yield;
            context.make_current ();
        }
        GL.delete_sync (fence);
    }

    private void draw_document (Document document, double scale, Graphene.Rect? region, bool preview) {
        doc = document;
        var canvas = Graphene.Rect ().init (0, 0, doc.width, doc.height);
        Graphene.Rect r = region ?? canvas;
        var w = ((int) Math.ceil (r.get_width () * scale - 0.01)).clamp (1, 16384);
        var h = ((int) Math.ceil (r.get_height () * scale - 0.01)).clamp (1, 16384);

        context.make_current ();
        reclaim ();
        GL.bind_vertex_array (vao);
        GL.enable (GL.BLEND);
        GL.blend_equation (GL.FUNC_ADD);
        GL.blend_func (GL.ONE, GL.ONE_MINUS_SRC_ALPHA);

        if (base_layer == null || base_layer.width != w || base_layer.height != h
            || base_document != doc || base_serial != doc.background_serial || !base_region.equal (r))
            render_base (r, w, h);

        current = acquire (w, h, preview);
        current.bind_and_clear ();
        view = r;
        clip = r;
        clip_radius = 0;
        blit (base_layer.texture, r);

        surfaces_used.remove_all ();
        clip = canvas;
        var spotlit = false;
        foreach (var action in doc.actions) {
            if (!(action is SpotlightAction))
                action.render (this, doc.origin, doc.unit_scale, preview ? 1 : w / r.get_width ());
            else if (!spotlit)
                spotlit = render_spotlights ();
        }
        set_transform (Affine.identity ());
        evict_surfaces ();
        if (!preview) {
            base_layer.destroy ();
            base_layer = null;
        }
    }

    private Gdk.Texture render_internal (Document document, double scale, Graphene.Rect? region, bool preview,
                                         out float used_u, out float used_v) {
        draw_document (document, scale, region, preview);
        var id = current.texture;
        used_u = current.used_u ();
        used_v = current.used_v ();

        handed_out.insert (id, current);

        if (current.fd >= 0 && dmabuf_enabled) {
            GL.finish ();
            var dmabuf = new Gdk.DmabufTextureBuilder ();
            dmabuf.set_display (Gdk.Display.get_default ());
            dmabuf.set_width (current.width);
            dmabuf.set_height (current.height);
            dmabuf.set_fourcc (current.fourcc);
            dmabuf.set_modifier (current.modifier);
            dmabuf.set_n_planes (1);
            dmabuf.set_fd (0, current.fd);
            dmabuf.set_stride (0, current.stride);
            dmabuf.set_offset (0, current.offset);
            dmabuf.set_premultiplied (true);
            try {
                return dmabuf.build (on_release, (void*) (ulong) id);
            } catch (Error e) {
                warning ("Dmabuf texture: %s, falling back to GL textures", e.message);
                dmabuf_enabled = false;
            }
        }

        var fence = GL.fence_sync (GL.SYNC_GPU_COMMANDS_COMPLETE, 0);
        GL.flush ();
        fences.insert (id, fence);
        var builder = new Gdk.GLTextureBuilder ();
        builder.set_context (context);
        builder.set_id (id);
        builder.set_width (current.width);
        builder.set_height (current.height);
        builder.set_format (FORMAT);
        builder.set_sync (fence);
        return builder.build (on_release, (void*) (ulong) id);
    }

    public void finish () {
        context.make_current ();
        GL.finish ();
    }

    private void render_base (Graphene.Rect r, int w, int h) {
        set_transform (Affine.identity ());
        if (base_layer != null)
            base_layer.destroy ();
        base_layer = new Target (w, h);
        base_layer.bind_and_clear ();
        base_serial = doc.background_serial;
        base_document = doc;
        base_region = r;
        view = r;
        clip = Graphene.Rect ().init (0, 0, doc.width, doc.height);
        clip_radius = 0;
        var previous = doc.previous_background;
        var mix = (float) doc.background_mix;
        if (mix >= 1) {
            if (doc.background != null)
                doc.background.paint (this, clip);
            return;
        }
        var solid = doc.background as SolidBackground;
        var covers = doc.background != null && (solid == null || solid.alpha >= 1);
        if (previous != null)
            paint_faded (previous, r, w, h, covers ? 1 : 1 - mix);
        if (doc.background != null)
            paint_faded (doc.background, r, w, h, mix);
    }

    private void paint_faded (Background background, Graphene.Rect r, int w, int h, float opacity) {
        var layer = new Target (w, h);
        layer.bind_and_clear ();
        background.paint (this, clip);
        base_layer.bind ();
        blit (layer.texture, r, null, opacity);
        layer.destroy ();
    }

    private void begin (Program p, Graphene.Rect rect, float pad) {
        GL.use_program (p.id);
        p.set_rect ("u_view", view);
        p.set_rect ("u_rect", rect);
        p.set_float ("u_pad", pad);
        p.set_rect ("u_clip", clip);
        p.set_float ("u_clip_radius", clip_radius);
        p.set_rect ("u_local_clip", local_clip);
        p.set_float ("u_local_radius", local_radius);
        GL.uniform4f (p.loc ("u_uv_rect"), 0, 0, 1, 1);
        p.set_int ("u_instanced", 0);
        GL.uniform3f (p.loc ("u_xf0"), transform.a, transform.c, transform.tx);
        GL.uniform3f (p.loc ("u_xf1"), transform.b, transform.d, transform.ty);
        GL.uniform3f (p.loc ("u_xf2"), projection.x, projection.y, projection.w);
        GL.disable_vertex_attrib_array (1);
        GL.disable_vertex_attrib_array (2);
        GL.vertex_attrib4f (1, 0, 0, 0, 0);
    }

    private void draw () {
        GL.draw_arrays (GL.TRIANGLE_STRIP, 0, 4);
    }

    private void bind_texture (uint id) {
        GL.active_texture (GL.TEXTURE0);
        GL.bind_texture (GL.TEXTURE_2D, id);
    }

    private void blit (uint texture, Graphene.Rect rect, Target? source = null, float opacity = 1) {
        begin (image_program, rect, 0);
        bind_texture (texture);
        if (source != null)
            GL.uniform4f (image_program.loc ("u_uv_rect"), 0, 0, source.used_u (), source.used_v ());
        image_program.set_int ("u_swizzle", 0);
        image_program.set_float ("u_opacity", opacity);
        draw ();
    }

    public void shape (ShapeKind kind, Graphene.Rect rect, Gdk.RGBA fill, Gdk.RGBA stroke, float stroke_width, float radius = 0) {
        begin (shape_program, rect, stroke_width / 2 + 1);
        shape_program.set_int ("u_kind", kind == ShapeKind.ELLIPSE ? 1 : 0);
        shape_program.set_color ("u_fill", fill);
        shape_program.set_color ("u_stroke", stroke);
        shape_program.set_float ("u_width", stroke_width);
        shape_program.set_float ("u_radius", radius);
        shape_program.set_int ("u_invert", 0);
        draw ();
    }

    public void spotlight (Graphene.Rect hole, float radius, Gdk.RGBA dim) {
        begin (shape_program, hole, 100000);
        shape_program.set_int ("u_kind", 0);
        shape_program.set_color ("u_fill", dim);
        shape_program.set_float ("u_width", 0);
        shape_program.set_float ("u_radius", radius);
        shape_program.set_int ("u_invert", 1);
        draw ();
    }

    public void polyline (StrokePoint[] points, Gdk.RGBA color, float width, bool butt_caps = false, bool rainbow = false) {
        if (points.length == 0)
            return;
        var translucent = color.alpha < 1 && highlight_depth == 0;
        if (translucent)
            begin_highlight ();

        var count = int.max (1, points.length - 1);
        var segs = new float[count * SEGMENT_FLOATS];
        var travel = 0f;
        for (var i = 0; i < count; i++) {
            var a = points[i];
            var b = points[int.min (i + 1, points.length - 1)];
            var offset = i * SEGMENT_FLOATS;
            segs[offset] = a.at.x;
            segs[offset + 1] = a.at.y;
            segs[offset + 2] = b.at.x;
            segs[offset + 3] = b.at.y;
            segs[offset + 4] = travel;
            segs[offset + 5] = a.width;
            travel += a.distance (b);
            segs[offset + 6] = travel;
            segs[offset + 7] = b.width;
        }
        begin (shape_program, Graphene.Rect ().init (0, 0, 1, 1), width / 2 + 1);
        shape_program.set_int ("u_instanced", 1);
        shape_program.set_int ("u_kind", 2);
        shape_program.set_int ("u_butt", butt_caps ? 1 : 0);
        shape_program.set_int ("u_rainbow", rainbow ? 1 : 0);
        shape_program.set_int ("u_count", count);
        if (butt_caps) {
            var n = points.length;
            var start = cap_span (points, 0, 1, width);
            var end = cap_span (points, n - 1, -1, width);
            var a = points[0].at;
            var b = points[n - 1].at;
            var s = cap_direction (points[int.min (start, n - 1)].at, a);
            var e = cap_direction (b, points[int.max (n - 1 - end, 0)].at);
            shape_program.set_int ("u_cap_start", start);
            shape_program.set_int ("u_cap_end", end);
            GL.uniform4f (shape_program.loc ("u_cap0"), a.x, a.y, s.x, s.y);
            GL.uniform4f (shape_program.loc ("u_cap1"), b.x, b.y, e.x, e.y);
        }
        shape_program.set_color ("u_stroke", color);
        shape_program.set_float ("u_width", width);
        GL.bind_buffer (GL.ARRAY_BUFFER, segment_vbo);
        GL.buffer_data (GL.ARRAY_BUFFER, segs.length * (ssize_t) sizeof (float), segs, GL.STREAM_DRAW);
        GL.enable_vertex_attrib_array (1);
        GL.enable_vertex_attrib_array (2);
        GL.draw_arrays_instanced (GL.TRIANGLE_STRIP, 0, 4, count);

        if (translucent)
            end_highlight ();
    }

    private static int cap_span (StrokePoint[] points, int from, int step, float width) {
        var n = points.length;
        var steps = 1;
        for (var i = from + step; i >= 0 && i < n; i += step) {
            if (points[i].distance (points[from]) >= width)
                return steps;
            steps++;
        }
        return int.max (1, n - 1);
    }

    private static Graphene.Point cap_direction (Graphene.Point to, Graphene.Point from) {
        var dx = to.x - from.x;
        var dy = to.y - from.y;
        var len = Math.sqrtf (dx * dx + dy * dy);
        if (len < 1e-4f)
            return { 1, 0 };
        return { dx / len, dy / len };
    }

    public void gradient (Graphene.Rect rect, GradientKind kind, double angle, ColorStop[] stops) {
        if (stops.length == 0)
            return;
        var n = int.min (stops.length, 8);
        var pos = new float[8];
        var col = new float[32];
        for (var i = 0; i < n; i++) {
            var c = stops[i].color;
            pos[i] = (float) stops[i].position.clamp (i > 0 ? pos[i - 1] : 0, 1);
            col[i * 4] = c.red * c.alpha;
            col[i * 4 + 1] = c.green * c.alpha;
            col[i * 4 + 2] = c.blue * c.alpha;
            col[i * 4 + 3] = c.alpha;
        }
        begin (gradient_program, rect, 0);
        gradient_program.set_int ("u_kind", (int) kind);
        gradient_program.set_float ("u_angle", (float) angle);
        gradient_program.set_int ("u_count", n);
        GL.uniform1fv (gradient_program.loc ("u_pos"), 8, pos);
        GL.uniform4fv (gradient_program.loc ("u_col"), 8, col);
        draw ();
    }

    public void mesh_gradient (Graphene.Rect rect, MeshPoint[] points, double grain) {
        var n = int.min (points.length, Gradient.MAX_MESH_POINTS);
        if (n == 0)
            return;
        var pts = new float[Gradient.MAX_MESH_POINTS * 2];
        var col = new float[Gradient.MAX_MESH_POINTS * 4];
        for (var i = 0; i < n; i++) {
            var c = Gdk.RGBA ();
            c.parse (points[i].color);
            pts[i * 2] = (float) points[i].x;
            pts[i * 2 + 1] = (float) points[i].y;
            col[i * 4] = c.red * c.alpha;
            col[i * 4 + 1] = c.green * c.alpha;
            col[i * 4 + 2] = c.blue * c.alpha;
            col[i * 4 + 3] = c.alpha;
        }
        begin (gradient_program, rect, 0);
        gradient_program.set_int ("u_kind", (int) GradientKind.MESH);
        gradient_program.set_int ("u_count", n);
        gradient_program.set_float ("u_grain", (float) grain);
        GL.uniform2fv (gradient_program.loc ("u_pts"), Gradient.MAX_MESH_POINTS, pts);
        GL.uniform4fv (gradient_program.loc ("u_col"), Gradient.MAX_MESH_POINTS, col);
        draw ();
    }

    public void texture (Gdk.Texture texture, Graphene.Rect dest, bool cover) {
        var rect = dest;
        var saved = clip;
        var saved_radius = clip_radius;
        if (cover) {
            var s = float.max (dest.get_width () / texture.width, dest.get_height () / texture.height);
            var w = texture.width * s;
            var h = texture.height * s;
            rect = Graphene.Rect ().init (dest.get_x () + (dest.get_width () - w) / 2, dest.get_y () + (dest.get_height () - h) / 2, w, h);
            Graphene.Rect inter;
            clip.intersection (dest, out inter);
            clip = inter;
        }
        begin (image_program, rect, 0);
        bind_texture (texture_id (texture));
        image_program.set_int ("u_swizzle", 0);
        image_program.set_float ("u_opacity", 1);
        draw ();
        clip = saved;
        clip_radius = saved_radius;
    }

    public void surface (Cairo.ImageSurface surface, Graphene.Rect dest, string cache_key) {
        uint id;
        if (!surfaces.lookup_extended (cache_key, null, out id)) {
            id = upload (surface.get_data (), surface.get_width (), surface.get_height (), surface.get_stride (), false);
            surfaces.insert (cache_key, id);
        }
        surfaces_used.add (cache_key);
        begin (image_program, dest, 0);
        bind_texture (id);
        image_program.set_int ("u_swizzle", 1);
        image_program.set_float ("u_opacity", 1);
        draw ();
    }

    public void pixelate (Graphene.Rect rect, double block_size, uint seed) {
        if (rect.get_width () < 1 || rect.get_height () < 1)
            return;
        snapshot_current ();
        begin (pixelate_program, rect, 0);
        bind_texture (scratch.texture);
        pixelate_program.set_rect ("u_src", view);
        pixelate_program.set_vec2 ("u_used", scratch.used_width, scratch.used_height);
        pixelate_program.set_vec2 ("u_blocks", (float) double.max (1, Math.floor (rect.get_width () / block_size)),
                                   (float) double.max (1, Math.floor (rect.get_height () / block_size)));
        pixelate_program.set_int ("u_seed", (int) seed);
        draw ();
    }

    private void snapshot_current () {
        if (scratch == null || scratch.width != current.width || scratch.height != current.height) {
            if (scratch != null)
                scratch.destroy ();
            scratch = new Target (current.width, current.height);
        }
        scratch.used_width = current.used_width;
        scratch.used_height = current.used_height;
        scratch.bind_and_clear ();
        var saved_clip = clip;
        var saved_radius = clip_radius;
        var saved_transform = transform;
        var saved_projection = projection;
        var saved_local = local_clip;
        clip = view;
        clip_radius = 0;
        set_transform (Affine.identity ());
        local_clip = Graphene.Rect.zero ();
        blit (current.texture, view, current);
        clip = saved_clip;
        clip_radius = saved_radius;
        set_transform (saved_transform, saved_projection);
        local_clip = saved_local;
        current.bind ();
    }

    public void image (Gdk.Texture texture, Graphene.Rect dest, Graphene.Rect crop, Graphene.Rect frame,
                       Gdk.RGBA matte, float radius) {
        local_clip = frame;
        local_radius = radius;
        if (matte.alpha > 0)
            fill_rect (frame, matte);
        begin (image_program, dest, 0);
        bind_texture (texture_id (texture));
        GL.uniform4f (image_program.loc ("u_uv_rect"), crop.get_x (), crop.get_y (), crop.get_width (), crop.get_height ());
        image_program.set_int ("u_swizzle", 0);
        image_program.set_float ("u_opacity", 1);
        draw ();
        local_clip = Graphene.Rect.zero ();
        local_radius = 0;
    }

    public void shadow (Graphene.Rect box, float radius, float sigma, float alpha) {
        sigma = float.max (sigma, 0.5f);
        begin (shadow_program, box, sigma * 3);
        shadow_program.set_rect ("u_box", box);
        shadow_program.set_float ("u_radius", radius);
        shadow_program.set_float ("u_sigma", sigma);
        shadow_program.set_color ("u_color", { 0, 0, 0.02f, float.min (alpha, 1) });
        draw ();
    }

    private bool render_spotlights () {
        if (spotlight_layer == null || spotlight_layer.width != current.width || spotlight_layer.height != current.height) {
            if (spotlight_layer != null)
                spotlight_layer.destroy ();
            spotlight_layer = new Target (current.width, current.height);
        }
        spotlight_layer.used_width = current.used_width;
        spotlight_layer.used_height = current.used_height;
        spotlight_layer.bind_and_clear ();
        GL.clear_color (0, 0, 0, SpotlightAction.DIM * (float) doc.spotlight_mix);
        GL.clear (GL.COLOR_BUFFER_BIT);
        GL.blend_equation (GL.MIN);
        foreach (var action in doc.actions)
            if (action is SpotlightAction)
                action.render (this, doc.origin, doc.unit_scale);
        GL.blend_equation (GL.FUNC_ADD);

        current.bind ();
        var saved = clip;
        clip = view;
        blit (spotlight_layer.texture, view, spotlight_layer);
        clip = saved;
        return true;
    }

    public void begin_highlight () {
        if (highlight_depth++ > 0)
            return;
        if (highlight_layer == null || highlight_layer.width != current.width || highlight_layer.height != current.height) {
            if (highlight_layer != null)
                highlight_layer.destroy ();
            highlight_layer = new Target (current.width, current.height);
        }
        highlight_layer.used_width = current.used_width;
        highlight_layer.used_height = current.used_height;
        highlight_layer.bind_and_clear ();
        GL.blend_equation (GL.MAX);
    }

    public void end_highlight () {
        if (--highlight_depth > 0)
            return;
        GL.blend_equation (GL.FUNC_ADD);
        current.bind ();
        var saved = clip;
        var saved_radius = clip_radius;
        var saved_transform = transform;
        var saved_projection = projection;
        clip = view;
        clip_radius = 0;
        set_transform (Affine.identity ());
        GL.blend_func_separate (GL.DST_COLOR, GL.ONE_MINUS_SRC_ALPHA, GL.ONE, GL.ONE_MINUS_SRC_ALPHA);
        blit (highlight_layer.texture, view, highlight_layer);
        GL.blend_func (GL.ONE, GL.ONE_MINUS_SRC_ALPHA);
        clip = saved;
        clip_radius = saved_radius;
        set_transform (saved_transform, saved_projection);
    }

    public async Gdk.Texture to_gpu (Gdk.Texture texture) {
        Bytes? pixels = null;
        size_t stride = 0;
        if (texture is Gdk.MemoryTexture) {
            new Thread<void> ("convert-texture", () => {
                pixels = download (texture, out stride);
                Idle.add (to_gpu.callback);
            });
            yield;
        } else {
            pixels = download (texture, out stride);
        }
        unowned uint8[] data = pixels.get_data ();
        context.make_current ();
        var id = create_texture (texture.width, texture.height, true);
        for (var y = 0; y < texture.height; y += UPLOAD_ROWS) {
            GL.bind_texture (GL.TEXTURE_2D, id);
            upload_rows (&data[y * stride], 0, y, texture.width, int.min (UPLOAD_ROWS, texture.height - y), (int) stride);
            // Lets the driver reuse its upload buffers instead of keeping one for every step
            var fence = GL.fence_sync (GL.SYNC_GPU_COMMANDS_COMPLETE, 0);
            GL.flush ();
            GL.client_wait_sync (fence, 0, UPLOAD_TIMEOUT_NS);
            GL.delete_sync (fence);
            Idle.add (to_gpu.callback);
            yield;
            context.make_current ();
        }
        GL.bind_texture (GL.TEXTURE_2D, id);
        GL.generate_mipmap (GL.TEXTURE_2D);
        yield wait_for_gpu ();
        uploaded[id] = true;
        var builder = new Gdk.GLTextureBuilder ();
        builder.set_context (context);
        builder.set_id (id);
        builder.set_width (texture.width);
        builder.set_height (texture.height);
        builder.set_format (FORMAT);
        builder.set_has_mipmap (true);
        var gpu = builder.build (on_release, (void*) (ulong) id);
        gpu.set_data<uint> (GL_ID_KEY, id);
        return gpu;
    }

    private static Bytes download (Gdk.Texture texture, out size_t stride) {
        var downloader = new Gdk.TextureDownloader (texture);
        downloader.set_format (FORMAT);
        return downloader.download_bytes (out stride);
    }

    private uint upload_texture (Gdk.Texture texture) {
        size_t stride;
        var bytes = download (texture, out stride);
        return upload (bytes.get_data (), texture.width, texture.height, (int) stride, true);
    }

    private uint texture_id (Gdk.Texture texture) {
        var own = texture.get_data<uint> (GL_ID_KEY);
        if (own != 0)
            return own;
        uint id;
        if (textures.lookup_extended (texture, null, out id))
            return id;
        id = upload_texture (texture);
        textures.insert (texture, id);
        texture.weak_ref (forget_texture);
        return id;
    }

    private void forget_texture (Object texture) {
        uint id;
        if (!textures.lookup_extended ((Gdk.Texture) texture, null, out id))
            return;
        textures.remove ((Gdk.Texture) texture);
        context.make_current ();
        GL.delete_textures (1, { id });
    }

    private uint upload (uint8[] data, int width, int height, int stride, bool mipmaps) {
        var id = create_texture (width, height, mipmaps);
        upload_rows (data, 0, 0, width, height, stride);
        if (mipmaps)
            GL.generate_mipmap (GL.TEXTURE_2D);
        return id;
    }

    private static uint create_texture (int width, int height, bool mipmaps) {
        uint[] ids = { 0 };
        GL.gen_textures (1, ids);
        GL.bind_texture (GL.TEXTURE_2D, ids[0]);
        var levels = mipmaps ? (int) Math.floor (Math.log2 (int.max (width, height))) + 1 : 1;
        GL.tex_storage_2d (GL.TEXTURE_2D, levels, GL.RGBA8, width, height);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_MIN_FILTER, mipmaps ? GL.LINEAR_MIPMAP_LINEAR : GL.LINEAR);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_MAG_FILTER, GL.LINEAR);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_WRAP_S, GL.CLAMP_TO_EDGE);
        GL.tex_parameteri (GL.TEXTURE_2D, GL.TEXTURE_WRAP_T, GL.CLAMP_TO_EDGE);
        return ids[0];
    }

    private static void upload_rows (void* data, int x, int y, int width, int height, int stride) {
        GL.pixel_storei (GL.UNPACK_ALIGNMENT, 4);
        GL.pixel_storei (GL.UNPACK_ROW_LENGTH, stride / 4);
        GL.tex_sub_image_2d (GL.TEXTURE_2D, 0, x, y, width, height, GL.RGBA, GL.UNSIGNED_BYTE, data);
        GL.pixel_storei (GL.UNPACK_ROW_LENGTH, 0);
    }

    private void evict_surfaces () {
        foreach (var key in surfaces.get_keys ()) {
            if (surfaces_used.contains (key))
                continue;
            GL.delete_textures (1, { surfaces[key] });
            surfaces.remove (key);
        }
    }

    private Target acquire (int w, int h, bool bucket) {
        var aw = bucket ? (w + BUCKET - 1) / BUCKET * BUCKET : w;
        var ah = bucket ? (h + BUCKET - 1) / BUCKET * BUCKET : h;
        Target? target = null;
        for (var i = 0; i < pool.length; i++) {
            if (pool[i].width == aw && pool[i].height == ah) {
                target = pool.steal_index_fast (i);
                break;
            }
        }
        if (target == null) {
            if (bucket && dmabuf_enabled && allocator == null) {
                allocator = new DmabufAllocator ();
                context.make_current ();
            }
            target = new Target (aw, ah);
            if (bucket && dmabuf_enabled) {
                if (!allocator.usable || !allocator.allocate (target))
                    dmabuf_enabled = false;
            }
        }
        target.reusable = bucket;
        target.used_width = w;
        target.used_height = h;
        return target;
    }

    private static void on_release (void* data) {
        released_lock.lock ();
        released += (uint) (ulong) data;
        var schedule = !reclaim_scheduled;
        reclaim_scheduled = true;
        released_lock.unlock ();
        if (schedule)
            Idle.add (() => {
                instance.context.make_current ();
                instance.reclaim ();
                return Source.REMOVE;
            });
    }

    private void reclaim () {
        released_lock.lock ();
        var ids = (owned) released;
        released = {};
        reclaim_scheduled = false;
        released_lock.unlock ();
        foreach (var id in ids) {
            if (uploaded.remove (id)) {
                GL.delete_textures (1, { id });
                continue;
            }
            void* fence;
            if (fences.steal_extended (id, null, out fence))
                GL.delete_sync (fence);
            Target target;
            if (!handed_out.steal_extended (id, null, out target))
                continue;
            if (!target.reusable) {
                target.destroy ();
                continue;
            }
            pool.add (target);
            while (pool.length > POOL_LIMIT)
                pool.steal_index (0).destroy ();
        }
    }
}
