public class Gd.CaptureSession : Object {
    private const uint HIDE_DELAY = 100;
    private const uint CAPTURE_MARGIN = 150;

    private static bool active = false;

    public File? file { get; private set; }
    public Gdk.Texture? screenshot { get; private set; }
    public Gtk.Window anchor { get; private set; }
    public CaptureWindow? selected { get; private set; }
    public ToolOptionsManager tool_manager { get; default = new ToolOptionsManager (); }
    public bool busy { get; set; default = false; }

    private GenericArray<CaptureWindow> windows = new GenericArray<CaptureWindow> ();
    private Gdk.Rectangle bounds;
    private bool dismissed = false;

    public signal void ready ();

    public static async void open (App app, string path) {
        var file = File.new_for_path (path);
        if (active) {
            delete_file (file);
            return;
        }
        active = true;
        app.hold ();
        var session = new CaptureSession ();
        if (yield session.load (file))
            session.present (app);
        else
            active = false;
        app.release ();
    }

    public static void capture (App app, int delay) {
        if (active)
            return;
        active = true;
        app.hold ();
        var session = new CaptureSession ();
        Timeout.add (int.max (delay, 0), () => {
            session.request.begin (app);
            return Source.REMOVE;
        });
    }

    private async void request (App app) {
        var portal = new Xdp.Portal ();
        Timeout.add (CAPTURE_MARGIN, () => {
            if (!dismissed)
                present (app);
            return Source.REMOVE;
        });
        string? path = null;
        try {
            var uri = yield portal.take_screenshot (null, Xdp.ScreenshotFlags.NONE, null);
            path = uri != null ? File.new_for_uri (uri).get_path () : null;
        } catch (Error e) {
            warning ("Screenshot failed: %s", e.message);
        }
        if (path != null && dismissed)
            delete_file (File.new_for_path (path));
        else if (path == null || !(yield load (File.new_for_path (path))))
            abort ();
        app.release ();
    }

    private async bool load (File file) {
        try {
            screenshot = yield ImageIO.load_async (file);
            this.file = file;
            ready ();
            return true;
        } catch (Error e) {
            warning ("Failed to load screenshot: %s", e.message);
            return false;
        }
    }

    private void abort () {
        dismissed = true;
        if (anchor != null)
            hide ();
        else
            active = false;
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
        if (file != null)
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
        dismissed = true;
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
