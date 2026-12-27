public class Gd.LineStyleDropdown : Adw.Bin {
    private Gtk.DropDown dropdown;

    [CCode (notify = false)]
    public LineStyle line_style {
        get { return (LineStyle) dropdown.selected; }
        set { dropdown.selected = value; }
    }

    construct {
        string[] labels = {};
        foreach (var style in LineStyle.ALL)
            labels += style.label ();

        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            ((Gtk.ListItem) obj).child = new Gtk.DrawingArea () { content_width = 80, content_height = 20, hexpand = true };
        });
        factory.bind.connect ((obj) => {
            var item = (Gtk.ListItem) obj;
            var style = (LineStyle) item.position;
            item.accessible_label = ((Gtk.StringObject) item.item).string;
            ((Gtk.DrawingArea) item.child).set_draw_func ((area, cr, width, height) => draw_preview (area, cr, width, height, style));
        });

        dropdown = new Gtk.DropDown (new Gtk.StringList (labels), null) { factory = factory };
        dropdown.notify["selected"].connect (() => notify_property ("line-style"));
        child = dropdown;
    }

    private static void draw_preview (Gtk.DrawingArea area, Cairo.Context cr, int width, int height, LineStyle style) {
        const double LINE_WIDTH = 2.5;
        const double HEAD = 6;
        var y = height / 2.0;
        double left = LINE_WIDTH, right = width - LINE_WIDTH;

        Gdk.cairo_set_source_rgba (cr, area.get_color ());
        cr.set_line_width (LINE_WIDTH);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.move_to (left, y);
        cr.line_to (right, y);
        if (style.has_end_head ()) {
            cr.move_to (right - HEAD, y - HEAD);
            cr.line_to (right, y);
            cr.line_to (right - HEAD, y + HEAD);
        }
        if (style.has_start_head ()) {
            cr.move_to (left + HEAD, y - HEAD);
            cr.line_to (left, y);
            cr.line_to (left + HEAD, y + HEAD);
        }
        cr.stroke ();
    }
}
