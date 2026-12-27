public class Gd.LinePreview : Gtk.Widget {
    private const float HEAD = 6;

    private LineStyle _line_style;
    public uint line_style {
        get { return _line_style; }
        set {
            _line_style = (LineStyle) value;
            queue_draw ();
        }
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        var stroke = new Gsk.Stroke (2.5f);
        stroke.set_line_cap (Gsk.LineCap.ROUND);
        stroke.set_line_join (Gsk.LineJoin.ROUND);
        var left = stroke.get_line_width ();
        var right = get_width () - left;
        var y = get_height () / 2f;

        var path = new Gsk.PathBuilder ();
        path.move_to (left, y);
        path.line_to (right, y);
        if (_line_style.has_end_head ())
            add_head (path, right, y, -HEAD);
        if (_line_style.has_start_head ())
            add_head (path, left, y, HEAD);
        snapshot.append_stroke (path.to_path (), stroke, get_color ());
    }

    private static void add_head (Gsk.PathBuilder path, float x, float y, float dx) {
        path.move_to (x + dx, y - HEAD);
        path.line_to (x, y);
        path.line_to (x + dx, y + HEAD);
    }
}
