public sealed class Gd.AngleSelector : Gtk.Widget {
    private const float RADIUS = 38;
    private const float KNOB = 10;
    private const int SNAP_DISTANCE = 25;

    private int _angle = 0;
    public int angle {
        get { return _angle; }
        set {
            var normalized = (value % 360 + 360) % 360;
            if (_angle == normalized)
                return;
            _angle = normalized;
            update_value ();
            queue_draw ();
        }
    }

    static construct {
        set_css_name ("angle-selector");
        set_accessible_role (Gtk.AccessibleRole.SLIDER);

        install_action ("angle.step", "i", (widget, name, step) => ((AngleSelector) widget).angle += step.get_int32 ());
        install_action ("angle.set", "i", (widget, name, angle) => ((AngleSelector) widget).angle = angle.get_int32 ());
        add_binding_action (Gdk.Key.Right, 0, "angle.step", "i", 1);
        add_binding_action (Gdk.Key.Up, 0, "angle.step", "i", 1);
        add_binding_action (Gdk.Key.Left, 0, "angle.step", "i", -1);
        add_binding_action (Gdk.Key.Down, 0, "angle.step", "i", -1);
        add_binding_action (Gdk.Key.Page_Up, 0, "angle.step", "i", 15);
        add_binding_action (Gdk.Key.Page_Down, 0, "angle.step", "i", -15);
        add_binding_action (Gdk.Key.Home, 0, "angle.set", "i", 0);
        add_binding_action (Gdk.Key.End, 0, "angle.set", "i", 359);
    }

    construct {
        focusable = true;
        set_size_request (100, 100);
        update_property (Gtk.AccessibleProperty.VALUE_MIN, 0.0, Gtk.AccessibleProperty.VALUE_MAX, 359.0);
        update_value ();

        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => {
            grab_focus ();
            var knob = knob_center ();
            if (Math.hypotf ((float) x - knob.x, (float) y - knob.y) > KNOB + 5)
                drag_to (x, y);
        });
        drag.drag_update.connect ((dx, dy) => {
            double x, y;
            drag.get_start_point (out x, out y);
            drag_to (x + dx, y + dy);
        });
        add_controller (drag);

        Adw.StyleManager.get_default ().notify["dark"].connect (queue_draw);
    }

    private void update_value () {
        update_property (Gtk.AccessibleProperty.VALUE_NOW, (double) angle, Gtk.AccessibleProperty.VALUE_TEXT, "%d°".printf (angle));
    }

    private void drag_to (double x, double y) {
        var target = (int) Math.round (Math.atan2 (y - get_height () / 2.0, x - get_width () / 2.0) * 180 / Math.PI + 90);
        var distance = ((target - angle) % 360 + 360) % 360;
        if (angle % 90 != 0 || int.min (distance, 360 - distance) > SNAP_DISTANCE)
            angle = target;
    }

    private Graphene.Point knob_center () {
        var rad = (angle - 90) * (float) Math.PI / 180;
        return { get_width () / 2f + RADIUS * Math.cosf (rad), get_height () / 2f + RADIUS * Math.sinf (rad) };
    }

    public override void snapshot (Gtk.Snapshot s) {
        Graphene.Point center = { get_width () / 2f, get_height () / 2f };
        var fg = get_color ();
        var faint = fg;
        faint.alpha *= 0.15f;

        var ring = new Gsk.PathBuilder ();
        ring.add_circle (center, RADIUS);
        s.append_stroke (ring.to_path (), new Gsk.Stroke (4), faint);

        s.save ();
        s.translate (center);
        for (var i = 0; i < 4; i++) {
            s.append_color (fg, Graphene.Rect ().init (-0.5f, 6 - RADIUS, 1, 4));
            s.rotate (90);
        }
        s.restore ();

        Graphene.Size r = { KNOB, KNOB };
        var knob = Gsk.RoundedRect ();
        knob.init (Graphene.Rect ().init (-KNOB, -KNOB, 2 * KNOB, 2 * KNOB), r, r, { 0, 0 }, r);
        var shade = Adw.StyleManager.get_default ().dark ? 0.82f : 1f;

        s.save ();
        s.translate (knob_center ());
        s.rotate (angle + 45);
        s.append_outset_shadow (knob, { 0, 0, 0.023f, 0.1f }, 0, 0, 1, 0);
        s.append_outset_shadow (knob, { 0, 0, 0.023f, 0.2f }, 0, 0, 0, 4);
        s.push_rounded_clip (knob);
        s.append_color ({ shade, shade, shade, 1 }, knob.bounds);
        s.pop ();
        s.restore ();
    }
}
