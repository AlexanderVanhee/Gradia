public abstract class Gd.DrawingAction : Object {
    private const double MAX_RASTER_SIZE = 8192;
    public const double MAX_TILT = Math.PI / 6;
    protected const float HIT_MARGIN = 4;
    private const double PERSPECTIVE_DEPTH = 2.5;

    private static uint next_id;

    public ToolOption options { get; construct set; }
    public double angle { get; private set; }
    public double tilt_x { get; private set; }
    public double tilt_y { get; private set; }
    public uint serial { get; private set; }

    protected uint id = ++next_id;
    protected uint renders;

    public virtual bool keeps_aspect {
        get { return false; }
    }

    public virtual double render_scale {
        get { return 1; }
    }

    public virtual bool can_tilt {
        get { return false; }
    }

    public bool tilted {
        get { return tilt_x != 0 || tilt_y != 0; }
    }

    public abstract Graphene.Rect bounds ();
    public abstract void paint (Painter painter, double raster_scale);
    protected abstract void map_points (PointMap map);
    protected abstract DrawingAction create_copy ();
    protected abstract void copy_from (DrawingAction other);

    protected virtual bool contains (Graphene.Point p) {
        return bounds ().contains_point (p);
    }

    protected void changed () {
        serial++;
    }

    protected static bool is_visible (Gdk.RGBA c) {
        return c.alpha > 0.001f;
    }

    public void render (Painter painter, Graphene.Point origin, double unit_scale, double output_scale = 1) {
        var c = pivot ();
        var s = unit_scale * render_scale;
        var t = Affine.rotate_scale (c, angle, s);
        t.tx += origin.x + (float) (unit_scale * c.x) - c.x;
        t.ty += origin.y + (float) (unit_scale * c.y) - c.y;
        if (tilted)
            set_tilted_transform (painter, t, c);
        else
            painter.set_transform (t);
        var r = bounds ();
        var limit = MAX_RASTER_SIZE / double.max (1, double.max (r.get_width (), r.get_height ()));
        paint (painter, double.min (s * output_scale, double.max (s, limit)));
        painter.set_transform (Affine.identity ());
    }

    private void set_tilted_transform (Painter painter, Affine t, Graphene.Point c) {
        var r = bounds ();
        var hw = r.get_width () / 2.0;
        var hh = r.get_height () / 2.0;
        var depth = double.max (double.max (r.get_width (), r.get_height ()), 1) * PERSPECTIVE_DEPTH;
        double cx = Math.cos (tilt_x), sx = Math.sin (tilt_x), cy = Math.cos (tilt_y), sy = Math.sin (tilt_y);
        double h00 = cy, h01 = 0, h10 = -sy * sx, h11 = cx, g = sy * cx / depth, h = sx / depth;

        double fit = 1;
        foreach (var qx in new double[] { -hw, hw }) {
            foreach (var qy in new double[] { -hh, hh }) {
                var w = g * qx + h * qy + 1;
                var px = (h00 * qx + h01 * qy) / w;
                var py = (h10 * qx + h11 * qy) / w;
                if (px.abs () > 1e-6)
                    fit = double.min (fit, hw / px.abs ());
                if (py.abs () > 1e-6)
                    fit = double.min (fit, hh / py.abs ());
            }
        }
        h00 *= fit;
        h01 *= fit;
        h10 *= fit;
        h11 *= fit;

        var w0 = 1 - g * c.x - h * c.y;
        double[] p0 = { h00 + c.x * g, h01 + c.x * h, -(h00 * c.x + h01 * c.y) + c.x * w0 };
        double[] p1 = { h10 + c.y * g, h11 + c.y * h, -(h10 * c.x + h11 * c.y) + c.y * w0 };
        double[] p2 = { g, h, w0 };

        double[] f0 = new double[3], f1 = new double[3];
        for (var i = 0; i < 3; i++) {
            f0[i] = t.a * p0[i] + t.c * p1[i] + t.tx * p2[i];
            f1[i] = t.b * p0[i] + t.d * p1[i] + t.ty * p2[i];
        }
        painter.set_transform ({ (float) f0[0], (float) f1[0], (float) f0[1], (float) f1[1], (float) f0[2], (float) f1[2] },
                               Projection () { x = (float) p2[0], y = (float) p2[1], w = (float) p2[2] });
    }

    public DrawingAction duplicate () {
        var copy = create_copy ();
        copy.angle = angle;
        copy.tilt_x = tilt_x;
        copy.tilt_y = tilt_y;
        return copy;
    }

    public void restore (DrawingAction other) {
        copy_from (other);
        options.assign_from (other.options);
        angle = other.angle;
        tilt_x = other.tilt_x;
        tilt_y = other.tilt_y;
        changed ();
    }

    public void tilt_to (double x, double y) {
        x = x.clamp (-MAX_TILT, MAX_TILT);
        y = y.clamp (-MAX_TILT, MAX_TILT);
        if (tilt_x == x && tilt_y == y)
            return;
        tilt_x = x;
        tilt_y = y;
        changed ();
    }

    public Graphene.Point pivot () {
        return Geometry.center (bounds ());
    }

    public Graphene.Point to_world (Graphene.Point p) {
        return Geometry.rotate (p, pivot (), angle);
    }

    public Graphene.Point to_local (Graphene.Point p) {
        return Geometry.rotate (p, pivot (), -angle);
    }

    public Graphene.Point[] corners (float pad = 0) {
        var r = bounds ().inset_r (-pad, -pad);
        float x0 = r.get_x (), y0 = r.get_y (), x1 = x0 + r.get_width (), y1 = y0 + r.get_height ();
        return { to_world ({ x0, y0 }), to_world ({ x1, y0 }), to_world ({ x1, y1 }), to_world ({ x0, y1 }) };
    }

    public bool hit (Graphene.Point p) {
        return contains (to_local (p));
    }

    public void translate (double dx, double dy) {
        if (dx == 0 && dy == 0)
            return;
        map_points ((p) => Graphene.Point () { x = p.x + (float) dx, y = p.y + (float) dy });
        changed ();
    }

    public void move_pivot_to (Graphene.Point target) {
        var p = pivot ();
        translate (target.x - p.x, target.y - p.y);
    }

    public void rotate_to (double value) {
        if (angle == value)
            return;
        angle = value;
        changed ();
    }

    public virtual void resize (double sx, double sy) {
        var visual = bounds ();
        var control = control_rect ();
        var gx = geometry_factor (visual.get_width (), control.get_width (), sx);
        var gy = geometry_factor (visual.get_height (), control.get_height (), sy);
        if (gx == 1 && gy == 1)
            return;
        var c = Geometry.center (control);
        map_points ((p) => Graphene.Point () { x = c.x + (float) ((p.x - c.x) * gx), y = c.y + (float) ((p.y - c.y) * gy) });
        changed ();
    }

    protected virtual Graphene.Rect control_rect () {
        float x0 = float.MAX, y0 = float.MAX, x1 = -float.MAX, y1 = -float.MAX;
        map_points ((p) => {
            x0 = float.min (x0, p.x);
            y0 = float.min (y0, p.y);
            x1 = float.max (x1, p.x);
            y1 = float.max (y1, p.y);
            return p;
        });
        return Graphene.Rect ().init (x0, y0, x1 - x0, y1 - y0);
    }

    private static double geometry_factor (float visual, float control, double scale) {
        if (control < 0.5f)
            return 1;
        var target = double.max (visual * scale - (visual - control), 1);
        return target / control;
    }
}

