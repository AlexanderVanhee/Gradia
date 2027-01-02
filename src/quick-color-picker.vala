public struct Gd.NamedColor {
    public Gdk.RGBA color;
    public string name;
}

namespace Gd.ColorPicker {
    public NamedColor[] base_colors (bool transparent = false) {
        NamedColor[] colors = {
            { { 0.88f, 0.11f, 0.14f, 1 }, _("Red") },
            { { 0.18f, 0.76f, 0.49f, 1 }, _("Green") },
            { { 0.21f, 0.52f, 0.89f, 1 }, _("Blue") },
            { { 0.96f, 0.83f, 0.18f, 1 }, _("Yellow") },
            { { 0, 0, 0, 1 }, _("Black") },
            { { 1, 1, 1, 1 }, _("White") }
        };
        if (transparent)
            colors += NamedColor () { color = { 0, 0, 0, 0 }, name = _("Transparent") };
        return colors;
    }

    public async Gdk.RGBA? choose_color (Gtk.Widget widget, Gdk.RGBA initial, bool with_alpha) {
        var dialog = new Gtk.ColorDialog () { title = _("Choose Color"), with_alpha = with_alpha };
        try {
            return yield dialog.choose_rgba (widget.get_root () as Gtk.Window, initial, null);
        } catch (Error e) {
            return null;
        }
    }

    public bool colors_match (Gdk.RGBA a, Gdk.RGBA b) {
        const float TOLERANCE = 0.01f;
        return (a.red - b.red).abs () < TOLERANCE && (a.green - b.green).abs () < TOLERANCE
            && (a.blue - b.blue).abs () < TOLERANCE && (a.alpha - b.alpha).abs () < TOLERANCE;
    }
}

public class Gd.ColorSwatch : Gtk.Widget {
    private const float CHECKER_SIZE = 10;
    private const Gdk.RGBA CHECKER_LIGHT = { 0.898f, 0.898f, 0.898f, 1 };
    private const Gdk.RGBA CHECKER_DARK = { 0.698f, 0.698f, 0.698f, 1 };

    public Gdk.RGBA color { get; construct; }

    public ColorSwatch (Gdk.RGBA color) {
        Object (color: color, hexpand: true, vexpand: true);
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        draw (snapshot, color, Graphene.Rect ().init (0, 0, get_width (), get_height ()), CHECKER_SIZE);
    }

    public static void draw (Gtk.Snapshot snapshot, Gdk.RGBA color, Graphene.Rect bounds, float checker) {
        var circle = Gsk.RoundedRect ();
        circle.init_from_rect (bounds, float.min (bounds.get_width (), bounds.get_height ()) / 2);
        snapshot.push_rounded_clip (circle);

        if (color.alpha < 1) {
            snapshot.append_color (CHECKER_DARK, bounds);
            for (var y = 0; y * checker < bounds.get_height (); y++)
                for (var x = y % 2; x * checker < bounds.get_width (); x += 2)
                    snapshot.append_color (CHECKER_LIGHT, Graphene.Rect ().init (bounds.get_x () + x * checker, bounds.get_y () + y * checker, checker, checker));
        }
        snapshot.append_color (color, bounds);

        snapshot.pop ();
    }
}

public class Gd.ColorSwatchButton : Gtk.Button {
    public Gdk.RGBA? color { get; construct; }
    public int size { get; construct; }

    private Gtk.Image checkmark;

    public bool selected {
        set {
            if (value) {
                add_css_class ("selected");
                checkmark.add_css_class ("visible");
            } else {
                remove_css_class ("selected");
                checkmark.remove_css_class ("visible");
            }
        }
    }

    public ColorSwatchButton (Gdk.RGBA? color, string tooltip, int size = 24) {
        Object (color: color, size: size, tooltip_text: tooltip);
    }

    construct {
        valign = halign = Gtk.Align.CENTER;
        width_request = height_request = size;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("color-button");
        add_css_class (color != null ? "flat" : "color-picker-button");

        checkmark = new Gtk.Image.from_icon_name ("object-select-symbolic") {
            pixel_size = size >= 32 ? 16 : 12, halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER
        };
        checkmark.add_css_class ("checkmark-icon");
        if (color != null && Colors.is_light_color_rgba (color))
            checkmark.add_css_class ("dark");

        var overlay = new Gtk.Overlay ();
        if (color != null)
            overlay.child = new ColorSwatch (color);
        overlay.add_overlay (checkmark);
        child = overlay;
    }
}

public class Gd.QuickColorPicker : Gtk.Grid {
    public Gdk.RGBA color { get; set; default = { 0.2f, 0.4f, 1.0f, 1.0f }; }
    public int selected_index { get; private set; default = -1; }
    public int columns { get; set; default = 0; }
    public bool show_selection { get; set; default = true; }

