[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/welcome_page.ui")]
public class Gd.WelcomePage : Adw.BreakpointBin {
    [GtkChild] public unowned RecentPicker recent_picker;
    [GtkChild] private unowned Gtk.Revealer drop_revealer;

    construct {
        recent_picker.image_activated.connect ((path) => {
            activate_action_variant ("win.open-path", new Variant.string (path));
        });

        var drop = ImportManager.create_drop_target (this);
        drop.notify["current-drop"].connect (() => drop_revealer.reveal_child = drop.current_drop != null);
        add_controller (drop);
        add_css_class ("drop-area");
    }

}

public class Gd.ShadowedImageCard : Gtk.Widget {
    private const Gsk.Shadow[] SHADOWS = {
        { { 0, 0, 0, 0.16f }, 0, 0, 8 },
        { { 0, 0, 0, 0.24f }, 0, 0, 16 },
        { { 0, 0, 0, 0.32f }, 0, 0, 24 },
    };
    private Gdk.Texture? texture;
    private float radius;
    private float padding;
    private File file;
    private int load_width;
    private int load_height;
    private bool loading;

    public ShadowedImageCard (string path, int width, int height, int scale_factor) {
        radius = width < 200 ? 2 : 4;
        padding = width >= 400 ? 28 : 10;
        file = File.new_for_path (path);
        load_width = width * scale_factor;
        load_height = height * scale_factor;
    }

    public override void realize () {
        base.realize ();
        if (!loading) {
            loading = true;
            load.begin ();
        }
    }

    private async void load () {
        try {
            texture = yield ImageIO.load_async (file, load_width, load_height, this);
            queue_draw ();
        } catch (Error e) {
            warning ("Failed to load image %s: %s", file.get_path (), e.message);
        }
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        if (texture == null)
            return;

        var available_w = get_width () - padding * 2;
        var available_h = get_height () - padding * 2;
        var scale = float.min (available_w / texture.width, available_h / texture.height);
        var w = texture.width * scale;
        var h = texture.height * scale;
        var rect = Graphene.Rect ().init (padding + (available_w - w) / 2, padding + (available_h - h) / 2, w, h);
        var rounded = Gsk.RoundedRect ();
        rounded.init_from_rect (rect, radius);

        snapshot.push_shadow (SHADOWS);
        snapshot.push_rounded_clip (rounded);
        snapshot.append_texture (texture, rect);
        snapshot.pop ();
        snapshot.pop ();
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/recent_picker.ui")]
public class Gd.RecentPicker : Adw.Bin {
    private const int MAX_RESULTS = 6;
    private const string ATTRIBUTES = FileAttribute.STANDARD_NAME + "," + FileAttribute.STANDARD_TYPE + "," + FileAttribute.TIME_MODIFIED;

    private static string[]? folder_names = null;
    private static bool styled = false;

    [GtkChild] private unowned Gtk.FlowBox item_grid;
    [GtkChild] private unowned Gtk.Box error_overlay;

    public bool compact { get; set; default = false; }
    public bool large { get; set; default = false; }
    public string folder { get; set; default = ""; }

    public signal void image_activated (string path);

    private Adw.Bin[] cards = new Adw.Bin[MAX_RESULTS];
    private string[] recent_files = {};
    private Cancellable? loading = null;

    construct {
        install_gradients ();
        for (var i = 0; i < MAX_RESULTS; i++) {
            cards[i] = new Adw.Bin ();
            cards[i].add_css_class ("card");
            cards[i].add_css_class ("recent-button");
            cards[i].add_css_class ("recent-gradient-%d".printf (i));
            item_grid.append (cards[i]);
        }
        item_grid.child_activated.connect ((child) => {
            var index = child.get_index ();
            if (index < recent_files.length)
                image_activated (recent_files[index]);
        });
        Settings.get_default ().bind ("screenshot-folder", this, "folder", SettingsBindFlags.GET);
        notify["compact"].connect (refresh);
        notify["large"].connect (refresh);
        notify["folder"].connect (refresh);
        refresh ();
    }

    private static void install_gradients () {
        if (styled)
            return;
        styled = true;
        var gradients = AppConstants.predefined_gradients ();
        var css = new StringBuilder ();
        for (var i = 0; i < MAX_RESULTS; i++)
            css.append_printf (".recent-button.recent-gradient-%d { background-image: %s; }\n", i, gradients[i % gradients.length].to_css ());
        var provider = new Gtk.CssProvider ();
        provider.load_from_string (css.str);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
    }

    private void refresh () {
        loading?.cancel ();
        loading = new Cancellable ();
        load.begin (loading);
    }

    private async void load (Cancellable cancellable) {
        string[]? files = null;
        try {
            var dir = screenshots_directory ();
            if (dir != null)
                files = yield list_recent (dir, cancellable);
        } catch (IOError.CANCELLED e) {
            return;
        } catch (Error e) {
            warning ("Failed to list screenshots: %s", e.message);
        }
        show_files (files);
    }

    private File? screenshots_directory () {
        if (folder != "")
            return FileUtils.test (folder, FileTest.IS_DIR) ? File.new_for_path (folder) : null;
        var pictures = Environment.get_user_special_dir (UserDirectory.PICTURES);
        if (pictures == null)
            return null;

        File? newest = null;
        uint64 newest_time = 0;
        foreach (var name in screenshot_folder_names ()) {
            var dir = File.new_build_filename (pictures, name);
            try {
                var info = dir.query_info (ATTRIBUTES, FileQueryInfoFlags.NONE);
                var time = info.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
                if (info.get_file_type () == FileType.DIRECTORY && (newest == null || time > newest_time)) {
                    newest = dir;
                    newest_time = time;
                }
            } catch (Error e) {
            }
        }
        return newest;
    }

    private static unowned string[] screenshot_folder_names () {
        if (folder_names == null) {
            try {
                var bytes = resources_lookup_data (Config.ROOT_PATH + "/screenshot-folders.txt", ResourceLookupFlags.NONE);
                folder_names = ((string) bytes.get_data ()).strip ().split ("\n");
            } catch (Error e) {
                folder_names = { "Screenshots" };
            }
        }
        return folder_names;
    }

    private static async string[] list_recent (File dir, Cancellable cancellable) throws Error {
        var images = new Gee.ArrayList<FileInfo> ();
        var enumerator = yield dir.enumerate_children_async (ATTRIBUTES, FileQueryInfoFlags.NONE, Priority.DEFAULT, cancellable);
        List<FileInfo> batch;
        while ((batch = yield enumerator.next_files_async (64, Priority.DEFAULT, cancellable)) != null) {
            foreach (var info in batch) {
                if (info.get_file_type () == FileType.REGULAR && ImageIO.is_supported (info.get_name ()))
                    images.add (info);
            }
        }
        images.sort ((a, b) => {
            var ta = a.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
            var tb = b.get_attribute_uint64 (FileAttribute.TIME_MODIFIED);
            return ta < tb ? 1 : ta > tb ? -1 : 0;
        });

        string[] paths = {};
        for (var i = 0; i < images.size && i < MAX_RESULTS; i++)
            paths += dir.get_child (images[i].get_name ()).get_path ();
        return paths;
    }

    private void show_files (string[]? files) {
        error_overlay.visible = files == null;
        item_grid.opacity = files == null ? 0.25 : 1;
        recent_files = files ?? new string[0];

        var width = compact ? 150 : large ? 400 : 260;
        var height = compact ? 120 : large ? 250 : 160;
        for (var i = 0; i < MAX_RESULTS; i++) {
            var card = cards[i];
            var has_file = i < recent_files.length;
            card.set_size_request (width, height);
            card.sensitive = has_file;
            card.tooltip_text = has_file ? Path.get_basename (recent_files[i]) : null;
            card.child = has_file ? (Gtk.Widget) new ShadowedImageCard (recent_files[i], width, height, get_scale_factor ())
                                  : new Gtk.Image.from_icon_name ("image-missing-symbolic");
            if (has_file)
                card.get_parent ()?.update_property (Gtk.AccessibleProperty.LABEL, card.tooltip_text, -1);
        }
    }
}