public class Gd.StrokeAction : DrawingAction {
    private static Gdk.Texture? pepper_texture;
    private static HashTable<string, Cairo.ImageSurface>? emoji_surfaces;

    private delegate void StampFunc (Graphene.Rect rect, int index);

    public StrokePoint[] points;

    public StrokeAction (StrokePoint[] points, ToolOption options) {
        Object (options: options);
        this.points = points;
    }

    protected virtual float stroke_width {
        get { return options.pen_style.width (options.size); }
    }

    private float radius (StrokePoint p) {
        return stroke_width / 2 * (options.pen_style.follows_pressure () ? p.width : 1);
    }

    public override Graphene.Rect bounds () {
        float x0 = float.MAX, y0 = float.MAX, x1 = -float.MAX, y1 = -float.MAX;
        foreach (var p in points) {
            var r = radius (p);
            x0 = float.min (x0, p.at.x - r);
            y0 = float.min (y0, p.at.y - r);
            x1 = float.max (x1, p.at.x + r);
            y1 = float.max (y1, p.at.y + r);
        }
        return Graphene.Rect ().init (x0, y0, x1 - x0, y1 - y0);
    }

    public override void paint (Painter painter, double raster_scale) {
        if (points.length == 0)
            return;
        var color = options.primary_color;
        switch (options.pen_style) {
        case PenStyle.NORMAL:
            painter.polyline (points, color, options.size);
            break;
        case PenStyle.RAINBOW:
            painter.polyline (points, color, options.size, false, true);
            break;
        case PenStyle.NEON:
            painter.polyline (points, { color.red, color.green, color.blue, color.alpha * 0.35f }, options.size * 3);
            painter.polyline (points, color, options.size);
            painter.polyline (points, { 1, 1, 1, color.alpha }, options.size * 0.4f);
            break;
        case PenStyle.PEPPER:
            if (pepper_texture == null) {
                try {
                    pepper_texture = ImageIO.load_resource ("/be/alexandervanhee/gradia/images/pepper.png");
                } catch (Error e) {
                    warning ("Failed to load pepper stamp: %s", e.message);
                    break;
                }
            }
            var h = options.size * 4f;
            stamp (h * pepper_texture.width / pepper_texture.height, h, (rect) => painter.texture (pepper_texture, rect, false));
            break;
        default:
            var emojis = options.pen_style.emojis ();
            var size = options.size * 4f;
            stamp (size, size, (rect, i) => {
                var emoji = emojis[i % emojis.length];
                painter.surface (emoji_surface (emoji), rect, "emoji:" + emoji);
            });
            break;
        }
    }

    private void stamp (float w, float h, StampFunc func) {
        var index = 0;
        var next = 0f;
        var walked = 0f;
        var prev = points[0];
        foreach (var p in points) {
            var step = prev.distance (p);
            for (; next <= walked + step; next += w) {
                var center = prev.mix (p, step > 0 ? (next - walked) / step : 0).at;
                func (Graphene.Rect ().init (center.x - w / 2, center.y - h / 2, w, h), index++);
            }
            walked += step;
            prev = p;
        }
    }

