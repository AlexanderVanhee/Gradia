[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/aspect_ratio_selector.ui")]
public class Gd.AspectRatioSelector : Adw.ActionRow {
    private const int MIN_SIDE = 16;
    private const int MAX_SIDE = 16384;

    private const string[,] RATIOS = {
        { "1", "1" },
        { "16", "9" },
        { "4", "3" },
        { "3", "2" },
        { "5", "4" },
        { "21", "9" },
        { "1.618", "1" }
    };

    private const string[,] SOCIAL = {
        { N_("Portrait post"), "1080", "1350" },
        { N_("Square post"), "1080", "1080" },
        { N_("Landscape post"), "1600", "900" },
        { N_("Story"), "1080", "1920" },
        { N_("Link preview"), "1200", "630" },
        { N_("Tall post"), "1000", "1500" }
    };

    private class Shape : Gtk.Widget {
        public double angle { get; set; }
        private int w;
        private int h;
        private Adw.TimedAnimation rotation;

        public Shape (int size) {
            width_request = height_request = size;
            rotation = new Adw.TimedAnimation (this, 0, 0, 250, new Adw.PropertyAnimationTarget (this, "angle"));
            notify["angle"].connect (queue_draw);
        }

        public void resize (double width, double height) {
            var scale = width_request / double.max (width, height);
            var new_w = (int) Math.round (width * scale);
            var new_h = (int) Math.round (height * scale);
            if (new_w != new_h && new_w == h && new_h == w) {
                rotation.value_from = new_h > new_w ? -90 : 90;
                rotation.play ();
            }
            w = new_w;
            h = new_h;
            queue_draw ();
        }

        public override void snapshot (Gtk.Snapshot snapshot) {
            Gsk.RoundedRect outline = {};
            outline.init_from_rect ({ { -(w / 2), -(h / 2) }, { w, h } }, 3);
            var color = get_color ();
            snapshot.translate ({ get_width () / 2, get_height () / 2 });
            snapshot.rotate ((float) angle);
            snapshot.append_border (outline, { 2, 2, 2, 2 }, { color, color, color, color });
        }
    }

    private class Tile : Gtk.ToggleButton {
        public string value = "";
        public string title = "";
        private Shape shape;
        private Gtk.Label title_label;

        public Tile (int shape_size, int height, string? subtitle = null) {
            height_request = height;
            add_css_class ("flat");

            shape = new Shape (shape_size);
            title_label = new Gtk.Label ("") { ellipsize = Pango.EllipsizeMode.END };
            title_label.add_css_class ("caption-heading");

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) { valign = Gtk.Align.CENTER };
            box.append (shape);
            box.append (title_label);
            if (subtitle != null)
                box.append (new Gtk.Label (subtitle) { css_classes = { "caption", "dim-label", "numeric" } });
            child = box;
        }

        public void update (string title, string value, string width, string height) {
            this.title = title;
            this.value = value;
            title_label.label = title;
            shape.resize (double.parse (width), double.parse (height));
        }
    }

    [GtkChild] private unowned Gtk.Label value_label;
    [GtkChild] private unowned Gtk.Image arrow;
    [GtkChild] private unowned Gtk.Popover popover;
    [GtkChild] private unowned Adw.ToggleGroup tabs;
    [GtkChild] private unowned Adw.ToggleGroup orientation_group;
    [GtkChild] private unowned Gtk.Grid ratio_grid;
    [GtkChild] private unowned Gtk.Grid social_grid;
    [GtkChild] private unowned Gtk.Entry width_entry;
    [GtkChild] private unowned Gtk.Entry height_entry;
    [GtkChild] private unowned Gtk.Button apply_button;

    private string current_ratio = "";
    private Tile[] tiles = {};
    private Tile[] ratio_tiles = {};

    public signal void ratio_changed (string ratio);

    construct {
        popover.set_parent (this);

        var auto_tile = add_tile (ratio_grid, 4, 0, new Tile (28, 68));
        auto_tile.update (_("Auto"), "", "3", "2");
        auto_tile.tooltip_text = _("Follows the image");

        for (var i = 0; i < RATIOS.length[0]; i++)
            ratio_tiles += add_tile (ratio_grid, 4, i + 1, new Tile (28, 68));
        update_ratio_tiles ();

        for (var i = 0; i < SOCIAL.length[0]; i++) {
            var width = SOCIAL[i, 1];
            var height = SOCIAL[i, 2];
            var tile = add_tile (social_grid, 2, i, new Tile (34, 90, "%s × %s".printf (width, height)));
            tile.update (_(SOCIAL[i, 0]), "%sx%s".printf (width, height), width, height);
        }

        sync ();
    }

    public override void dispose () {
        popover.unparent ();
        dispose_template (typeof (AspectRatioSelector));
        base.dispose ();
    }

    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        popover.present ();
    }

    public void set_ratio (string ratio) {
        current_ratio = ratio;
        sync ();
    }

    private Tile add_tile (Gtk.Grid grid, int columns, int position, Tile tile) {
        tile.clicked.connect (() => select (tile.value));
        grid.attach (tile, position % columns, position / columns);
        tiles += tile;
        return tile;
    }

    private void select (string ratio) {
        set_ratio (ratio);
        ratio_changed (ratio);
    }

    private void sync () {
        var label = current_ratio.replace ("x", " × ");
        foreach (var tile in tiles) {
            tile.active = tile.value == current_ratio;
            if (tile.active)
                label = tile.title;
        }
        value_label.label = label;
    }

    private void update_ratio_tiles () {
        var portrait = orientation_group.active_name == "portrait";
        for (var i = 0; i < ratio_tiles.length; i++) {
            var width = RATIOS[i, portrait ? 1 : 0];
            var height = RATIOS[i, portrait ? 0 : 1];
            var value = "%s:%s".printf (width, height);
            ratio_tiles[i].update (value, value, width, height);
        }
    }

    [GtkCallback]
    private void on_activated () {
        int width, height;
        var page = "ratios";
        if (AspectRatio.parse_resolution (current_ratio, out width, out height)) {
            width_entry.text = width.to_string ();
            height_entry.text = height.to_string ();
            page = "custom";
            foreach (var tile in tiles)
                if (tile.value == current_ratio)
                    page = "social";
        } else {
            var ratio = AspectRatio.parse (current_ratio);
            if (ratio > 0 && ratio != 1)
                orientation_group.active_name = ratio < 1 ? "portrait" : "landscape";
        }
        tabs.active_name = page;

        Graphene.Rect bounds;
        if (arrow.compute_bounds (this, out bounds))
            popover.pointing_to = { (int) bounds.origin.x, (int) bounds.origin.y,
                                    (int) bounds.size.width, (int) bounds.size.height };
        popover.popup ();
    }

    [GtkCallback]
    private void on_orientation_changed () {
        var selected = -1;
        for (var i = 0; i < ratio_tiles.length; i++)
            if (ratio_tiles[i].value == current_ratio)
                selected = i;
        update_ratio_tiles ();
        if (selected >= 0)
            select (ratio_tiles[selected].value);
        else
            sync ();
    }

    private static bool parse_side (string text, out int side) {
        return int.try_parse (text.strip (), out side) && side >= MIN_SIDE && side <= MAX_SIDE;
    }

    private static void mark_error (Gtk.Entry entry, bool error) {
        if (error)
            entry.add_css_class ("error");
        else
            entry.remove_css_class ("error");
    }

    [GtkCallback]
    private void validate_custom () {
        int width, height;
        var width_valid = parse_side (width_entry.text, out width);
        var height_valid = parse_side (height_entry.text, out height);
        var out_of_bounds = width_valid && height_valid && !AspectRatio.check_bounds ((double) width / height);
        mark_error (width_entry, out_of_bounds || (!width_valid && width_entry.text != ""));
        mark_error (height_entry, out_of_bounds || (!height_valid && height_entry.text != ""));
        apply_button.sensitive = width_valid && height_valid && !out_of_bounds;
    }

    [GtkCallback]
    private void apply_custom () {
        if (apply_button.sensitive)
            select ("%dx%d".printf (int.parse (width_entry.text), int.parse (height_entry.text)));
    }
}
