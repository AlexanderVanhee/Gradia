[Compact]
public class Gd.PictureGeometry {
    public static Graphene.Rect picture_display_bounds (Gtk.Picture? picture, Gtk.Widget fallback) {
        var paintable = picture?.paintable;
        if (paintable == null)
            return Graphene.Rect ().init (0, 0, fallback.get_width (), fallback.get_height ());

        var widget_width = picture.get_width ();
        var widget_height = picture.get_height ();
        var image_width = paintable.get_intrinsic_width ();
        var image_height = paintable.get_intrinsic_height ();
        if (image_width <= 0 || image_height <= 0)
            return Graphene.Rect ().init (0, 0, widget_width, widget_height);

        var scale = float.min ((float) widget_width / image_width, (float) widget_height / image_height);
        var w = image_width * scale;
        var h = image_height * scale;
        return Graphene.Rect ().init ((widget_width - w) / 2, (widget_height - h) / 2, w, h);
    }
}