    private static Cairo.ImageSurface emoji_surface (string emoji) {
        emoji_surfaces = emoji_surfaces ?? new HashTable<string, Cairo.ImageSurface> (str_hash, str_equal);
        var surface = emoji_surfaces[emoji];
        if (surface != null)
            return surface;
        const int SIZE = 128;
        surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, SIZE, SIZE);
        var cr = new Cairo.Context (surface);
        var layout = Pango.cairo_create_layout (cr);
        var desc = new Pango.FontDescription ();
        desc.set_absolute_size (SIZE * 0.75 * Pango.SCALE);
        layout.set_font_description (desc);
        layout.set_text (emoji, -1);
        Pango.Rectangle ink;
        layout.get_pixel_extents (out ink, null);
        cr.move_to (SIZE / 2.0 - ink.x - ink.width / 2.0, SIZE / 2.0 - ink.y - ink.height / 2.0);
        Pango.cairo_show_layout (cr, layout);
        surface.flush ();
        emoji_surfaces[emoji] = surface;
        return surface;
    }

    protected override bool contains (Graphene.Point p) {
        var prev = points[0];
        foreach (var next in points) {
            if (Geometry.segment_distance (p, prev.at, next.at) <= float.max (radius (prev), radius (next)) + HIT_MARGIN)
                return true;
            prev = next;
        }
        return false;
    }

    protected override void map_points (PointMap map) {
        for (var i = 0; i < points.length; i++)
            points[i].at = map (points[i].at);
    }

    protected override DrawingAction create_copy () {
        return new StrokeAction (points, options.copy ());
    }

    protected override void copy_from (DrawingAction other) {
        points = ((StrokeAction) other).points;
    }
}

public class Gd.HighlighterAction : StrokeAction {
    public HighlighterAction (StrokePoint[] points, ToolOption options, bool straight = false) {
        base (straight && points.length >= 2 ? new StrokePoint[] { points[0], { { points[points.length - 1].at.x, points[0].at.y }, 1 } } : points,
              options);
    }

    protected override float stroke_width {
        get { return options.size * 2; }
    }

    public override void paint (Painter painter, double raster_scale) {
        if (points.length < 2)
            return;
        painter.begin_highlight ();
        painter.polyline (points, options.primary_color, options.size * 2, true);
        painter.end_highlight ();
    }

    protected override DrawingAction create_copy () {
        return new HighlighterAction (points, options.copy ());
    }
}

public class Gd.ArrowAction : DrawingAction {
    private const float HEAD_SIZE = 3;
    private const int CURVE_STEPS = 32;
    private const float BEND_SNAP = 10;

    public Graphene.Point start;
    public Graphene.Point end;
    public Graphene.Point bend;

    public ArrowAction (Graphene.Point start, Graphene.Point end, bool constrain, ToolOption options) {
        Object (options: options);
        this.start = start;
        this.end = constrain ? axis_aligned (start, end) : end;
        bend = Geometry.midpoint (this.start, this.end);
    }

    private static Graphene.Point axis_aligned (Graphene.Point start, Graphene.Point end) {
        if ((end.x - start.x).abs () > (end.y - start.y).abs ())
            return { end.x, start.y };
        return { start.x, end.y };
    }

    private float line_width {
        get { return options.size; }
    }

    public double length {
        get { return start.distance (bend, null, null) + bend.distance (end, null, null); }
    }

    private float padding {
        get { return options.line_style == LineStyle.LINE ? line_width / 2 : options.size * HEAD_SIZE * 0.6f; }
    }

    private Graphene.Point point_at (float t) {
        var middle = Geometry.midpoint (start, end);
        var bulge = 4 * t * (1 - t);
        return { start.x + (end.x - start.x) * t + (bend.x - middle.x) * bulge,
                 start.y + (end.y - start.y) * t + (bend.y - middle.y) * bulge };
    }

    private Graphene.Point[] path () {
        if (bend.near (Geometry.midpoint (start, end), 0.01f))
            return { start, end };
        var points = new Graphene.Point[CURVE_STEPS + 1];
        for (var i = 0; i <= CURVE_STEPS; i++)
            points[i] = point_at ((float) i / CURVE_STEPS);
        return points;
    }

    public void bend_to (Graphene.Point p) {
        var anchor = to_world (start);
        bend = to_local (p);
        if (Geometry.segment_distance (bend, start, end) < BEND_SNAP)
            bend = Geometry.midpoint (start, end);
        var moved = to_world (start);
        translate (anchor.x - moved.x, anchor.y - moved.y);
        changed ();
    }

    public override Graphene.Rect bounds () {
        return Geometry.rect_of_points (path (), padding);
    }

    protected override Graphene.Rect control_rect () {
        return Geometry.rect_of_points (path ());
    }

    protected override bool contains (Graphene.Point p) {
        var points = path ();
        for (var i = 1; i < points.length; i++)
            if (Geometry.segment_distance (p, points[i - 1], points[i]) < 5 + line_width)
                return true;
        return false;
    }

    protected override void map_points (PointMap map) {
        start = map (start);
        end = map (end);
        bend = map (bend);
    }

    protected override void copy_from (DrawingAction other) {
        var o = (ArrowAction) other;
        start = o.start;
        end = o.end;
        bend = o.bend;
    }

    public override void paint (Painter painter, double raster_scale) {
        var distance = length;
        if (distance < 2)
            return;
        var head = options.size * HEAD_SIZE * (distance / 120).clamp (0.3, 1.0);
        painter.polyline (StrokePoint.even (path ()), options.primary_color, line_width);
        if (options.line_style.has_end_head ())
            paint_head (painter, end, point_at (0.9f), head);
        if (options.line_style.has_start_head ())
            paint_head (painter, start, point_at (0.1f), head);
    }

    private void paint_head (Painter painter, Graphene.Point tip, Graphene.Point from, double size) {
        var direction = Math.atan2 (from.y - tip.y, from.x - tip.x);
        Graphene.Point left = { (float) (tip.x + size * Math.cos (direction - Math.PI / 6)),
                                (float) (tip.y + size * Math.sin (direction - Math.PI / 6)) };
        Graphene.Point right = { (float) (tip.x + size * Math.cos (direction + Math.PI / 6)),
                                 (float) (tip.y + size * Math.sin (direction + Math.PI / 6)) };
        painter.polyline (StrokePoint.even ({ left, tip, right }), options.primary_color, line_width);
    }

    protected override DrawingAction create_copy () {
        return new ArrowAction (start, end, false, options.copy ()) { bend = bend };
    }
}

