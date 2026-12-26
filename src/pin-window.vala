public class Gd.PinWindow : Adw.ApplicationWindow {
    private Gtk.Picture picture;
    private Adw.TimedAnimation fade_in;
    private Adw.TimedAnimation fade_out;

    public PinWindow (Adw.Application application, string? file_path) {
        Object (application: application, resizable: false);
        set_size_request (20, 20);
        build_ui ();
        load_image (file_path);
    }

    private void build_ui () {
        picture = new Gtk.Picture () { can_shrink = true, content_fit = Gtk.ContentFit.CONTAIN, hexpand = true, vexpand = true };

        var header = new Adw.HeaderBar () { show_title = false };
        header.add_css_class ("header-osd");

        var toolbar_view = new Adw.ToolbarView () { extend_content_to_top_edge = true, content = picture };
        toolbar_view.add_top_bar (header);

        content = new Gtk.WindowHandle () { child = toolbar_view };

        var target = new Adw.PropertyAnimationTarget (this, "opacity");
        fade_in = new Adw.TimedAnimation (this, 1.0, 0.25, 200, target) { easing = Adw.Easing.EASE_OUT_CUBIC };
        fade_out = new Adw.TimedAnimation (this, 0.25, 1.0, 350, target) { easing = Adw.Easing.EASE_IN_CUBIC };

        var motion = new Gtk.EventControllerMotion ();
        motion.enter.connect (() => {
            fade_out.pause ();
            fade_in.play ();
        });
        motion.leave.connect (() => {
            fade_in.pause ();
            fade_out.play ();
        });
        picture.add_controller (motion);
    }

    private void load_image (string? file_path) {
        if (file_path == null) {
            warning ("PinWindow opened with no file path.");
            return;
        }
        try {
            var texture = ImageIO.load (File.new_for_path (file_path));
            var monitor = (Gdk.Monitor) Gdk.Display.get_default ().get_monitors ().get_item (0);
            var geometry = monitor.geometry;
            var scale = double.min (double.min (geometry.width * 0.5 / texture.width, geometry.height * 0.5 / texture.height), 1.0);
            set_default_size ((int) (texture.width * scale), (int) (texture.height * scale));
            picture.paintable = texture;
            print ("GRADIA_PIN_READY\n");
            stdout.flush ();
        } catch (Error e) {
            warning ("Failed to load pinned image %s: %s", file_path, e.message);
        }
    }
}
