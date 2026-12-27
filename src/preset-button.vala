public abstract class Gd.BasePresetButton : Adw.Bin {
    protected Gtk.Popover preset_popover;
    protected Gtk.FlowBox flowbox;

    construct {
        valign = Gtk.Align.CENTER;

        preset_popover = new Gtk.Popover ();
        var menu_button = new Gtk.MenuButton () { icon_name = "view-grid-symbolic", popover = preset_popover };
        menu_button.add_css_class ("flat");
        child = menu_button;

        var main_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8) {
            margin_top = 8, margin_bottom = 8, margin_start = 8, margin_end = 8
        };
        flowbox = new Gtk.FlowBox () {
            max_children_per_line = 3,
            selection_mode = Gtk.SelectionMode.NONE,
            homogeneous = true,
            row_spacing = 8,
            column_spacing = 8
        };
        flowbox.child_activated.connect ((child) => {
            preset_popover.popdown ();
            on_item_selected (child.get_index ());
        });
        create_preset_buttons ();
        main_box.append (flowbox);
        preset_popover.child = main_box;
    }

    protected abstract void create_preset_buttons ();
    protected abstract void on_item_selected (int index);

    protected Adw.Bin create_bin (int width, int height, string css_class) {
        var bin = new Adw.Bin ();
        bin.set_size_request (width, height);
        bin.add_css_class (css_class);
        bin.add_css_class ("flat");
        return bin;
    }

    protected void append_labeled (Gtk.Widget widget, string label) {
        flowbox.append (widget);
        widget.get_parent ().update_property (Gtk.AccessibleProperty.LABEL, label, -1);
    }
}

public class Gd.GradientPresetButton : BasePresetButton {
    public signal void gradient_selected (Gradient gradient);

    protected override void create_preset_buttons () {
        foreach (var gradient in AppConstants.predefined_gradients ()) {
            var bin = create_bin (80, 80, "preset-button");
            if (gradient.is_mesh) {
                bin.child = new MeshView (gradient) { corner_radius = 10 };
            } else {
                var provider = new Gtk.CssProvider ();
                provider.load_from_string (".preset-button { background-image: %s; }".printf (gradient.to_css ()));
                bin.get_style_context ().add_provider (provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3);
            }
            append_labeled (bin, gradient.name);
        }
    }

    protected override void on_item_selected (int index) {
        var gradients = AppConstants.predefined_gradients ();
        if (index < gradients.length)
            gradient_selected (gradients[index]);
    }
}

public class Gd.ImagePresetButton : BasePresetButton {
    public signal void image_selected (string path);

    private static string image_label (string path) {
        var name = Path.get_basename (path);
        var dot = name.last_index_of_char ('.');
        if (dot > 0)
            name = name.substring (0, dot);
        var words = name.replace ("-", " ").replace ("_", " ").split (" ");
        for (var i = 0; i < words.length; i++)
            if (words[i].length > 0)
                words[i] = words[i].substring (0, 1).up () + words[i].substring (1).down ();
        return string.joinv (" ", words);
    }

    protected override void create_preset_buttons () {
        foreach (var path in AppConstants.PRESET_IMAGES) {
            var bin = create_bin (80, 60, "preset-button");
            var picture = new Gtk.Picture () {
                content_fit = Gtk.ContentFit.COVER,
                halign = Gtk.Align.FILL,
                valign = Gtk.Align.FILL,
                hexpand = true,
                vexpand = true
            };
            bin.child = picture;
            ulong handler = 0;
            handler = preset_popover.map.connect (() => {
                preset_popover.disconnect (handler);
                load_preset.begin (path, bin, picture);
            });
            append_labeled (bin, image_label (path));
        }
    }

    private async void load_preset (string path, Adw.Bin bin, Gtk.Picture picture) {
        Gdk.Texture? texture = null;
        try {
            var size = 80 * picture.scale_factor;
            texture = yield ImageIO.load_async (File.new_for_uri ("resource://" + path), size, size, picture);
        } catch (Error e) {
            warning ("Error loading preset image %s: %s", path, e.message);
        }

        if (texture != null) {
            picture.paintable = texture;
        } else {
            bin.child = new Gtk.Image.from_icon_name ("image-missing-symbolic") {
                pixel_size = 24, halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER
            };
        }
    }

    protected override void on_item_selected (int index) {
        if (index < AppConstants.PRESET_IMAGES.length)
            image_selected (AppConstants.PRESET_IMAGES[index]);
    }
}