public abstract class Gd.BoxAction : DrawingAction {
    public Graphene.Point start;
    public Graphene.Point end;

    protected BoxAction (Graphene.Point start, Graphene.Point end, bool square, ToolOption options) {
        Object (options: options);
        this.start = start;
        this.end = square ? squared (start, end) : end;
    }

    private static Graphene.Point squared (Graphene.Point start, Graphene.Point end) {
        var size = float.max ((end.x - start.x).abs (), (end.y - start.y).abs ());
        return { end.x < start.x ? start.x - size : start.x + size, end.y < start.y ? start.y - size : start.y + size };
    }

    public override Graphene.Rect bounds () {
        return Geometry.rect_of_points ({ start, end });
    }

    protected override void map_points (PointMap map) {
        start = map (start);
        end = map (end);
    }

    protected override void copy_from (DrawingAction other) {
        var o = (BoxAction) other;
        start = o.start;
        end = o.end;
    }
}

public abstract class Gd.ShapeAction : BoxAction {
    private ShapeKind kind;

    protected ShapeAction (ShapeKind kind, Graphene.Point start, Graphene.Point end, bool square, ToolOption options) {
        base (start, end, square, options);
        this.kind = kind;
    }

    public override void paint (Painter painter, double raster_scale) {
        var box = bounds ().inset_r (options.size / 2f, options.size / 2f);
        if (box.get_width () > 0 && box.get_height () > 0)
            painter.shape (kind, box, options.fill_color, options.primary_color, options.size);
    }

    protected override bool contains (Graphene.Point p) {
        return covers (p, -HIT_MARGIN) && (is_visible (options.fill_color) || !covers (p, options.size + HIT_MARGIN));
    }

    private bool covers (Graphene.Point p, float inset) {
        var box = bounds ().inset_r (inset, inset);
        var center = Geometry.center (box);
        var x = (p.x - center.x) / box.get_width () * 2;
        var y = (p.y - center.y) / box.get_height () * 2;
        return kind == ShapeKind.ELLIPSE ? x * x + y * y <= 1 : x.abs () <= 1 && y.abs () <= 1;
    }
}

public class Gd.RectAction : ShapeAction {
    public RectAction (Graphene.Point start, Graphene.Point end, bool square, ToolOption options) {
        base (ShapeKind.RECTANGLE, start, end, square, options);
    }

    protected override DrawingAction create_copy () {
        return new RectAction (start, end, false, options.copy ());
    }
}

public class Gd.CircleAction : ShapeAction {
    public CircleAction (Graphene.Point start, Graphene.Point end, bool square, ToolOption options) {
        base (ShapeKind.ELLIPSE, start, end, square, options);
    }

    protected override DrawingAction create_copy () {
        return new CircleAction (start, end, false, options.copy ());
    }
}

public class Gd.CensorAction : BoxAction {
    public double block_scale;
    public uint seed = Random.next_int ();

    public double block_size {
        get { return options.size * block_scale; }
    }

    public CensorAction (Graphene.Point start, Graphene.Point end, double display_scale, ToolOption options) {
        base (start, end, false, options);
        block_scale = 1 / double.max (display_scale, 0.0001);
    }

    public override void paint (Painter painter, double raster_scale) {
        painter.pixelate (bounds (), block_size, seed);
    }

    protected override DrawingAction create_copy () {
        var copy = new CensorAction (start, end, 1, options.copy ());
        copy.block_scale = block_scale;
        copy.seed = seed;
        return copy;
    }

    protected override void copy_from (DrawingAction other) {
        base.copy_from (other);
        block_scale = ((CensorAction) other).block_scale;
        seed = ((CensorAction) other).seed;
    }
}

public class Gd.SpotlightAction : BoxAction {
    public const float DIM = 0.55f;

    public SpotlightAction (Graphene.Point start, Graphene.Point end, bool square, ToolOption options) {
        base (start, end, square, options);
    }

    public override void paint (Painter painter, double raster_scale) {
        var box = bounds ();
        painter.spotlight (box, float.min (12, float.min (box.get_width (), box.get_height ()) / 2), { 0, 0, 0, DIM });
    }

    protected override DrawingAction create_copy () {
        return new SpotlightAction (start, end, false, options.copy ());
    }
}

public struct Gd.PictureStyle {
    public float left;
    public float top;
    public float right;
    public float bottom;
    public Gdk.RGBA matte;
    public float radius;
    public float shadow;

    public string key () {
        return "%g|%g|%g|%g|%s|%g|%g".printf (left, top, right, bottom, matte.to_string (), radius, shadow);
    }
}

public class Gd.PictureAction : BoxAction {
    private const float SHADOW_SIZE = 10;
    private const float[] SHADOW_LAYERS = { 0.1f, 0.3f, 0.16f, 0.4f, 1.2f, 0.12f, 1.2f, 3.6f, 0.08f };

    public Gdk.Texture? texture;
    protected ImageAnalysis? analysis;

    public PictureAction (Gdk.Texture? texture, Graphene.Point start, Graphene.Point end, ToolOption options,
                          ImageAnalysis? analysis = null) {
        base (start, end, false, options);
        this.texture = texture;
        this.analysis = analysis;
    }

    public override bool keeps_aspect {
        get { return true; }
    }

    public override bool can_tilt {
        get { return true; }
    }

    protected virtual PictureStyle style () {
        if (analysis == null)
            analysis = ImageAnalysis.of (texture);
        var b = analysis.balance;
        var balanced = options.auto_balance;
        var w = texture.width + (balanced ? b.left + b.right : 0);
        var h = texture.height + (balanced ? b.top + b.bottom : 0);
        return PictureStyle () {
            left = balanced ? b.left : 0,
            top = balanced ? b.top : 0,
            right = balanced ? b.right : 0,
            bottom = balanced ? b.bottom : 0,
            matte = balanced ? b.color : Gdk.RGBA () { alpha = 0 },
            radius = options.corner_radius / 100f * int.min (w, h),
            shadow = options.shadow_strength.clamp (0, 10) / 5f
        };
    }

