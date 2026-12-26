public class Gd.TransparencyBackground : Gtk.Widget {
    private const float SQUARE_SIZE = 10;
    private const float MAX_TILES = 20;
    private const float INSET = 2;

    private Gtk.Picture? picture_widget;

    public void set_picture_reference (Gtk.Picture picture) {
        picture_widget = picture;
        picture.notify["paintable"].connect (() => {
            if (picture.paintable != null)
                picture.paintable.invalidate_size.connect (queue_draw);
            queue_draw ();
        });
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        var display = PictureGeometry.picture_display_bounds (picture_widget, this);
        var bounds = Graphene.Rect ().init (display.get_x () + INSET, display.get_y () + INSET,
                                            display.get_width () - 2 * INSET, display.get_height () - 2 * INSET);
        var w = bounds.get_width ();
        var h = bounds.get_height ();
        if (w <= 0 || h <= 0)
            return;

        var scale = 1.0f;
        var paintable = picture_widget?.paintable;
        if (paintable != null && paintable.get_intrinsic_width () > 0 && paintable.get_intrinsic_height () > 0)
            scale = float.min (w / paintable.get_intrinsic_width (), h / paintable.get_intrinsic_height ());
        if (scale <= 0)
            return;

        var square = float.max (SQUARE_SIZE * scale, float.max (w / MAX_TILES, h / MAX_TILES));
        var x = bounds.get_x ();
        var y = bounds.get_y ();
        Gdk.RGBA light = { 0.9f, 0.9f, 0.9f, 1 };
        Gdk.RGBA dark = { 0.7f, 0.7f, 0.7f, 1 };

        snapshot.append_color (light, bounds);
        snapshot.push_repeat (bounds, Graphene.Rect ().init (x, y, 2 * square, 2 * square));
        snapshot.append_color (dark, Graphene.Rect ().init (x + square, y, square, square));
        snapshot.append_color (dark, Graphene.Rect ().init (x, y + square, square, square));
        snapshot.pop ();
    }
}
