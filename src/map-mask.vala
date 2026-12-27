public class Gd.MapMask : Object {
    private const uint ANIMATION_TIME = 250;
    private const int64 FADE_TIME = 200000;

    private Gdk.Surface surface;
    private Gsk.Renderer renderer;
    private Gdk.Texture texture;
    private Graphene.Rect bounds;
    private int64 start = 0;
    private bool shown = false;
    private bool fading;

    public static bool cover (Gtk.Window window, Gdk.Texture texture, int width, int height) {
        try {
            var mask = new MapMask (window.get_surface (), texture, width, height, window.get_settings ().gtk_enable_animations);
            Timeout.add (ANIMATION_TIME, () => {
                mask.remove ();
                return Source.REMOVE;
            });
            return true;
        } catch (Error e) {
            info ("Could not cover the window animation: %s", e.message);
            return false;
        }
    }

    private MapMask (Gdk.Surface parent, Gdk.Texture texture, int width, int height, bool fading) throws Error {
        this.texture = texture;
        this.fading = fading;
        bounds = Graphene.Rect ().init (0, 0, width, height);
        surface = new Gdk.Surface.popup (parent, false);
        renderer = Gsk.Renderer.for_surface (surface);
        if (renderer == null) {
            surface.destroy ();
            throw new IOError.FAILED ("No renderer");
        }
        surface.set_input_region (new Cairo.Region ());
        surface.render.connect (on_render);

        var layout = new Gdk.PopupLayout ({ 0, 0, 1, 1 }, Gdk.Gravity.NORTH_WEST, Gdk.Gravity.NORTH_WEST);
        layout.set_anchor_hints (0);
        ((Gdk.Popup) surface).present (width, height, layout);
        surface.queue_render ();
    }

    private bool on_render (Cairo.Region region) {
        var now = surface.get_frame_clock ().get_frame_time ();
        if (!shown || start == 0)
            start = shown ? now : 0;
        var progress = !fading ? 1 : shown ? ((now - start) / (double) FADE_TIME).clamp (0, 1) : 0;
        shown = true;
        var dim = CropOverlay.SHELL_DIM;
        dim.alpha *= (float) (1 - (1 - progress) * (1 - progress));

        var snapshot = new Gtk.Snapshot ();
        snapshot.append_texture (texture, bounds);
        snapshot.append_color (dim, bounds);
        renderer.render (snapshot.free_to_node (), null);
        if (progress < 1)
            Idle.add (() => {
                if (!surface.is_destroyed ())
                    surface.queue_render ();
                return Source.REMOVE;
            });
        return true;
    }

    private void remove () {
        surface.render.disconnect (on_render);
        renderer.unrealize ();
        surface.destroy ();
    }
}