    public override void paint (Painter painter, double raster_scale) {
        if (texture == null)
            return;
        var st = style ();
        var rect = bounds ();
        var k = rect.get_width () / texture.width;
        var frame = Graphene.Rect ().init (rect.get_x () - st.left * k, rect.get_y () - st.top * k,
                                           rect.get_width () + (st.left + st.right) * k,
                                           rect.get_height () + (st.top + st.bottom) * k);
        var radius = float.min (st.radius * k, float.min (frame.get_width (), frame.get_height ()) / 2);
        if (st.shadow > 0) {
            float box_radius;
            var box = shadow_box (rect, frame, st.matte, radius, k, out box_radius);
            for (var i = 0; i < SHADOW_LAYERS.length; i += 3)
                painter.shadow (box.offset_r (0, SHADOW_LAYERS[i] * SHADOW_SIZE * st.shadow), box_radius,
                                SHADOW_LAYERS[i + 1] * SHADOW_SIZE * st.shadow / 2, SHADOW_LAYERS[i + 2] * st.shadow);
        }
        painter.image (texture, rect, Graphene.Rect ().init (0, 0, 1, 1), frame, st.matte, radius);
    }

    private Graphene.Rect shadow_box (Graphene.Rect rect, Graphene.Rect frame, Gdk.RGBA matte, float radius, float k,
                                      out float box_radius) {
        box_radius = radius;
        if (matte.alpha > 0 || analysis == null)
            return frame;
        var content = analysis.content;
        var x0 = float.max (frame.get_x (), rect.get_x () + content.get_x () * rect.get_width ());
        var y0 = float.max (frame.get_y (), rect.get_y () + content.get_y () * rect.get_height ());
        var x1 = float.min (frame.get_x () + frame.get_width (), rect.get_x () + (content.get_x () + content.get_width ()) * rect.get_width ());
        var y1 = float.min (frame.get_y () + frame.get_height (), rect.get_y () + (content.get_y () + content.get_height ()) * rect.get_height ());
        if (x1 - x0 >= frame.get_width () - 0.5f && y1 - y0 >= frame.get_height () - 0.5f)
            return frame;
        box_radius = float.max (radius, analysis.content_radius * k);
        return Graphene.Rect ().init (x0, y0, float.max (0, x1 - x0), float.max (0, y1 - y0));
    }

    protected override DrawingAction create_copy () {
        return new PictureAction (texture, start, end, options.copy (), analysis);
    }
}

public class Gd.ScreenshotAction : PictureAction {
    public string key = "";
    public float width { get; private set; }
    public float height { get; private set; }
    public PictureStyle frame_style;

    public ScreenshotAction () {
        base (null, { 0, 0 }, { 0, 0 }, new ToolOption (DrawingMode.SELECT));
    }

    public bool transformed {
        get { return start.x != 0 || start.y != 0 || end.x != width || end.y != height || angle != 0 || tilted; }
    }

    public void reset (string key, float width, float height) {
        this.key = key;
        this.width = width;
        this.height = height;
        start = { 0, 0 };
        end = { width, height };
        rotate_to (0);
        tilt_to (0, 0);
        changed ();
    }

    public void set_image (Gdk.Texture? texture, ImageAnalysis? analysis) {
        this.texture = texture;
        this.analysis = analysis;
    }

    protected override PictureStyle style () {
        return frame_style;
    }

    protected override DrawingAction create_copy () {
        var copy = new ScreenshotAction ();
        copy.key = key;
        copy.width = width;
        copy.height = height;
        copy.start = start;
        copy.end = end;
        copy.set_image (texture, analysis);
        copy.frame_style = frame_style;
        return copy;
    }
}

public class Gd.TextAction : DrawingAction {
    private const double MIN_FONT_SIZE = 4;
    private const double MAX_FONT_SIZE = 2000;
    private const double PADDING_X = 4;
    private const double PADDING_Y = 2;
    private const double MIN_WIDTH_EM = 5;

    public Graphene.Point position;
    public double font_size;
    private double wrap_width;

    private string _text;
    private string layout_key = "";
    private Pango.Layout? layout;
    private double ink_y;
    private double ink_width;
    private double ink_height;
    private Cairo.ImageSurface? rendered;
    private string rendered_key = "";
    private string surface_key = "";

    public string text {
        get { return _text; }
        set {
            var before = corners ()[0];
            _text = value;
            changed ();
            var after = corners ()[0];
            translate (before.x - after.x, before.y - after.y);
        }
    }

    public TextAction (Graphene.Point position, string text, ToolOption options, double font_size) {
        Object (options: options);
        this.position = position;
        this.font_size = font_size;
        _text = text;
    }

    public override bool keeps_aspect {
        get { return true; }
    }

    private double outline () {
        return is_visible (options.border_color) ? 3.0 : 0.0;
    }

    public void set_box_width (double value) {
        var inner = double.max (value - 2 * (PADDING_X + outline ()), MIN_WIDTH_EM * font_size);
        if (inner == wrap_width)
            return;
        wrap_width = inner;
        changed ();
    }

    public void place_caret_at (Graphene.Point p) {
        var r = bounds ();
        translate (p.x - r.get_x () - PADDING_X - outline (), p.y - r.get_y () - r.get_height () / 2);
    }

