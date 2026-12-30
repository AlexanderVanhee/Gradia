public class Gd.CropOverlay : Gtk.Widget {
    private const float GRAB = 15;
    private const float INNER_GRAB = 6;
    private const double MIN_SIZE = 16;
    private const Gdk.RGBA DIM = { 0.2f, 0.2f, 0.2f, 0.6f };
    public const Gdk.RGBA SHELL_DIM = { 0, 0, 0, 0.5f };
    public const int HANDLE_SIZE = 24;
    private const uint LEFT = 1;
    private const uint TOP = 2;
    private const uint RIGHT = 4;
    private const uint BOTTOM = 8;
    private const uint MOVE = 15;

    public bool interactive { get; set; default = false; }
    public double aspect_ratio { get; set; default = 0.0; }
    public bool freehand { get; set; default = false; }
    public bool handles_only { get; set; default = false; }
    public bool dragging { get; private set; default = false; }

    public signal void changed ();

    private Gtk.Picture? picture;
    private double x = 0;
    private double y = 0;
    private double w = 1;
    private double h = 1;
    private double sx;
    private double sy;
    private double sw;
    private double sh;
    private uint grabbed = 0;
    private bool drawing = false;
    private bool drawn = false;

    construct {
        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((gesture, px, py) => {
            var redraw = Gdk.ModifierType.CONTROL_MASK in gesture.get_current_event_state ();
            grabbed = redraw ? 0 : edges_at (px, py);
            if (grabbed == 0) {
                begin_drawing (gesture, px, py);
                return;
            }
            sx = x;
            sy = y;
            sw = w;
            sh = h;
            gesture.set_state (Gtk.EventSequenceState.CLAIMED);
        });
        drag.drag_update.connect (on_drag_update);
        drag.drag_end.connect (on_drag_end);
        add_controller (drag);

        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((px, py) => {
            if (grabbed == 0)
                set_cursor_from_name (cursor_for (edges_at (px, py)));
        });
        add_controller (motion);

        notify["interactive"].connect (() => {
            grabbed = 0;
            set_cursor_from_name (interactive ? "crosshair" : "default");
            queue_draw ();
        });
        notify["aspect-ratio"].connect (() => fit (w, h, x + w / 2, y + h / 2, 0));
    }

    public override bool contains (double px, double py) {
        if (!handles_only)
            return base.contains (px, py);
        var edges = edges_at (px, py);
        if (edges == 0 || edges == MOVE)
            return false;
        var c = crop ();
        var dx = double.min ((px - c.get_x ()).abs (), (px - c.get_x () - c.get_width ()).abs ());
        var dy = double.min ((py - c.get_y ()).abs (), (py - c.get_y () - c.get_height ()).abs ());
        return Math.hypot (dx, dy) <= HANDLE_SIZE / 2 || !c.inset_r (INNER_GRAB, INNER_GRAB).contains_point ({ (float) px, (float) py });
    }

    public void set_picture_reference (Gtk.Picture picture) {
        this.picture = picture;
        picture.notify["paintable"].connect (() => {
            if (picture.paintable != null)
                picture.paintable.invalidate_size.connect (() => fit (w, h, x + w / 2, y + h / 2, 0));
            fit (w, h, x + w / 2, y + h / 2, 0);
        });
    }

    public void get_crop_rectangle (out double x, out double y, out double width, out double height) {
        x = this.x;
        y = this.y;
        width = w;
        height = h;
    }

    public bool has_crop () {
        return freehand ? drawn : w != 1 || h != 1;
    }

    public void set_crop_rectangle (double x, double y, double width, double height) {
        this.x = x;
        this.y = y;
        w = width;
        h = height;
        drawn = true;
        clamp ();
    }

    public void clear () {
        x = y = 0;
        w = h = 1;
        drawn = false;
        queue_draw ();
        changed ();
    }

    private Graphene.Rect image () {
        return PictureGeometry.picture_display_bounds (picture, this);
    }

    private Graphene.Rect crop () {
        var img = image ();
        return Graphene.Rect ().init ((float) (img.get_x () + x * img.get_width ()), (float) (img.get_y () + y * img.get_height ()),
                                      (float) (w * img.get_width ()), (float) (h * img.get_height ()));
    }

    private double target () {
        var img = image ();
        return aspect_ratio > 0 && img.get_width () > 0 ? aspect_ratio * img.get_height () / img.get_width () : 0;
    }

    private void fit (double width, double height, double cx, double cy, uint edges) {
        var t = target ();
        if (t > 0 && (edges & (TOP | BOTTOM)) == edges)
            width = edges == 0 ? double.min (width, height * t) : height * t;
        if (t > 0)
            height = width / t;
        x = (edges & (LEFT | RIGHT)) == LEFT ? sx + sw - width : (edges & RIGHT) != 0 ? sx : cx - width / 2;
        y = (edges & (TOP | BOTTOM)) == TOP ? sy + sh - height : (edges & BOTTOM) != 0 ? sy : cy - height / 2;
        w = width;
        h = height;
        clamp ();
    }

    private void clamp () {
        var img = image ();
        w = w.clamp (img.get_width () > 0 ? double.min (1, MIN_SIZE / img.get_width ()) : 1, 1);
        h = h.clamp (img.get_height () > 0 ? double.min (1, MIN_SIZE / img.get_height ()) : 1, 1);
        x = x.clamp (0, 1 - w);
        y = y.clamp (0, 1 - h);
        queue_draw ();
        changed ();
    }

    public void begin_drawing (Gtk.GestureDrag gesture, double px, double py) {
        var img = image ();
        sx = ((px - img.get_x ()) / img.get_width ()).clamp (0, 1);
        sy = ((py - img.get_y ()) / img.get_height ()).clamp (0, 1);
        drawing = true;
        gesture.set_state (Gtk.EventSequenceState.CLAIMED);
    }

    public void on_drag_end () {
        grabbed = 0;
        drawing = false;
        dragging = false;
        changed ();
    }

    public void on_drag_update (double ox, double oy) {
        var img = image ();
        if (drawing) {
            var width = ((sx + ox / img.get_width ()).clamp (0, 1) - sx).abs ();
            var height = ((sy + oy / img.get_height ()).clamp (0, 1) - sy).abs ();
            var t = target ();
            if (t > 0) {
                width = double.min (double.max (width, height * t), double.min (ox < 0 ? sx : 1 - sx, (oy < 0 ? sy : 1 - sy) * t));
                height = width / t;
            }
            dragging = true;
            set_crop_rectangle (ox < 0 ? sx - width : sx, oy < 0 ? sy - height : sy, width, height);
            return;
        }
        dragging = grabbed != 0;
        if (grabbed == 0 || img.get_width () <= 0 || img.get_height () <= 0)
            return;
        var dx = ox / img.get_width ();
        var dy = oy / img.get_height ();
        if (grabbed == MOVE) {
            x = sx + dx;
            y = sy + dy;
            clamp ();
            return;
        }
        var width = sw + ((grabbed & RIGHT) != 0 ? dx : (grabbed & LEFT) != 0 ? -dx : 0);
        var height = sh + ((grabbed & BOTTOM) != 0 ? dy : (grabbed & TOP) != 0 ? -dy : 0);
        fit (width, height, sx + sw / 2, sy + sh / 2, grabbed);
    }

    private uint edges_at (double px, double py) {
        if (!interactive || picture?.paintable == null || (freehand && !drawn))
            return 0;
        var c = crop ();
        float l = c.get_x (), t = c.get_y (), r = l + c.get_width (), b = t + c.get_height ();
        uint edges = 0;
        if (t - GRAB <= py <= b + GRAB && double.min ((px - l).abs (), (px - r).abs ()) <= GRAB)
            edges |= (px - l).abs () <= (px - r).abs () ? LEFT : RIGHT;
        if (l - GRAB <= px <= r + GRAB && double.min ((py - t).abs (), (py - b).abs ()) <= GRAB)
            edges |= (py - t).abs () <= (py - b).abs () ? TOP : BOTTOM;
        return edges == 0 && c.contains_point ({ (float) px, (float) py }) ? MOVE : edges;
    }

    private static unowned string cursor_for (uint edges) {
        switch (edges) {
        case LEFT | TOP: return "nw-resize";
        case RIGHT | TOP: return "ne-resize";
        case RIGHT | BOTTOM: return "se-resize";
        case LEFT | BOTTOM: return "sw-resize";
        case LEFT: case RIGHT: return "ew-resize";
        case TOP: case BOTTOM: return "ns-resize";
        case MOVE: return "move";
        default: return "crosshair";
        }
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        if (picture?.paintable == null)
            return;
        if (!has_crop ()) {
            if (freehand)
                snapshot.append_color (SHELL_DIM, image ());
            return;
        }
        var s = (float) get_scale_factor ();
        var img = image ();
        var c = crop ();
        float x0 = snap (img.get_x () - 1, s), y0 = snap (img.get_y () - 1, s);
        float x1 = snap (img.get_x () + img.get_width (), s), y1 = snap (img.get_y () + img.get_height (), s);
        float l = snap (c.get_x (), s), t = snap (c.get_y (), s);
        float r = snap (c.get_x () + c.get_width (), s), b = snap (c.get_y () + c.get_height (), s);

        var dim = freehand ? SHELL_DIM : DIM;
        rect (snapshot, dim, x0, y0, x1 - x0, t - y0);
        rect (snapshot, dim, x0, b, x1 - x0, y1 - b);
        rect (snapshot, dim, x0, t, l - x0, b - t);
        rect (snapshot, dim, r, t, x1 - r, b - t);

        Gdk.RGBA border = { 1, 1, 1, freehand ? 1 : interactive ? 0.8f : 0.5f };
        rect (snapshot, border, l, t - 1, r - l, 2);
        rect (snapshot, border, l, b - 1, r - l, 2);
        rect (snapshot, border, l - 1, t, 2, b - t);
        rect (snapshot, border, r - 1, t, 2, b - t);
        if (!interactive)
            return;

        Gdk.RGBA white = { 1, 1, 1, 1 };
        if (freehand) {
            foreach (var x in new float[] { l, r })
                foreach (var y in new float[] { t, b })
                    round_handle (snapshot, white, x, y);
            return;
        }

        const float LW = 4, LL = 25;
        float lw = float.min (LL, r - l), lh = float.min (LL, b - t);
        for (var i = 0; i < 4; i++) {
            bool right = i == 1 || i == 2, bottom = i >= 2;
            float fx = right ? r : l, fy = bottom ? b : t;
            rect (snapshot, white, right ? fx - lw : fx - LW, bottom ? fy : fy - LW, lw + LW, LW);
            rect (snapshot, white, right ? fx : fx - LW, bottom ? fy - lh : fy - LW, LW, lh + LW);
        }
    }

    private static void round_handle (Gtk.Snapshot snapshot, Gdk.RGBA color, float x, float y) {
        const float R = HANDLE_SIZE / 2;
        var circle = Gsk.RoundedRect ().init_from_rect (Graphene.Rect ().init (x - R, y - R, HANDLE_SIZE, HANDLE_SIZE), R);
        snapshot.append_outset_shadow (circle, { 0, 0, 0, 0.2f }, 0, 1, 2, 3);
        snapshot.push_rounded_clip (circle);
        snapshot.append_color (color, circle.bounds);
        snapshot.pop ();
    }

    private static float snap (float v, float s) {
        return Math.roundf (v * s) / s;
    }

    private static void rect (Gtk.Snapshot snapshot, Gdk.RGBA color, float x, float y, float w, float h) {
        if (w > 0 && h > 0)
            snapshot.append_color (color, Graphene.Rect ().init (x, y, w, h));
    }
}
