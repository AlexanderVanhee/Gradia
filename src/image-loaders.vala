public class Gd.ImportManager : Object {
    private const uint SPINNER_DELAY = 150;

    private weak MainWindow window;
    private Xdp.Portal? portal = null;
    private Gee.ArrayList<string> screenshot_uris = new Gee.ArrayList<string> ();

    public ImportManager (MainWindow window) {
        this.window = window;
    }

    public void open (File file, ImageOrigin origin = ImageOrigin.FILE) {
        display.begin (file, null, origin);
    }

    public void open_texture (Gdk.Texture texture, ImageOrigin origin, string name = "") {
        display.begin (null, texture, origin, name);
    }

    private async void display (File? file, Gdk.Texture? texture, ImageOrigin origin, string name = "") {
        window.loading = true;
        uint spinner = 0;
        spinner = Timeout.add (SPINNER_DELAY, () => {
            spinner = 0;
            window.show_loading_state ();
            return Source.REMOVE;
        });
        try {
            LoadedImage image;
            if (texture != null)
                image = yield LoadedImage.from_texture (texture, origin, name);
            else if (file.has_uri_scheme ("http") || file.has_uri_scheme ("https"))
                image = yield LoadedImage.from_texture (yield download (file), origin, file.get_basename ());
            else
                image = yield LoadedImage.load (file, origin);
            window.set_image (image, origin == ImageOrigin.SCREENSHOT);
            if (origin == ImageOrigin.GENERATED)
                window.show_notification (_("Source snippet Generated!"));
        } catch (Error e) {
            warning ("Error loading image: %s", e.message);
            window.cancel_loading_state ();
            window.show_error (_("Failed to load image"), e.message);
        } finally {
            window.loading = false;
            if (spinner != 0)
                Source.remove (spinner);
        }
    }

    private static async Gdk.Texture download (File file) throws Error {
        var message = new Soup.Message ("GET", file.get_uri ());
        var bytes = yield new Soup.Session ().send_and_read_async (message, Priority.DEFAULT, null);
        if (message.status_code != Soup.Status.OK)
            throw new IOError.FAILED ("HTTP %u", message.status_code);
        return yield ImageIO.load_bytes_async (bytes);
    }

    private async File? choose_image (string title) throws Error {
        var filter = new Gtk.FileFilter () { name = _("Image Files") };
        foreach (var mime in ImageIO.supported_mime_types ())
            filter.add_mime_type (mime);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        return yield new Gtk.FileDialog () { title = title, filters = filters }.open (window, null);
    }

    public async void open_file_dialog () {
        try {
            open (yield choose_image (_("Open Image")));
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED))
                warning ("Error opening file: %s", e.message);
        }
    }

    public async void add_image_dialog () {
        try {
            yield window.drawing_overlay.add_picture (yield ImageIO.load_async (yield choose_image (_("Add Image"))));
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED))
                window.show_error (_("Failed to add image"), e.message);
        }
    }

    public static Gtk.DropTarget create_drop_target (Gtk.Widget widget) {
        var target = new Gtk.DropTarget (Type.INVALID, Gdk.DragAction.COPY) { preload = true };
        target.set_gtypes ({ typeof (Gdk.Texture), typeof (File) });
        target.drop.connect ((value, x, y) => {
            var window = (MainWindow) widget.get_root ();
            Graphene.Point point;
            Graphene.Point? at = null;
            if (widget.compute_point (window.drawing_overlay, { (float) x, (float) y }, out point))
                at = point;
            return window.import_manager.drop (value, at);
        });
        return target;
    }

    private bool drop (Value value, Graphene.Point? at) {
        var texture = value.holds (typeof (Gdk.Texture)) ? (Gdk.Texture) value.get_object () : null;
        var file = value.holds (typeof (File)) ? (File) value.get_object () : null;
        if (!window.drawing_overlay.has_canvas) {
            if (texture != null)
                open_texture (texture, ImageOrigin.FILE, _("Dropped Image"));
            else
                open (file);
            return true;
        }
        add_dropped_picture.begin (texture, file, at);
        return true;
    }

    private async void add_dropped_picture (Gdk.Texture? texture, File? file, Graphene.Point? at) {
        try {
            var picture = texture;
            if (picture == null)
                picture = yield ImageIO.load_async (file);
            yield window.drawing_overlay.add_picture (picture, at);
        } catch (Error e) {
            warning ("Failed to add dropped image: %s", e.message);
            window.show_error (_("Failed to add image"), e.message);
        }
    }

    public async void load_from_clipboard () {
        var clipboard = Gdk.Display.get_default ().get_clipboard ();
        try {
            var texture = yield ImageIO.read_clipboard (clipboard);
            if (texture != null) {
                open_texture (texture, ImageOrigin.CLIPBOARD);
                return;
            }
            var value = yield clipboard.read_value_async (typeof (Gdk.FileList), Priority.DEFAULT, null);
            var files = ((Gdk.FileList) value.get_boxed ()).get_files ();
            if (files != null)
                open (files.data);
        } catch (Error e) {
            info ("Error reading clipboard: %s", e.message);
        }
    }

    public void take_screenshot () {
        window.opacity = 0.01;
        Timeout.add (50, () => {
            window.hide ();
            do_take_screenshot.begin ();
            return Source.REMOVE;
        });
    }

    private async void do_take_screenshot () {
        try {
            portal = portal ?? new Xdp.Portal.initable_new ();
            open_screenshot (File.new_for_uri (yield portal.take_screenshot (null, Xdp.ScreenshotFlags.INTERACTIVE, null)));
        } catch (IOError.CANCELLED e) {
            window.show_notification (_("Screenshot cancelled"));
        } catch (Error e) {
            warning ("Screenshot error: %s", e.message);
            window.show_error (_("Failed to take screenshot"), e.message);
        }
        window.wait_for_image ();
        window.opacity = 1;
        window.present ();
    }

    public void open_screenshot (File file) {
        screenshot_uris.add (file.get_uri ());
        update_delete_action_state ();
        open (file, ImageOrigin.SCREENSHOT);
    }

    private void update_delete_action_state () {
        var action = window.lookup_action ("delete-screenshots") as SimpleAction;
        action?.set_enabled (!screenshot_uris.is_empty);
    }

    public string[] get_screenshot_uris () {
        return screenshot_uris.to_array ();
    }

    public void delete_screenshots () {
        foreach (var uri in screenshot_uris) {
            try {
                File.new_for_uri (uri).trash ();
            } catch (Error e) {
                warning ("Failed to trash screenshot %s: %s", uri, e.message);
            }
        }
        screenshot_uris.clear ();
        update_delete_action_state ();
    }
}
