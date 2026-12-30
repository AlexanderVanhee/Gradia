[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/image_stack.ui")]
public class Gd.ImageStack : Adw.Bin {
    [GtkChild] public unowned Gtk.Stack stack;
    [GtkChild] public unowned ZoomController zoomable_widget;
    [GtkChild] public unowned DrawingOverlay drawing_overlay;
    [GtkChild] public unowned Gtk.Picture picture;
    [GtkChild] private unowned TransparencyBackground transparency_background;
    [GtkChild] public unowned CropOverlay crop_overlay;
    [GtkChild] private unowned Gtk.Revealer erase_controls_revealer;
    [GtkChild] private unowned Gtk.Revealer right_controls_revealer;
    [GtkChild] private unowned Gtk.Revealer ocr_revealer;
    [GtkChild] private unowned Gtk.Button ocr_button;
    [GtkChild] private unowned Gtk.Revealer crop_options_revealer;
    [GtkChild] private unowned Gtk.Revealer confirm_crop_revealer;
    [GtkChild] private unowned Gtk.Revealer back_button;
    [GtkChild] private unowned Gtk.Revealer crop_button_revealer;
    [GtkChild] private unowned Gtk.Label zoom_label;
    [GtkChild] private unowned Gtk.Button zoom_out_button;
    [GtkChild] private unowned Gtk.Button zoom_in_button;
    [GtkChild] private unowned Gtk.Revealer zoom_info_revealer;
    [GtkChild] private unowned Gtk.Revealer sidebar_revealer;
    [GtkChild] private unowned Gtk.Button sidebar_button;

    public bool crop_enabled { get; private set; default = false; }
    private bool crop_has_been_enabled = false;
    private double saved_crop[4];
    private bool has_saved_crop = false;
    private double saved_aspect_ratio = 0;

    private bool _compact = false;
    public bool compact {
        get { return _compact; }
        set {
            if (_compact == value)
                return;
            _compact = value;
            sidebar_button.visible = value;
            zoom_label.visible = !value;
        }
    }

    public signal void zoom_changed (double zoom_level);

    construct {
        transparency_background.set_picture_reference (picture);
        crop_overlay.set_picture_reference (picture);
        crop_overlay.can_target = false;
        drawing_overlay.set_picture_reference (picture);
        drawing_overlay.set_erase_selected_revealer (erase_controls_revealer);
        right_controls_revealer.reveal_child = true;

        zoomable_widget.picture = picture;
        zoomable_widget.notify["zoom-level"].connect (on_zoom_level_changed);
        zoomable_widget.view_changed.connect (() => drawing_overlay.queue_draw ());

        add_controller (ImportManager.create_drop_target (this));
        add_css_class ("drop-area");
        ocr_revealer.reveal_child = OCR.is_available ();
        if (QrScan.AVAILABLE)
            ocr_button.tooltip_text = _("Scan Text and QR Codes");
    }

    private void on_zoom_level_changed () {
        var zoom = zoomable_widget.zoom_level;
        zoom_label.visible = !_compact;
        zoom_label.label = "%d%%".printf ((int) (zoom * 100));
        zoom_changed (zoom);
        zoom_out_button.sensitive = zoom > ZoomController.MIN_ZOOM;
        zoom_in_button.sensitive = zoom < ZoomController.MAX_ZOOM;
        zoom_info_revealer.reveal_child = zoom != 1;
    }

    public void reset_crop_selection (bool silent = false) {
        crop_overlay.set_crop_rectangle (0.0, 0.0, 1, 1);
        crop_overlay.aspect_ratio = 0;
        crop_has_been_enabled = false;
        if (!silent)
            on_toggle_crop ();
    }

    public void on_toggle_crop () {
        crop_enabled = !crop_enabled;
        crop_overlay.interactive = crop_enabled;
        crop_overlay.can_target = crop_enabled;
        right_controls_revealer.reveal_child = !crop_enabled;
        right_controls_revealer.sensitive = !crop_enabled;
        confirm_crop_revealer.reveal_child = crop_enabled;
        back_button.reveal_child = crop_enabled;
        crop_button_revealer.reveal_child = !crop_enabled;
        ocr_revealer.reveal_child = !crop_enabled && OCR.is_available ();
        sidebar_revealer.reveal_child = !crop_enabled;
        zoomable_widget.disable_zoom = crop_enabled;
        sidebar_button.sensitive = !crop_enabled;
        if (!_compact)
            activate_action_variant ("win.sidebar-shown", new Variant.boolean (!crop_enabled));
        crop_options_revealer.reveal_child = crop_enabled;

        if (crop_enabled) {
            crop_overlay.get_crop_rectangle (out saved_crop[0], out saved_crop[1], out saved_crop[2], out saved_crop[3]);
            has_saved_crop = true;
            saved_aspect_ratio = crop_overlay.aspect_ratio;
        }

        if (crop_enabled && !crop_has_been_enabled) {
            crop_overlay.set_crop_rectangle (0.1, 0.1, 0.8, 0.8);
            crop_has_been_enabled = true;
        }
    }

    public void crop_back () {
        if (!crop_enabled)
            return;
        if (has_saved_crop) {
            crop_overlay.set_crop_rectangle (saved_crop[0], saved_crop[1], saved_crop[2], saved_crop[3]);
            has_saved_crop = false;
        } else {
            crop_overlay.set_crop_rectangle (0.0, 0.0, 1, 1);
        }
        crop_overlay.aspect_ratio = saved_aspect_ratio;
        saved_aspect_ratio = 0;
        crop_has_been_enabled = false;
        on_toggle_crop ();
    }

    public void set_aspect_ratio (double ratio) {
        if (crop_enabled)
            crop_overlay.aspect_ratio = ratio;
    }

    public void zoom_in (double factor = 1.2) {
        zoomable_widget.zoom_in (factor);
    }

    public void zoom_out (double factor = 0.8) {
        zoomable_widget.zoom_out (factor);
    }

    public void reset_zoom () {
        zoomable_widget.reset_zoom ();
    }

    public double get_zoom_level () {
        return zoomable_widget.zoom_level;
    }

    public void pan (double dx, double dy) {
        zoomable_widget.pan (dx, dy);
    }

    public void on_image_loaded () {
        reset_zoom ();
        on_zoom_level_changed ();
    }
}
