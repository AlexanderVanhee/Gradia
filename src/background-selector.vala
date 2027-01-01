[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/background_selector.ui")]
public class Gd.BackgroundSelector : Adw.Bin {
    private const string[] MODES = { "none", "solid", "gradient", "image" };
    private const int COLOR_COLUMNS = 8;
    private const int TILE_COLUMNS = 6;
    private const int TILE_HEIGHT = 34;
    private const int THUMBNAIL_SIZE = 256;

    [GtkChild] private unowned Gtk.Button none_button;
    [GtkChild] private unowned Gtk.Grid color_grid;
    [GtkChild] private unowned Gtk.Grid gradient_grid;
    [GtkChild] private unowned Gtk.Grid image_grid;

    public SolidBackground solid { get; private set; }
    public GradientBackground gradient { get; private set; }
    public ImageBackground image { get; private set; }

    private ColorSwatchButton[] swatches = {};
    private ColorSwatchButton custom_swatch;
    private Gtk.Button[] gradient_tiles = {};
    private Gradient[] shown_gradients = {};
    private Gtk.Button[] image_tiles = {};
    private string[] shown_images = {};
    private Gtk.Button add_image_button;

    private string _current_mode = "";
    public string current_mode {
        get { return _current_mode; }
        set {
            if (!(value in MODES) || value == _current_mode)
                return;
            _current_mode = value;
            Settings.get_default ().background_mode = value;
            update_current_background ();
            update_selection ();
        }
    }

    public Background? current_background { get; private set; }

    construct {
        var settings = Settings.get_default ();
        solid = SolidBackground.from_json (settings.solid_state);
        gradient = GradientBackground.from_json (settings.gradient_state);
        image = new ImageBackground ();

        add_colors ();
        add_gradients ();
        add_images ();
        setup_image_sources ();

        solid.changed.connect (() => {
            settings.solid_state = solid.to_json ();
            update_selection ();
        });
        gradient.changed.connect (() => {
            settings.gradient_state = gradient.to_json ();
            update_selection ();
        });
        image.changed.connect (() => {
            update_current_background ();
            update_selection ();
        });

        current_mode = settings.background_mode in MODES ? settings.background_mode : "gradient";
    }

    private void add_colors () {
        string[,] colors = {
            { "#e01b24", _("Red") },
            { "#ff7800", _("Orange") },
            { "#f6d32d", _("Yellow") },
            { "#33d17a", _("Green") },
            { "#3584e4", _("Blue") },
            { "#9141ac", _("Purple") },
            { "#000000", _("Black") },
            { "#ffadad", _("Pastel Red") },
            { "#ffd6a5", _("Pastel Orange") },
            { "#fdffb6", _("Pastel Yellow") },
            { "#caffbf", _("Pastel Green") },
            { "#a0c4ff", _("Pastel Blue") },
            { "#d9b8f0", _("Pastel Purple") },
            { "#ffffff", _("White") },
            { "#00000000", _("Transparent") }
        };

        for (var i = 0; i < colors.length[0]; i++) {
            var color = Colors.hex_to_rgba (colors[i, 0]);
            var swatch = new ColorSwatchButton (color, colors[i, 1]);
            swatch.clicked.connect (() => choose_color (color));
            var cell = i < COLOR_COLUMNS - 1 ? i : i + 1;
            color_grid.attach (swatch, cell % COLOR_COLUMNS, cell / COLOR_COLUMNS);
            swatches += swatch;
        }

        custom_swatch = new ColorSwatchButton (null, _("More Colors…"));
        custom_swatch.clicked.connect (() => pick_custom_color.begin ());
        color_grid.attach (custom_swatch, COLOR_COLUMNS - 1, 0);
    }

    private void add_gradients () {
        for (var child = gradient_grid.get_first_child (); child != null; child = gradient_grid.get_first_child ())
            gradient_grid.remove (child);
        gradient_tiles = {};
        shown_gradients = {};

        var presets = AppConstants.predefined_gradients ();
        Gradient[] all = {};
        foreach (var json in Settings.get_default ().custom_gradients)
            all += Gradient.from_json (json);
        foreach (var preset in presets)
            all += preset;

        for (var i = 0; i < presets.length; i++) {
            var chosen = all[i];
            var view = new GradientView () { gradient = chosen };
            var tile = create_tile (view, chosen.name ?? _("Custom Gradient"));
            tile.clicked.connect (() => {
                if (tile.has_css_class ("selected"))
                    open_gradient_dialog (chosen, true);
                else
                    choose_gradient (chosen);
            });
            add_tile (gradient_grid, tile, i);
            gradient_tiles += tile;
            shown_gradients += chosen;
        }

        var add = new Gtk.Button.from_icon_name ("list-add-symbolic") { tooltip_text = _("New Gradient") };
        add.clicked.connect (() => open_gradient_dialog (gradient.gradient, false));
        add_tile (gradient_grid, add, gradient_tiles.length);
    }

    private void open_gradient_dialog (Gradient source, bool editing) {
        var original = source.to_json ();
        var dialog = new GradientDialog (source.copy (), editing);
        dialog.applied.connect ((result) => {
            remember_gradient (result, editing ? original : null);
            choose_gradient (result);
        });
        dialog.present (this);
    }

    private void remember_gradient (Gradient result, string? replaced) {
        var json = result.to_json ();
        foreach (var preset in AppConstants.predefined_gradients ())
            if (preset.to_json () == json)
                return;

        string[] customs = { json };
        var limit = AppConstants.predefined_gradients ().length;
        foreach (var custom in Settings.get_default ().custom_gradients)
            if (custom != json && custom != replaced && customs.length < limit)
                customs += custom;
        Settings.get_default ().custom_gradients = customs;
        add_gradients ();
    }

    private void add_images () {
        for (var child = image_grid.get_first_child (); child != null; child = image_grid.get_first_child ())
            image_grid.remove (child);
        image_tiles = {};
        shown_images = {};

        string[] all = {};
        foreach (var path in Settings.get_default ().custom_images)
            if (FileUtils.test (path, FileTest.EXISTS))
                all += path;
        foreach (var path in AppConstants.PRESET_IMAGES)
            all += path;

        for (var i = 0; i < AppConstants.PRESET_IMAGES.length; i++) {
            var chosen = all[i];
            var picture = new Gtk.Picture () { content_fit = Gtk.ContentFit.COVER };
            var tile = create_tile (picture, image_label (chosen));
            tile.clicked.connect (() => select_image.begin (chosen));
            add_tile (image_grid, tile, i);
            image_tiles += tile;
            shown_images += chosen;
            load_thumbnail.begin (chosen, picture);
        }

        add_image_button = new Gtk.Button.from_icon_name ("list-add-symbolic") { tooltip_text = _("Select Image") };
        add_image_button.clicked.connect (() => open_dialog.begin ());
        add_tile (image_grid, add_image_button, image_tiles.length);
    }

    private void setup_image_sources () {
        var drop = new Gtk.DropTarget (Type.INVALID, Gdk.DragAction.COPY);
        drop.set_gtypes ({ typeof (Gdk.Texture), typeof (File) });
        drop.enter.connect (() => {
            add_image_button.add_css_class ("suggested-action");
            return Gdk.DragAction.COPY;
        });
        drop.leave.connect (() => add_image_button.remove_css_class ("suggested-action"));
        drop.drop.connect ((value) => {
            if (value.holds (typeof (Gdk.Texture))) {
                add_image_texture.begin ((Gdk.Texture) value.get_object ());
                return true;
            }
            var path = ((File) value.get_object ()).get_path ();
            if (path == null)
                return false;
            add_image_file.begin (path);
            return true;
        });
        image_grid.add_controller (drop);
    }

    private static string custom_thumbnail_path (string path) {
        return Path.build_filename (Path.get_dirname (path), ".thumbnail.png");
    }

    private static string stored_image_path (string id, string name) {
        return Path.build_filename (Environment.get_user_data_dir (), "gradia", "backgrounds", id, name);
    }

    private async void add_image_file (string source) {
        var request = image.next_request ();
        try {
            var bytes = yield File.new_for_path (source).load_bytes_async (null, null);
            var path = stored_image_path (Checksum.compute_for_bytes (ChecksumType.SHA1, bytes), Path.get_basename (source));
            DirUtils.create_with_parents (Path.get_dirname (path), 0755);
            yield File.new_for_path (path).replace_contents_bytes_async (bytes, null, false, FileCreateFlags.NONE, null, null);
            var texture = yield ImageBackground.read (path);
            show_image (request, path, texture);
            yield remember_image (path, texture);
        } catch (Error e) {
            warning ("Error adding image: %s", e.message);
        }
    }

    private async void add_image_texture (Gdk.Texture texture) {
        var request = image.next_request ();
        var application = GLib.Application.get_default ();
        application.hold ();
        try {
            var path = stored_image_path (Uuid.string_random (), "Dropped Image.png");
            var uploaded = yield ImageBackground.upload (texture);
            show_image (request, path, uploaded);
            var png = yield ImageIO.encode_async (texture);
            DirUtils.create_with_parents (Path.get_dirname (path), 0755);
            FileUtils.set_data (path, png.get_data ());
            yield remember_image (path, uploaded);
        } catch (Error e) {
            warning ("Error saving dropped image: %s", e.message);
        }
        application.release ();
    }

    private async void remember_image (string path, Gdk.Texture texture) throws Error {
        var document = new Document ();
        document.set_size (texture.width, texture.height);
        document.background = new ImageBackground.from_texture (texture);
        var scale = double.min (1, (double) THUMBNAIL_SIZE / int.max (texture.width, texture.height));
        ImageIO.save_png (yield Renderer.get_default ().render_pixels (document, scale), custom_thumbnail_path (path));

        string[] customs = { path };
        foreach (var custom in Settings.get_default ().custom_images) {
            if (custom == path)
                continue;
            if (customs.length < AppConstants.PRESET_IMAGES.length)
                customs += custom;
            else
                forget_image (custom);
        }
        Settings.get_default ().custom_images = customs;
        add_images ();
        update_selection ();
    }

    private static void forget_image (string path) {
        FileUtils.remove (path);
        FileUtils.remove (custom_thumbnail_path (path));
        DirUtils.remove (Path.get_dirname (path));
    }

    private static Gtk.Button create_tile (Gtk.Widget content, string label) {
        var tile = new Gtk.Button () { child = content, tooltip_text = label, overflow = Gtk.Overflow.HIDDEN };
        tile.add_css_class ("preset-button");
        tile.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        return tile;
    }

    private static void add_tile (Gtk.Grid grid, Gtk.Button tile, int index) {
        tile.height_request = TILE_HEIGHT;
        grid.attach (tile, index % TILE_COLUMNS, index / TILE_COLUMNS);
    }

    private static string image_label (string path) {
        var name = Path.get_basename (path);
        var dot = name.last_index_of_char ('.');
        if (dot > 0)
            name = name.substring (0, dot);
        name = name.replace ("-", " ");
        var first = name.get_char ();
        return first.toupper ().to_string () + name.substring (first.to_utf8 (null));
    }

    private async void load_thumbnail (string path, Gtk.Picture picture) {
        var size = TILE_HEIGHT * 2 * picture.scale_factor;
        var thumbnail = path.has_prefix (Config.ROOT_PATH)
            ? File.new_for_uri ("resource://" + path.replace ("/images/", "/images/thumbnails/"))
            : File.new_for_path (custom_thumbnail_path (path));
        try {
            picture.paintable = yield ImageIO.load_async (thumbnail, size, size, picture);
        } catch (Error e) {
            warning ("Error loading image thumbnail %s: %s", path, e.message);
        }
    }

    [GtkCallback]
    private void on_none_clicked () {
        image.next_request ();
        current_mode = "none";
    }

    private void choose_color (Gdk.RGBA color) {
        image.next_request ();
        solid.color = Colors.rgba_to_hex_rgb (color);
        solid.alpha = color.alpha;
        current_mode = "solid";
        solid.changed ();
    }

    private async void pick_custom_color () {
        var chosen = yield ColorPicker.choose_color (this, Colors.hex_to_rgba (solid.color, solid.alpha), true);
        if (chosen != null)
            choose_color (chosen);
    }

    private void choose_gradient (Gradient chosen) {
        image.next_request ();
        current_mode = "gradient";
        gradient.gradient = chosen.copy ();
        gradient.changed ();
    }

    private async void open_dialog () {
        try {
            var file = yield ImportManager.choose_image (get_root () as Gtk.Window, _("Select an Image"));
            var path = file.get_path ();
            if (path != null)
                yield add_image_file (path);
        } catch (Error e) {
            debug ("FileDialog cancelled or failed: %s", e.message);
        }
    }

    private async void select_image (string path) {
        var request = image.next_request ();
        try {
            show_image (request, path, yield ImageBackground.read (path));
        } catch (Error e) {
            warning ("Error loading image: %s", e.message);
        }
    }

    private void show_image (uint request, string path, Gdk.Texture texture) {
        if (image.show (request, path, texture))
            current_mode = "image";
    }

    private void update_current_background () {
        switch (current_mode) {
        case "solid":
            current_background = solid;
            break;
        case "gradient":
            current_background = gradient;
            break;
        case "image":
            image.ensure_loaded ();
            if (image.texture != null)
                current_background = image;
            break;
        default:
            current_background = null;
            break;
        }
    }

    private static void mark (Gtk.Widget widget, bool selected) {
        if (selected)
            widget.add_css_class ("selected");
        else
            widget.remove_css_class ("selected");
    }

    private void update_selection () {
        mark (none_button, current_mode == "none");

        var color = Colors.hex_to_rgba (solid.color, solid.alpha);
        var preset_color = false;
        foreach (var swatch in swatches) {
            var match = current_mode == "solid" && ColorPicker.colors_match (swatch.color, color);
            swatch.selected = match;
            preset_color = preset_color || match;
        }
        custom_swatch.selected = current_mode == "solid" && !preset_color;

        var state = gradient.gradient.to_json ();
        for (var i = 0; i < gradient_tiles.length; i++)
            mark (gradient_tiles[i], current_mode == "gradient" && shown_gradients[i].to_json () == state);
        for (var i = 0; i < image_tiles.length; i++)
            mark (image_tiles[i], current_mode == "image" && image.file_path == shown_images[i]);
    }
}
