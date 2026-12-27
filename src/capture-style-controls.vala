public abstract class Gd.CapturePopoverButton : Gtk.Button {
    protected Gtk.Popover popover = new Gtk.Popover () { has_arrow = false, css_classes = { "capture-popover" } };

    construct {
        focusable = false;
        has_frame = false;
        valign = Gtk.Align.CENTER;
        add_css_class ("capture-control");
        popover.set_offset (0, 14);
        popover.set_parent (this);
        clicked.connect (() => popover.popup ());
    }

    public override void dispose () {
        popover?.unparent ();
        popover = null;
        base.dispose ();
    }
}

public class Gd.CaptureColorButton : CapturePopoverButton {
    private const float DISC = 22;
    private const Gdk.RGBA EDGE = { 1, 1, 1, 0.25f };

    public Gdk.RGBA color { get; set; default = { 1, 1, 1, 1 }; }

    private Gtk.Image icon = new Gtk.Image () { pixel_size = 14 };

    public CaptureColorButton (string icon_name, string tooltip, NamedColor[]? colors) {
        Object (tooltip_text: tooltip, width_request: 36, height_request: 36);
        icon.icon_name = icon_name;
        child = icon;

        var swatches = new QuickColorPicker () { can_focus = false };
        swatches.set_color_list (colors ?? ColorPicker.base_colors (true));
        bind_property ("color", swatches, "color", BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL);
        swatches.color_changed.connect (() => popover.popdown ());
        popover.child = swatches;
        popover.add_css_class ("capture-swatches");

        notify["color"].connect (update_icon);
        update_icon ();
    }

    private void update_icon () {
        if (color.alpha < 1 || Colors.is_light_color_rgba (color))
            icon.add_css_class ("dark");
        else
            icon.remove_css_class ("dark");
        queue_draw ();
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        var bounds = Graphene.Rect ().init ((get_width () - DISC) / 2, (get_height () - DISC) / 2, DISC, DISC);
        Gsk.RoundedRect disc = {};
        disc.init_from_rect (bounds, DISC / 2);
        ColorSwatch.draw (snapshot, color, bounds, DISC / 4);
        snapshot.append_border (disc, { 1, 1, 1, 1 }, { EDGE, EDGE, EDGE, EDGE });
        base.snapshot (snapshot);
    }
}

public class Gd.CaptureFontButton : CapturePopoverButton {
    private static Gtk.StringList? families = null;

    public const int MAX_CHARS = 10;

    public string font { get; set; default = "Adwaita Sans"; }
    public int max_chars { get; set; default = MAX_CHARS; }

    construct {
        tooltip_text = _("Font");
        add_css_class ("capture-font");

        var label = new Gtk.Label (null) { ellipsize = Pango.EllipsizeMode.END };
        bind_property ("max-chars", label, "max-width-chars", BindingFlags.SYNC_CREATE);
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        box.append (label);
        box.append (new Gtk.Image.from_icon_name ("pan-down-symbolic") { opacity = 0.6 });
        child = box;
        notify["font"].connect (() => {
            label.label = font;
            label.attributes = family (font);
        });
        notify_property ("font");

        var search = new Gtk.SearchEntry () { placeholder_text = _("Search Fonts") };
        var filter = new Gtk.StringFilter (new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string"));
        search.bind_property ("text", filter, "search");
        var model = new Gtk.FilterListModel (list_families (), filter);
        var list = new Gtk.ListView (new Gtk.NoSelection (model), row_factory ()) { single_click_activate = true };
        list.add_css_class ("capture-font-list");
        list.activate.connect ((position) => {
            var item = (Gtk.StringObject?) model.get_item (position);
            if (item != null)
                font = item.string;
            popover.popdown ();
        });
        search.activate.connect (() => list.activate (0));

        var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        content.append (search);
        content.append (new Gtk.ScrolledWindow () {
            child = list, hscrollbar_policy = Gtk.PolicyType.NEVER, min_content_height = 280, min_content_width = 240
        });
        popover.child = content;
        popover.closed.connect (() => search.text = "");
        clicked.connect (() => search.grab_focus ());
    }

    private static Pango.AttrList family (string name) {
        var attrs = new Pango.AttrList ();
        attrs.insert (Pango.attr_family_new (name));
        return attrs;
    }

    private Gtk.StringList list_families () {
        if (families == null) {
            Pango.FontFamily[] list;
            get_pango_context ().get_font_map ().list_families (out list);
            string[] names = {};
            foreach (var entry in list)
                names += entry.get_name ();
            qsort_with_data<string> (names, sizeof (string), (a, b) => strcmp (a, b));
            families = new Gtk.StringList (names);
        }
        return families;
    }

    private static Gtk.ListItemFactory row_factory () {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((item) => {
            ((Gtk.ListItem) item).child = new Gtk.Inscription (null) { nat_chars = 24, text_overflow = Gtk.InscriptionOverflow.ELLIPSIZE_END };
        });
        factory.bind.connect ((item) => {
            var row = (Gtk.Inscription) ((Gtk.ListItem) item).child;
            row.text = ((Gtk.StringObject) ((Gtk.ListItem) item).item).string;
            row.attributes = family (row.text);
        });
        return factory;
    }
}

public class Gd.CaptureLineStyle : Gtk.Box {
    public LineStyle line_style { get; set; default = LineStyle.ARROW; }

    construct {
        spacing = 2;
        valign = Gtk.Align.CENTER;
        add_css_class ("capture-segments");
        string[] tooltips = { _("Line"), _("Arrow"), _("Double Arrow") };
        Gtk.ToggleButton? first = null;
        foreach (var value in new LineStyle[] { LINE, ARROW, DOUBLE_ARROW }) {
            var button = new Gtk.ToggleButton () {
                icon_name = value.icon_name (), tooltip_text = tooltips[value], focusable = false, group = first,
                css_classes = { "capture-control", "flat", "circular" }
            };
            first = first ?? button;
            button.toggled.connect (() => {
                if (button.active)
                    line_style = value;
            });
            notify["line-style"].connect (() => button.active = line_style == value);
            button.active = line_style == value;
            append (button);
        }
    }
}
