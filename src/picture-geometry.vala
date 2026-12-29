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

        var ratio = paintable.get_intrinsic_aspect_ratio ();
        if (ratio <= 0)
            ratio = (double) image_width / image_height;
        var w = (float) double.min (widget_width, widget_height * ratio);
        var h = (float) double.min (widget_height, widget_width / ratio);
        return Graphene.Rect ().init ((widget_width - w) / 2, (widget_height - h) / 2, w, h);
    }
}
