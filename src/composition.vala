public class Gd.Composition : Object, Gdk.Paintable {
    private const double SHADOW_BASE_SIZE = 10;

    public LoadedImage? image { get; private set; }
    public Background? background { get; set; }
    public bool frame_enabled { get; set; default = true; }
    public double frame_progress { get; set; default = 1; }
    public double ratio_progress { get; set; default = 1; }
    private Layout ratio_from;
    public int padding { get; set; }
    public int corner_radius { get; set; }
    public string aspect_ratio { get; set; default = ""; }
    public int shadow_strength { get; set; }
    public bool auto_balance { get; set; }


    private Layout layout;

    public struct Layout {
        public double width;
        public double height;
        public Graphene.Rect content;
        public Graphene.Rect source;
        public Graphene.Rect balanced;
        public float radius;
    }

    public signal void changed ();

    construct {
        notify.connect ((pspec) => {
            if (pspec.name == "background")
                connect_background ();
            if (pspec.name == "aspect-ratio")
                ratio_from = layout;
            relayout ();
        });
    }

    private ulong background_handler = 0;
    private Background? connected_background = null;

    private void connect_background () {
        if (connected_background != null && background_handler != 0)
            connected_background.disconnect (background_handler);
        connected_background = background;
        background_handler = background != null ? background.changed.connect (() => relayout ()) : 0;
    }

    public void load (LoadedImage image) {
        this.image = image;
        ratio_from = Layout ();
        relayout ();
    }

    public double unit_scale {
        get { return image != null ? image.unit_scale : 1.0; }
    }

    public Gdk.Texture? display_texture {
        get { return image?.texture; }
    }

    public BalancedPadding balanced_padding {
        get { return image.analysis.balance; }
    }

    private double shadow_factor {
        get { return shadow_strength.clamp (0, 10) / 5.0 * frame_progress.clamp (0, 1); }
    }

    public double shadow_size {
        get { return SHADOW_BASE_SIZE * shadow_factor * unit_scale; }
    }

    public double shadow_strength_factor {
        get { return shadow_factor; }
    }

    public Layout get_layout () {
        return layout;
    }

    private void relayout () {
        if (image == null)
            return;

        var t = frame_progress.clamp (0, 1);
        if (t >= 1)
            layout = compute_layout (true);
        else if (t <= 0)
            layout = compute_layout (false);
        else
            layout = blend (compute_layout (false), compute_layout (true), t);
        if (ratio_progress < 1 && ratio_from.width > 0)
            layout = blend (ratio_from, layout, ratio_progress.clamp (0, 1));

        invalidate_size ();
        invalidate_contents ();
        changed ();
    }

    private static Graphene.Rect blend_rect (Graphene.Rect a, Graphene.Rect b, double t) {
        return Graphene.Rect ().init ((float) (a.get_x () + (b.get_x () - a.get_x ()) * t),
                                      (float) (a.get_y () + (b.get_y () - a.get_y ()) * t),
                                      (float) (a.get_width () + (b.get_width () - a.get_width ()) * t),
                                      (float) (a.get_height () + (b.get_height () - a.get_height ()) * t));
    }

    private static Layout blend (Layout a, Layout b, double t) {
        return Layout () {
            width = a.width + (b.width - a.width) * t,
            height = a.height + (b.height - a.height) * t,
            content = blend_rect (a.content, b.content, t),
            source = blend_rect (a.source, b.source, t),
            balanced = blend_rect (a.balanced, b.balanced, t),
            radius = (float) (a.radius + (b.radius - a.radius) * t)
        };
    }

    private Layout compute_layout (bool framed) {
        var padding = framed ? this.padding : 0;
        var corner_radius = framed ? this.corner_radius : 0;
        var ratio = framed ? AspectRatio.parse (aspect_ratio) : 0;
        if (ratio != 0 && !AspectRatio.check_bounds (ratio)) {
            warning ("Invalid aspect ratio: %s (must be between 0.2 and 5)", aspect_ratio);
            ratio = 0;
        }

        var pixel_width = image.texture.width;
        var pixel_height = image.texture.height;
        double w = pixel_width;
        double h = pixel_height;
        double balance_left = 0, balance_top = 0;

        if (auto_balance) {
            balance_left = image.analysis.balance.left;
            balance_top = image.analysis.balance.top;
            w += image.analysis.balance.left + image.analysis.balance.right;
            h += image.analysis.balance.top + image.analysis.balance.bottom;
        }

        double crop_x = 0, crop_y = 0;
        var visible_w = w;
        var visible_h = h;
        if (padding < 0) {
            var crop = (int) (padding.abs () / 100.0 * double.min (w, h));
            visible_w = double.max (1, w - 2 * crop);
            visible_h = double.max (1, h - 2 * crop);
            crop_x = (int) ((w - visible_w) / 2);
            crop_y = (int) ((h - visible_h) / 2);
        }

        var out_w = double.max (1, visible_w);
        var out_h = double.max (1, visible_h);
        if (padding >= 0) {
            var pad = (int) (padding / 100.0 * double.min (out_w, out_h));
            out_w += pad * 2;
            out_h += pad * 2;
        }
        if (ratio > 0) {
            var current = out_w / out_h;
            if (current < ratio)
                out_w = (int) (out_h * ratio);
            else if (current > ratio)
                out_h = (int) (out_w / ratio);
        }

        var content_x = (int) ((out_w - visible_w) / 2);
        var content_y = (int) ((out_h - visible_h) / 2);

        return Layout () {
            width = out_w,
            height = out_h,
            content = Graphene.Rect ().init ((float) content_x, (float) content_y, (float) visible_w, (float) visible_h),
            balanced = Graphene.Rect ().init ((float) (content_x - crop_x), (float) (content_y - crop_y), (float) w, (float) h),
            source = Graphene.Rect ().init ((float) (content_x - crop_x + balance_left), (float) (content_y - crop_y + balance_top),
                                            pixel_width, pixel_height),
            radius = corner_radius > 0 ? (int) (corner_radius / 100.0 * double.min (visible_w, visible_h)) : 0
        };
    }

    public int output_width {
        get { return (int) layout.width; }
    }

    public int output_height {
        get { return (int) layout.height; }
    }

    public int get_intrinsic_width () {
        return image != null ? int.max (1, (int) Math.round (layout.width / unit_scale)) : 0;
    }

    public int get_intrinsic_height () {
        return image != null ? int.max (1, (int) Math.round (layout.height / unit_scale)) : 0;
    }

    public double get_intrinsic_aspect_ratio () {
        return image != null ? layout.width / layout.height : 0;
    }

    public Gdk.Paintable get_current_image () {
        return this;
    }

    public void snapshot (Gdk.Snapshot gdk_snapshot, double width, double height) {
        if (image == null || image.uploaded)
            return;
        var snapshot = (Gtk.Snapshot) gdk_snapshot;
        var k = (float) (width / layout.width);
        var canvas = Graphene.Rect ().init (0, 0, (float) width, (float) height);
        var content = layout.content.scale (k, k);
        var frame = Gsk.RoundedRect ().init_from_rect (content, layout.radius * k);

        snapshot.push_clip (canvas);
        if (frame_enabled && background != null)
            background.snapshot (snapshot, canvas);
        var blur = (float) shadow_size * k;
        if (image.analysis.content.get_area () > 0.99f)
            snapshot.append_outset_shadow (frame, { 0, 0, 0, 0.35f }, 0, blur / 2, 0, blur * 2);
        snapshot.push_rounded_clip (frame);
        if (auto_balance)
            snapshot.append_color (balanced_padding.color, content);
        snapshot.append_scaled_texture (image.texture, Gsk.ScalingFilter.TRILINEAR, layout.source.scale (k, k));
        snapshot.pop ();
        snapshot.pop ();
    }

    public void units_to_canvas (double ux, double uy, out double cx, out double cy) {
        cx = layout.source.get_x () + ux * unit_scale;
        cy = layout.source.get_y () + uy * unit_scale;
    }

    public void canvas_to_units (double cx, double cy, out double ux, out double uy) {
        ux = (cx - layout.source.get_x ()) / unit_scale;
        uy = (cy - layout.source.get_y ()) / unit_scale;
    }
}
