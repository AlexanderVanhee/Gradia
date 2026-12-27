public class Gd.CaptureSession : Object {
    private const uint HIDE_DELAY = 100;

    private static bool active = false;

    public File file { get; construct; }
    public Gdk.Texture screenshot { get; construct; }
    public Gtk.Window anchor { get; private set; }
    public CaptureWindow? selected { get; private set; }
    public ToolOptionsManager tool_manager { get; default = new ToolOptionsManager (); }
    public bool busy { get; set; default = false; }

    private GenericArray<CaptureWindow> windows = new GenericArray<CaptureWindow> ();
    private Gdk.Rectangle bounds;

    public static async void open (App app, string path) {
        var file = File.new_for_path (path);
        if (active) {
            delete_file (file);
            return;
        }
        active = true;
        app.hold ();
        try {
            new CaptureSession (file, yield ImageIO.load_async (file)).present (app);
        } catch (Error e) {
            warning ("Failed to load screenshot: %s", e.message);
            active = false;
        }
        app.release ();
    }

    private CaptureSession (File file, Gdk.Texture screenshot) {
        Object (file: file, screenshot: screenshot);
    }

    private void present (App app) {
        anchor = new Gtk.Window () {
            application = app, decorated = false, title = _("Take a Screenshot"), default_width = 1, default_height = 1
        };
        anchor.add_css_class ("capture");
        anchor.notify["is-active"].connect (() => {
            if (anchor.is_active && !busy)
                (selected ?? windows[0]).present ();
        });

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, state) => windows.length > 0 && (selected ?? windows[0]).on_key (key, code, state));
        ((Gtk.Widget) anchor).add_controller (keys);

        var monitors = Gdk.Display.get_default ().get_monitors ();
        for (var i = 0; i < monitors.get_n_items (); i++) {
            var monitor = (Gdk.Monitor) monitors.get_item (i);
            if (i == 0)
                bounds = monitor.geometry;
            else
                bounds.union (monitor.geometry, out bounds);
            windows.add (new CaptureWindow (app, this, monitor));
        }
        anchor.present ();
        windows.foreach ((window) => window.present ());
    }

    public Gdk.Texture picture_of (Gdk.Monitor monitor) {
        var g = monitor.geometry;
        if (g.equal (bounds))
            return screenshot;
        var sx = (double) screenshot.width / bounds.width;
        var sy = (double) screenshot.height / bounds.height;
        return ImageIO.crop (screenshot, (int) Math.round ((g.x - bounds.x) * sx), (int) Math.round ((g.y - bounds.y) * sy),
                             (int) Math.round (g.width * sx), (int) Math.round (g.height * sy));
    }

    public void select (CaptureWindow window) {
        if (selected == window)
            return;
        selected = window;
        window.load_canvas.begin ();
        windows.foreach ((other) => {
            if (other != window)
                other.clear_selection ();
        });
    }

    public void cancel () {
        if (busy)
            return;
        busy = true;
        delete_file (file);
        dismiss ();
    }

    public static void delete_file (File file) {
        try {
            file.delete ();
        } catch (Error e) {
            warning ("Failed to delete the screenshot: %s", e.message);
        }
    }

    public void dismiss () {
        var fading = windows.length;
        windows.foreach ((window) => window.fade_out.begin (() => {
            if (--fading == 0)
                hide ();
        }));
    }

    private void hide () {
        anchor.minimize ();
        Timeout.add (HIDE_DELAY, () => {
            windows.foreach ((window) => window.destroy ());
            windows.length = 0;
            selected = null;
            anchor.destroy ();
            active = false;
            return Source.REMOVE;
        });
    }
}