    private void measure () {
        var key = "%g|%g|%s|%s".printf (font_size, wrap_width, options.key (), _text);
        if (key == layout_key)
            return;
        layout_key = key;
        layout = make_layout (new Cairo.Context (new Cairo.ImageSurface (Cairo.Format.ARGB32, 1, 1)));
        Pango.Rectangle extents;
        layout.get_extents (null, out extents);
        ink_y = extents.y / (double) Pango.SCALE;
        ink_width = wrap_width > 0 ? wrap_width : double.max (extents.width / (double) Pango.SCALE, MIN_WIDTH_EM * font_size);
        ink_height = extents.height / (double) Pango.SCALE;
    }

    public override Graphene.Rect bounds () {
        measure ();
        var ox = PADDING_X + outline ();
        var oy = PADDING_Y + outline ();
        return Graphene.Rect ().init (position.x, position.y,
                                      (float) Math.ceil (ink_width + 2 * ox), (float) Math.ceil (ink_height + 2 * oy));
    }

    private Graphene.Point text_origin () {
        var r = bounds ();
        return { (float) (r.get_x () + PADDING_X + outline ()), (float) (r.get_y () + PADDING_Y + outline () - ink_y) };
    }

    private void ensure_rendered (double k) {
        measure ();
        var key = "%s|%g".printf (layout_key, k);
        if (rendered != null && key == rendered_key)
            return;
        var rect = bounds ();
        var ox = PADDING_X + outline ();
        var oy = PADDING_Y + outline () - ink_y;
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, int.max (1, (int) Math.ceil (rect.get_width () * k)),
                                              int.max (1, (int) Math.ceil (rect.get_height () * k)));
        var cr = new Cairo.Context (surface);
        cr.scale (k, k);

        var drawn = make_layout (cr);
        var fill = options.fill_color;
        if (is_visible (fill) && _text != "") {
            cr.set_source_rgba (fill.red, fill.green, fill.blue, fill.alpha);
            background_path (cr, drawn, ox, oy);
            cr.fill ();
        }

        if (outline () > 0) {
            var border = options.border_color;
            outline_path (cr, drawn, ox, oy);
            cr.set_source_rgba (border.red, border.green, border.blue, border.alpha);
            cr.set_line_width (outline () * 2);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            cr.stroke ();
        }
        cr.move_to (ox, oy);
        var color = options.primary_color;
        cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
        Pango.cairo_show_layout (cr, drawn);
        surface.flush ();

