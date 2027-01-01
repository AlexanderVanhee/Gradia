public class Gd.GradientView : Gtk.Widget {
    public Gradient? gradient { get; set; }

    private Gdk.Texture? texture;

    construct {
        notify["gradient"].connect (invalidate);
    }

    protected void invalidate () {
        texture = null;
        queue_draw ();
    }

    public override void size_allocate (int width, int height, int baseline) {
        texture = null;
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        var width = get_width ();
        var height = get_height ();
        if (gradient == null || width <= 0 || height <= 0)
            return;

        if (texture == null) {
            var document = new Document ();
            document.set_size (width, height);
            document.background = new GradientBackground (gradient);
            try {
                texture = Renderer.get_default ().render (document, get_scale_factor ());
            } catch (Error e) {
                warning ("Failed to render gradient preview: %s", e.message);
                return;
            }
        }

        snapshot.append_texture (texture, Graphene.Rect ().init (0, 0, width, height));
    }
}
