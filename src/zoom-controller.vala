public class Gd.ZoomController : Gtk.Widget {
    public const double MIN_ZOOM = 0.25;
    public const double MAX_ZOOM = 5;
    private const uint ANIMATION_DURATION = 150;
    private const double WHEEL_SCROLL_SPEED = 30;
    private const double TOUCHPAD_SCROLL_SPEED = 2.5;
    private const double OVERPAN = 0.1;

    private double _zoom_level = 1;
    private double pan_x;
    private double pan_y;
    private double mouse_x;
    private double mouse_y;
    private double gesture_start_zoom = 1;
    private double drag_start_x;
    private double drag_start_y;
    private double saved_zoom = 1;
    private double saved_pan_x;
    private double saved_pan_y;
    private bool _disable_zoom;
    private Adw.TimedAnimation? animation;

    public Gtk.Picture? picture { get; set; }

    public double zoom_level {
        get { return _zoom_level; }
    }

    public bool disable_zoom {
        get { return _disable_zoom; }
        set {
            if (_disable_zoom == value)
                return;
            _disable_zoom = value;
            if (value) {
                saved_zoom = _zoom_level;
                saved_pan_x = pan_x;
                saved_pan_y = pan_y;
                animate_to (1, 0, 0);
            } else {
                animate_to (saved_zoom, saved_pan_x, saved_pan_y);
            }
        }
    }

    public signal void view_changed ();

    construct {
        focusable = true;
        overflow = Gtk.Overflow.HIDDEN;

        var pinch = new Gtk.GestureZoom ();
        pinch.begin.connect (() => gesture_start_zoom = _zoom_level);
        pinch.scale_changed.connect ((scale) => {
            if (_disable_zoom)
                return;
            double cx, cy;
            pinch.get_bounding_box_center (out cx, out cy);
            zoom_at_point (gesture_start_zoom * scale, cx, cy);
        });
        add_controller (pinch);

        var drag = new Gtk.GestureDrag () { button = Gdk.BUTTON_MIDDLE };
        drag.drag_begin.connect (() => {
            if (_disable_zoom) {
                drag.set_state (Gtk.EventSequenceState.DENIED);
                return;
            }
            drag_start_x = pan_x;
            drag_start_y = pan_y;
            set_cursor_from_name ("grabbing");
        });
        drag.drag_update.connect ((dx, dy) => set_view (_zoom_level, drag_start_x + dx, drag_start_y + dy));
        drag.drag_end.connect (() => set_cursor (null));
        add_controller (drag);

        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
        scroll.scroll.connect (on_scroll);
        add_controller (scroll);

        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            mouse_x = x;
            mouse_y = y;
        });
        add_controller (motion);

        var click = new Gtk.GestureClick ();
        click.pressed.connect (() => {
            if (get_focus_child () == null)
                grab_focus ();
        });
        add_controller (click);
    }

    public override void dispose () {
        animation?.pause ();
        Gtk.Widget? child;
        while ((child = get_first_child ()) != null)
            child.unparent ();
        base.dispose ();
    }

    public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum = natural = 0;
        minimum_baseline = natural_baseline = -1;
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ()) {
            int child_min, child_nat, child_min_baseline, child_nat_baseline;
            child.measure (orientation, for_size, out child_min, out child_nat, out child_min_baseline, out child_nat_baseline);
            minimum = int.max (minimum, child_min);
            natural = int.max (natural, child_nat);
        }
    }

    public override void size_allocate (int width, int height, int baseline) {
        constrain_pan ();
        var transform = new Gsk.Transform ()
            .translate ({ (float) (width / 2.0 + pan_x), (float) (height / 2.0 + pan_y) })
            .scale ((float) _zoom_level, (float) _zoom_level)
            .translate ({ (float) (-width / 2.0), (float) (-height / 2.0) });
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ())
            child.allocate (width, height, baseline, transform);
    }

    private void set_view (double zoom, double x, double y) {
        var changed = zoom != _zoom_level;
        _zoom_level = zoom;
        pan_x = x;
        pan_y = y;
        constrain_pan ();
        queue_allocate ();
        if (changed)
            notify_property ("zoom-level");
        view_changed ();
    }

    private bool on_scroll (Gtk.EventControllerScroll controller, double dx, double dy) {
        if (_disable_zoom)
            return Gdk.EVENT_STOP;

        var modifiers = controller.get_current_event_state ();
        var shift = Gdk.ModifierType.SHIFT_MASK in modifiers;
        var ctrl = Gdk.ModifierType.CONTROL_MASK in modifiers;
        if (shift && ctrl)
            return Gdk.EVENT_PROPAGATE;

        if (ctrl) {
            zoom_at_point (_zoom_level * (dy < 0 ? 1.1 : 0.9), mouse_x, mouse_y);
            return Gdk.EVENT_STOP;
        }

        if (is_unzoomed ())
            return Gdk.EVENT_PROPAGATE;

        var speed = controller.get_unit () == Gdk.ScrollUnit.SURFACE ? TOUCHPAD_SCROLL_SPEED : WHEEL_SCROLL_SPEED;
        if (shift)
            set_view (_zoom_level, pan_x - dy * speed, pan_y - dx * speed);
        else
            set_view (_zoom_level, pan_x - dx * speed, pan_y - dy * speed);
        return Gdk.EVENT_PROPAGATE;
    }

    private void zoom_at_point (double zoom, double x, double y) {
        zoom = zoom.clamp (MIN_ZOOM, MAX_ZOOM);
        if (zoom == _zoom_level)
            return;
        var ratio = zoom / _zoom_level;
        var offset_x = x - get_width () / 2.0;
        var offset_y = y - get_height () / 2.0;
        set_view (zoom, offset_x - (offset_x - pan_x) * ratio, offset_y - (offset_y - pan_y) * ratio);
    }

    private bool is_unzoomed () {
        return (_zoom_level - 1).abs () < 0.01;
    }

    private void constrain_pan () {
        var width = get_width ();
        var height = get_height ();
        if (width <= 0 || height <= 0)
            return;

        double content_width = width, content_height = height;
        var paintable = picture?.paintable;
        if (paintable != null && paintable.get_intrinsic_width () > 0 && paintable.get_intrinsic_height () > 0) {
            var fit = double.min ((double) width / paintable.get_intrinsic_width (),
                                  (double) height / paintable.get_intrinsic_height ());
            content_width = paintable.get_intrinsic_width () * fit;
            content_height = paintable.get_intrinsic_height () * fit;
        }

        var max_x = double.max (0, (content_width * _zoom_level - width) / 2) + width * OVERPAN;
        var max_y = double.max (0, (content_height * _zoom_level - height) / 2) + height * OVERPAN;
        pan_x = pan_x.clamp (-max_x, max_x);
        pan_y = pan_y.clamp (-max_y, max_y);
    }

    public void zoom_in (double factor = 1.2) {
        if (!_disable_zoom)
            animate_to (_zoom_level * factor, pan_x, pan_y);
    }

    public void zoom_out (double factor = 0.8) {
        if (!_disable_zoom)
            animate_to (_zoom_level * factor, pan_x, pan_y);
    }

    public void reset_zoom () {
        if (!_disable_zoom)
            animate_to (1, 0, 0);
    }

    public void pan (double dx, double dy) {
        if (!_disable_zoom && !is_unzoomed ())
            animate_to (_zoom_level, pan_x + dx, pan_y + dy);
    }

    private void animate_to (double zoom, double x, double y) {
        zoom = zoom.clamp (MIN_ZOOM, MAX_ZOOM);
        var from_zoom = _zoom_level;
        var from_x = pan_x;
        var from_y = pan_y;
        var target = new Adw.CallbackAnimationTarget ((t) => {
            set_view (from_zoom + (zoom - from_zoom) * t, from_x + (x - from_x) * t, from_y + (y - from_y) * t);
        });
        animation?.pause ();
        animation = new Adw.TimedAnimation (this, 0, 1, ANIMATION_DURATION, target) {
            easing = Adw.Easing.EASE_OUT_CUBIC,
        };
        animation.play ();
    }
}