        rendered = surface;
        rendered_key = key;
        surface_key = "text:%u:%u".printf (id, ++renders);
    }

    private static void outline_path (Cairo.Context cr, Pango.Layout layout, double ox, double oy) {
        var iter = layout.get_iter ();
        do {
            unowned Pango.GlyphItem? run = iter.get_run_readonly ();
            if (run == null || "Emoji" in run.item.analysis.font.describe ().get_family ())
                continue;
            Pango.Rectangle extents;
            iter.get_run_extents (null, out extents);
            cr.move_to (ox + extents.x / (double) Pango.SCALE, oy + iter.get_baseline () / (double) Pango.SCALE);
            Pango.cairo_glyph_string_path (cr, run.item.analysis.font, run.glyphs);
        } while (iter.next_run ());
    }

    private void background_path (Cairo.Context cr, Pango.Layout layout, double ox, double oy) {
        var n = layout.get_line_count ();
        var x0 = new double[n];
        var x1 = new double[n];
        var top = new double[n];
        var bottom = new double[n];
        var empty = new bool[n];
        var iter = layout.get_iter ();
        for (var i = 0; i < n; i++) {
            Pango.Rectangle lr;
            iter.get_line_extents (null, out lr);
            double lx = lr.x / (double) Pango.SCALE;
            double ly = lr.y / (double) Pango.SCALE;
            double lw = lr.width / (double) Pango.SCALE;
            double lh = lr.height / (double) Pango.SCALE;
            empty[i] = lw == 0;
            if (lw < lh / 3) {
                lx -= (lh / 3 - lw) / 2;
                lw = lh / 3;
            }
            x0[i] = ox + lx - PADDING_X;
            x1[i] = ox + lx + lw + PADDING_X;
            top[i] = oy + ly;
            bottom[i] = oy + ly + lh;
            iter.next_line ();
        }

        var start = 0;
        for (var i = 0; i <= n; i++) {
            if (i < n && !empty[i])
                continue;
            if (i > start) {
                top[start] -= PADDING_Y;
                bottom[i - 1] += PADDING_Y;
                block_path (cr, x0[start:i], x1[start:i], top[start:i], bottom[start:i]);
            }
            start = i + 1;
        }
    }

    private static void block_path (Cairo.Context cr, double[] x0, double[] x1, double[] top, double[] bottom) {
        var n = x0.length;
        var min_height = double.MAX;
        for (var i = 0; i < n; i++)
            min_height = double.min (min_height, bottom[i] - top[i]);

        double[] raw = {};
        for (var i = 0; i < n; i++)
        {
            raw += x1[i];
            raw += top[i];
            raw += x1[i];
            raw += bottom[i];
        }
        for (var i = n - 1; i >= 0; i--)
        {
            raw += x0[i];
            raw += bottom[i];
            raw += x0[i];
            raw += top[i];
        }

        double[] pts = {};
        for (var i = 0; i < raw.length; i += 2) {
            var l = pts.length;
            if (l >= 2 && (raw[i] - pts[l - 2]).abs () < 0.01 && (raw[i + 1] - pts[l - 1]).abs () < 0.01)
                continue;
            pts += raw[i];
            pts += raw[i + 1];
        }
        double[] corners = {};
        var m = pts.length / 2;
        for (var k = 0; k < m; k++) {
            var p = (k + m - 1) % m;
            var q = (k + 1) % m;
            var cross = (pts[2 * k] - pts[2 * p]) * (pts[2 * q + 1] - pts[2 * k + 1])
                        - (pts[2 * k + 1] - pts[2 * p + 1]) * (pts[2 * q] - pts[2 * k]);
            if (cross.abs () > 0.01)
            {
                corners += pts[2 * k];
                corners += pts[2 * k + 1];
            }
        }

        var radius = double.min (6, min_height / 4);
        var c = corners.length / 2;
        const double KAPPA = 0.5523;
        for (var k = 0; k < c; k++) {
            double vx = corners[2 * k], vy = corners[2 * k + 1];
            double px = corners[2 * ((k + c - 1) % c)], py = corners[2 * ((k + c - 1) % c) + 1];
            double nx = corners[2 * ((k + 1) % c)], ny = corners[2 * ((k + 1) % c) + 1];
            var lp = Math.hypot (px - vx, py - vy);
            var ln = Math.hypot (nx - vx, ny - vy);
            var r = double.min (radius, double.min (lp, ln) / 2);
            var ax = vx + (px - vx) / lp * r;
            var ay = vy + (py - vy) / lp * r;
            var bx = vx + (nx - vx) / ln * r;
            var by = vy + (ny - vy) / ln * r;
            if (k == 0)
                cr.move_to (ax, ay);
            else
                cr.line_to (ax, ay);
            cr.curve_to (ax + (vx - ax) * KAPPA, ay + (vy - ay) * KAPPA, bx + (vx - bx) * KAPPA, by + (vy - by) * KAPPA, bx, by);
        }
        cr.close_path ();
    }

    private Pango.Layout make_layout (Cairo.Context cr) {
        var result = Pango.cairo_create_layout (cr);
        var font_options = new Cairo.FontOptions ();
        font_options.set_hint_metrics (Cairo.HintMetrics.OFF);
        font_options.set_hint_style (Cairo.HintStyle.NONE);
        Pango.cairo_context_set_font_options (result.get_context (), font_options);
        result.get_context ().set_round_glyph_positions (false);
        result.context_changed ();
        var desc = new Pango.FontDescription ();
        desc.set_family (options.font);
        desc.set_size ((int) (font_size * Pango.SCALE));
        desc.set_variations ("opsz=%g".printf (font_size));
        result.set_font_description (desc);
        result.set_wrap (Pango.WrapMode.WORD_CHAR);
        result.set_text (_text, -1);
        if (wrap_width > 0)
            result.set_width ((int) Math.ceil (wrap_width * Pango.SCALE));
        return result;
    }

    public Graphene.Point[] selection_quads (int start, int end) {
        Graphene.Point[] quads = {};
        if (start >= end)
            return quads;
        var origin = text_origin ();
        var iter = layout.get_iter ();
        do {
            unowned Pango.LayoutLine line = iter.get_line_readonly ();
            var first = line.start_index;
            var last = first + line.length;
            if (end <= first || start > last)
                continue;
            Pango.Rectangle lr;
            iter.get_line_extents (null, out lr);
            int from, to;
            line.index_to_x (int.max (start, first), false, out from);
            if (end >= last)
                to = lr.width;
            else
                line.index_to_x (end, false, out to);
            var x0 = origin.x + (lr.x + from) / (float) Pango.SCALE;
            var x1 = origin.x + (lr.x + to) / (float) Pango.SCALE;
            var y0 = origin.y + lr.y / (float) Pango.SCALE;
            var y1 = y0 + lr.height / (float) Pango.SCALE;
            if (end > last)
                x1 += (y1 - y0) / 4;
            quads += to_world ({ x0, y0 });
            quads += to_world ({ x1, y0 });
            quads += to_world ({ x1, y1 });
            quads += to_world ({ x0, y1 });
        } while (iter.next_line ());
        return quads;
    }

    public void caret (int index, out Graphene.Point top, out Graphene.Point bottom) {
        var origin = text_origin ();
        var pos = layout.index_to_pos (index.clamp (0, _text.length));
        var x = origin.x + pos.x / (float) Pango.SCALE;
        var y = origin.y + pos.y / (float) Pango.SCALE;
        top = to_world ({ x, y });
        bottom = to_world ({ x, y + pos.height / (float) Pango.SCALE });
    }

    public int index_at (Graphene.Point p) {
        var origin = text_origin ();
        var local = to_local (p);
        int index, trailing;
        layout.xy_to_index ((int) ((local.x - origin.x) * Pango.SCALE), (int) ((local.y - origin.y) * Pango.SCALE),
                            out index, out trailing);
        for (var i = 0; i < trailing && index < _text.length; i++) {
            unichar c;
            _text.get_next_char (ref index, out c);
        }
        return index;
    }

    public override void paint (Painter painter, double raster_scale) {
        if (_text == "")
            return;
        ensure_rendered (double.max (1, raster_scale));
        painter.surface (rendered, bounds (), surface_key);
    }

    public override void resize (double sx, double sy) {
        var size = (font_size * Math.sqrt (sx * sy)).clamp (MIN_FONT_SIZE, MAX_FONT_SIZE);
        if (size == font_size)
            return;
        wrap_width *= size / font_size;
        font_size = size;
        changed ();
    }

    protected override void map_points (PointMap map) {
        position = map (position);
    }

    protected override DrawingAction create_copy () {
        var copy = new TextAction (position, _text, options.copy (), font_size);
        copy.wrap_width = wrap_width;
        return copy;
    }

    protected override void copy_from (DrawingAction other) {
        var o = (TextAction) other;
        position = o.position;
        font_size = o.font_size;
        wrap_width = o.wrap_width;
        _text = o._text;
    }
}

public class Gd.NumberStampAction : DrawingAction {
    private const double MIN_SCALE = 0.2;
    private const double MAX_SCALE = 20;

