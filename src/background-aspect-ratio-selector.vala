public class Gd.AspectRatioSelector : Adw.ActionRow {
    private string current_ratio = "";
    private Gtk.Label value_label;
    private Gtk.Image dropdown_arrow;
    private Gtk.Popover popover;
    private Gtk.Entry width_input;
    private Gtk.Entry height_input;

    public string aspect_ratio {
        get { return current_ratio; }
        set { set_ratio (value); }
    }

    public signal void ratio_changed (string ratio);

    private const string[,] PRESET_RATIOS = {
        { "Auto", "" },
        { "1:1", "1:1" },
        { "16:9", "16:9" },
        { "4:3", "4:3" },
        { "3:2", "3:2" },
        { "2:3", "2:3" },
        { "3:4", "3:4" },
        { "9:16", "9:16" },
        { "21:9", "21:9" },
        { "1.618:1", "1.618:1" }
    };

    construct {
        title = _("_Aspect Ratio");
        activatable = true;

        var suffix = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        value_label = new Gtk.Label ("Auto");
        suffix.append (value_label);
        dropdown_arrow = new Gtk.Image.from_icon_name ("pan-down-symbolic");
        suffix.append (dropdown_arrow);
        add_suffix (suffix);

        setup_popover ();
        activated.connect (() => popover.popup ());
    }

    public override void dispose () {
        if (popover != null) {
            popover.unparent ();
            popover = null;
        }
        base.dispose ();
    }

    private Gtk.Box labeled_entry (string label, out Gtk.Entry entry) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var caption = new Gtk.Label (label) { halign = Gtk.Align.START };
        caption.add_css_class ("caption");
        entry = new Gtk.Entry () {
            input_purpose = Gtk.InputPurpose.NUMBER,
            max_length = 5,
            width_chars = 7,
            max_width_chars = 5
        };
        box.append (caption);
        box.append (entry);
        return box;
    }

    private void setup_popover () {
        popover = new Gtk.Popover () { has_arrow = true, autohide = true };
        popover.set_parent (dropdown_arrow);

        var main_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
            margin_start = 8, margin_end = 8, margin_top = 8, margin_bottom = 8
        };
        var grid = new Gtk.Grid () { row_spacing = 8, column_spacing = 8, column_homogeneous = true };

        for (var i = 0; i < PRESET_RATIOS.length[0]; i++) {
            var label = PRESET_RATIOS[i, 0];
            var value = PRESET_RATIOS[i, 1];
            var button = new Gtk.Button.with_label (label);
            button.add_css_class ("flat");
            button.set_size_request (80, 36);
            button.clicked.connect (() => {
                current_ratio = value;
                value_label.label = label;
                ratio_changed (value);
                notify_property ("aspect-ratio");
                popover.popdown ();
            });
            grid.attach (button, i % 2, i / 2, 1, 1);
        }
        main_box.append (grid);
        main_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

        var custom_label = new Gtk.Label (_("Custom Resolution")) { halign = Gtk.Align.START };
        custom_label.add_css_class ("heading");
        main_box.append (custom_label);

        var inputs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        inputs.append (labeled_entry (_("Width"), out width_input));
        inputs.append (new Gtk.Label ("×") { valign = Gtk.Align.END, margin_bottom = 8 });
        inputs.append (labeled_entry (_("Height"), out height_input));
        main_box.append (inputs);

        var set_button = new Gtk.Button.with_label (_("Set"));
        set_button.add_css_class ("suggested-action");
        set_button.clicked.connect (on_custom_ratio_set);
        main_box.append (set_button);

        popover.child = main_box;
    }

    private static bool is_digits (string text) {
        if (text == "")
            return false;
        for (var i = 0; i < text.length; i++)
            if (!text[i].isdigit ())
                return false;
        return true;
    }

    private void on_custom_ratio_set () {
        var w = width_input.text.strip ();
        var h = height_input.text.strip ();
        if (!is_digits (w) || !is_digits (h) || int.parse (w) <= 0 || int.parse (h) <= 0)
            return;

        current_ratio = "%dx%d".printf (int.parse (w), int.parse (h));
        value_label.label = current_ratio.replace ("x", "×");
        ratio_changed (current_ratio);
        notify_property ("aspect-ratio");
        popover.popdown ();
    }

    public void set_ratio (string ratio) {
        current_ratio = ratio;
        for (var i = 0; i < PRESET_RATIOS.length[0]; i++) {
            if (PRESET_RATIOS[i, 1] == ratio) {
                value_label.label = PRESET_RATIOS[i, 0];
                notify_property ("aspect-ratio");
                return;
            }
        }
        int w, h;
        if (AspectRatio.parse_resolution (ratio, out w, out h)) {
            value_label.label = ratio.replace ("x", "×");
            width_input.text = w.to_string ();
            height_input.text = h.to_string ();
        } else if (ratio != "") {
            value_label.label = ratio;
        }
        notify_property ("aspect-ratio");
    }
}