    public signal void color_changed (Gdk.RGBA color);

    private NamedColor[] palette = {};
    private ColorSwatchButton[] buttons = {};
    private ColorSwatchButton custom_button;

    construct {
        halign = Gtk.Align.CENTER;
        column_spacing = 16;
        margin_top = margin_bottom = margin_start = margin_end = 6;
        notify["color"].connect (update_selection);
        notify["show-selection"].connect (update_selection);
        set_color_list (null);
    }

    public void set_color_list (NamedColor[]? colors) {
        palette = colors ?? ColorPicker.base_colors ();
        Gtk.Widget? child;
        while ((child = get_first_child ()) != null)
            remove (child);
        buttons = {};

        var row_length = columns > 0 ? columns : palette.length + 1;
        for (var i = 0; i < palette.length; i++) {
            var picked = palette[i].color;
            var button = new ColorSwatchButton (picked, palette[i].name);
            button.clicked.connect (() => pick_color (picked));
            var cell = i < row_length - 1 ? i : i + 1;
            attach (button, cell % row_length, cell / row_length);
            buttons += button;
        }

        custom_button = new ColorSwatchButton (null, _("More Colors…"));
        custom_button.clicked.connect (() => choose_custom.begin ());
        attach (custom_button, row_length - 1, 0);
        update_selection ();
    }

    private void pick_color (Gdk.RGBA picked) {
        color = picked;
        color_changed (picked);
    }

    private async void choose_custom () {
        var chosen = yield ColorPicker.choose_color (this, color, true);
        if (chosen != null)
            pick_color (chosen);
    }

    private void update_selection () {
        selected_index = -1;
        for (var i = 0; i < palette.length; i++) {
            if (selected_index < 0 && ColorPicker.colors_match (palette[i].color, color))
                selected_index = i;
            buttons[i].selected = show_selection && i == selected_index;
        }
        custom_button.selected = show_selection && selected_index < 0;
    }
}

public class Gd.SimpleColorPicker : Gtk.Button {
    private const float RADIUS = 9;

    public Gdk.RGBA color { get; set; default = { 0.2f, 0.4f, 1.0f, 1.0f }; }
    public new string icon_name { get; set; default = ""; }
    public string text { get; set; default = ""; }

    public signal void color_changed (Gdk.RGBA color);

    private QuickColorPicker swatches = new QuickColorPicker ();
    private Gtk.Popover popover;

    construct {
        has_frame = false;
        add_css_class ("simple-color-picker");

        var icon = new Gtk.Image ();
        var label = new Gtk.Label (null);
        bind_property ("icon-name", icon, "icon-name", BindingFlags.SYNC_CREATE);
        bind_property ("icon-name", icon, "visible", BindingFlags.SYNC_CREATE, is_set);
        bind_property ("text", label, "label", BindingFlags.SYNC_CREATE);
        bind_property ("text", label, "visible", BindingFlags.SYNC_CREATE, is_set);
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
            halign = Gtk.Align.CENTER,
            valign = Gtk.Align.CENTER,
            margin_top = 8,
            margin_bottom = 8,
            margin_start = 12,
            margin_end = 12,
        };
        box.append (icon);
        box.append (label);
        child = box;

        swatches.set_color_list (ColorPicker.base_colors (true));
        bind_property ("color", swatches, "color", BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL);
        swatches.color_changed.connect ((picked) => {
            popover.popdown ();
            color_changed (picked);
        });
        popover = new Gtk.Popover () { child = swatches };
        popover.set_parent (this);
        clicked.connect (() => popover.popup ());

        notify["color"].connect (update_style);
        update_style ();
    }

    public override void dispose () {
        popover?.unparent ();
        popover = null;
        base.dispose ();
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        if (color.alpha > 0) {
            var bounds = Graphene.Rect ().init (0, 0, get_width (), get_height ());
            var rounded = Gsk.RoundedRect ();
            rounded.init_from_rect (bounds, RADIUS);
            snapshot.push_rounded_clip (rounded);
            snapshot.append_color (color, bounds);
            snapshot.pop ();
        }
        base.snapshot (snapshot);
    }

    public void set_color_list (NamedColor[]? colors) {
        swatches.set_color_list (colors ?? ColorPicker.base_colors (true));
    }

    private static bool is_set (Binding binding, Value from, ref Value to) {
        to.set_boolean (from.get_string () != "");
        return true;
    }

    private void update_style () {
        if (color.alpha == 0)
            add_css_class ("transparent-simple-color-picker");
        else
            remove_css_class ("transparent-simple-color-picker");
        if (Colors.is_light_color_rgba (color))
            add_css_class ("dark");
        else
            remove_css_class ("dark");
        queue_draw ();
    }
}