    public Graphene.Point position;
    public Graphene.Point tail = { 0, 0 };
    public double scale = 1;
    public int64 creation_time;

    private int _number;
    private Cairo.ImageSurface? digits;
    private string digits_key = "";
    private string surface_key = "";
    private Cairo.ImageSurface? cone;
    private string cone_key = "";
    private string cone_surface_key = "";

    public int number {
        get { return _number; }
        set {
            if (_number == value)
                return;
            _number = value;
            changed ();
        }
    }

    public NumberStampAction (Graphene.Point position, int number, ToolOption options) {
        Object (options: options);
        this.position = position;
        _number = number;
        creation_time = get_monotonic_time ();
    }

    public override bool keeps_aspect {
        get { return true; }
    }

    public override double render_scale {
        get { return scale; }
    }

    private double radius {
        get { return options.size * 2 * scale; }
    }

    private bool has_tail {
        get { return Math.hypotf (tail.x, tail.y) > options.size * 2.5f; }
    }

    private Graphene.Point tip {
        get { return { position.x + (float) (tail.x * scale), position.y + (float) (tail.y * scale) }; }
    }

    public void point_to (Graphene.Point target) {
        tail = { (float) ((target.x - position.x) / scale), (float) ((target.y - position.y) / scale) };
        changed ();
    }

    public override Graphene.Rect bounds () {
        var r = (float) (radius + scale);
        var circle = Graphene.Rect ().init (position.x - r, position.y - r, 2 * r, 2 * r);
        return has_tail ? circle.union (Geometry.rect_of_points ({ tip }, 1)) : circle;
    }

    private void paint_tail (Painter painter, Graphene.Point center, float r, double k) {
        var direction = Math.atan2 (tail.y, tail.x);
        var spread = Math.acos (r / Math.hypot (tail.x, tail.y));
        Graphene.Point to = { center.x + tail.x, center.y + tail.y };
        var area = Geometry.rect_of_points ({ to, { center.x - r, center.y - r }, { center.x + r, center.y + r } }, 1);
        var color = options.fill_color;
        var key = "%g|%g|%g|%s|%g".printf (tail.x, tail.y, r, color.to_string (), k);
        if (cone == null || cone_key != key) {
            cone = new Cairo.ImageSurface (Cairo.Format.ARGB32, (int) Math.ceil (area.get_width () * k), (int) Math.ceil (area.get_height () * k));
            var cr = new Cairo.Context (cone);
            cr.scale (k, k);
            cr.translate (-area.get_x (), -area.get_y ());
            cr.move_to (to.x, to.y);
            cr.arc_negative (center.x, center.y, r, direction - spread, direction + spread);
            cr.close_path ();
            cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
            cr.fill ();
            cone.flush ();
            cone_key = key;
            cone_surface_key = "number-cone:%u:%u".printf (id, ++renders);
        }
        painter.surface (cone, area, cone_surface_key);
    }

    public override void paint (Painter painter, double raster_scale) {
        var c = pivot ();
        var center = Graphene.Point () { x = c.x + (float) ((position.x - c.x) / scale), y = c.y + (float) ((position.y - c.y) / scale) };
        var r = options.size * 2f;
        var k = double.max (1, raster_scale);
        if (has_tail)
            paint_tail (painter, center, r, k);
        var circle = Graphene.Rect ().init (center.x - r, center.y - r, 2 * r, 2 * r);
        painter.shape (ShapeKind.ELLIPSE, circle, options.fill_color, { 0, 0, 0, 0 }, 0);

        var size = (int) Math.ceil (2 * r);
        var key = "%d|%s|%g".printf (_number, options.key (), k);
        if (digits == null || digits_key != key) {
            digits = new Cairo.ImageSurface (Cairo.Format.ARGB32, (int) Math.ceil (size * k), (int) Math.ceil (size * k));
            var cr = new Cairo.Context (digits);
            cr.scale (k, k);
            var layout = Pango.cairo_create_layout (cr);
            var desc = Pango.FontDescription.from_string ("Adwaita Sans Bold");
            desc.set_absolute_size (r * 1.2 * Pango.SCALE);
            layout.set_font_description (desc);
            layout.set_text (_number.to_string (), -1);
            Pango.Rectangle ink;
            layout.get_pixel_extents (out ink, null);
            cr.move_to (r - ink.x - ink.width / 2.0, r - ink.y - ink.height / 2.0);
            Pango.cairo_layout_path (cr, layout);
            var color = options.primary_color;
            cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
            cr.fill ();
            digits.flush ();
            digits_key = key;
            surface_key = "number:%u:%u".printf (id, ++renders);
        }
        painter.surface (digits, Graphene.Rect ().init (center.x - r, center.y - r, size, size), surface_key);
    }

    protected override bool contains (Graphene.Point p) {
        return Math.hypot (p.x - position.x, p.y - position.y) <= radius + 5
            || (has_tail && Geometry.segment_distance (p, position, tip) <= 5);
    }

    public override void resize (double sx, double sy) {
        var value = (scale * Math.sqrt (sx * sy)).clamp (MIN_SCALE, MAX_SCALE);
        if (value == scale)
            return;
        scale = value;
        changed ();
    }

    protected override void map_points (PointMap map) {
        position = map (position);
    }

    protected override DrawingAction create_copy () {
        var copy = new NumberStampAction (position, _number, options.copy ());
        copy.tail = tail;
        copy.scale = scale;
        copy.creation_time = creation_time;
        return copy;
    }

    protected override void copy_from (DrawingAction other) {
        var o = (NumberStampAction) other;
        position = o.position;
        tail = o.tail;
        _number = o._number;
        scale = o.scale;
        creation_time = o.creation_time;
    }
}
