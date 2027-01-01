public class Gd.MeshView : GradientView {
    private const float HANDLE_RADIUS = 13;
    private const float HANDLE_BORDER = 3;
    private const float RING_OFFSET = 3;
    private const float RING_WIDTH = 3;
    private const string[] NEW_COLORS = { "#ff6b6b", "#feca57", "#48dbfb", "#ff9ff3", "#1dd1a1", "#5f27cd", "#54a0ff", "#ff9f43" };

    public int selected { get; private set; default = -1; }

    public signal void changed ();
    public signal void point_activated (int index);

    private int dragged = -1;
    private double drag_x;
    private double drag_y;

    public MeshView (Gradient source) {
        var mesh = source.copy ();
        mesh.mode = "mesh";
        mesh.points = source.mesh_points ();
        Object (gradient: mesh);
    }

    construct {
        focusable = true;
        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect (on_drag_begin);
        drag.drag_update.connect (on_drag_update);
        drag.drag_end.connect (() => dragged = -1);
        add_controller (drag);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((keyval) => {
            if (keyval != Gdk.Key.Delete && keyval != Gdk.Key.BackSpace)
                return false;
            if (selected >= 0)
                remove_point (selected);
            return true;
        });
        add_controller (keys);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n_press, x, y) => {
            var index = point_at (x, y);
            if (n_press == 2 && index >= 0)
                point_activated (index);
        });
        add_controller (click);
    }

    public void set_grain (double grain) {
        gradient.grain = grain;
        update ();
    }

    public Gdk.RGBA point_color (int index) {
        var color = Gdk.RGBA ();
        color.parse (gradient.points[index].color);
        return color;
    }

    public void set_point_color (int index, Gdk.RGBA color) {
        gradient.points[index].color = Colors.rgba_to_rgb_string (color);
        update ();
    }

    public void add_point (double x = 0.5, double y = 0.5) {
        if (gradient.points.length >= Gradient.MAX_MESH_POINTS)
            return;
        var points = gradient.points;
        points += MeshPoint () { x = x, y = y, color = NEW_COLORS[points.length % NEW_COLORS.length] };
        gradient.points = points;
        selected = points.length - 1;
        update ();
    }

    public void remove_point (int index) {
        if (gradient.points.length <= 2)
            return;
        MeshPoint[] points = {};
        for (var i = 0; i < gradient.points.length; i++)
            if (i != index)
                points += gradient.points[i];
        gradient.points = points;
        selected = -1;
        update ();
    }

    private void update () {
        invalidate ();
        changed ();
    }

    private int point_at (double x, double y) {
        for (var i = gradient.points.length - 1; i >= 0; i--) {
            var dx = gradient.points[i].x * get_width () - x;
            var dy = gradient.points[i].y * get_height () - y;
            if (dx * dx + dy * dy <= (HANDLE_RADIUS + 4) * (HANDLE_RADIUS + 4))
                return i;
        }
        return -1;
    }

    private void on_drag_begin (double x, double y) {
        grab_focus ();
        var index = point_at (x, y);
        if (index < 0 && gradient.points.length < Gradient.MAX_MESH_POINTS) {
            add_point (x / get_width (), y / get_height ());
            index = selected;
        }
        selected = index;
        dragged = index;
        if (index >= 0) {
            drag_x = gradient.points[index].x * get_width ();
            drag_y = gradient.points[index].y * get_height ();
        }
        queue_draw ();
    }

    private void on_drag_update (double dx, double dy) {
        if (dragged < 0)
            return;
        gradient.points[dragged].x = ((drag_x + dx) / get_width ()).clamp (0, 1);
        gradient.points[dragged].y = ((drag_y + dy) / get_height ()).clamp (0, 1);
        update ();
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        base.snapshot (snapshot);
        var width = get_width ();
        var height = get_height ();

        var accent = Adw.StyleManager.get_default ().get_accent_color_rgba ();
        Gdk.RGBA shadow = { 0, 0, 0, 0.3f };
        Gdk.RGBA edge = { 0, 0, 0, 0.2f };
        Gdk.RGBA white = { 1, 1, 1, 1 };
        for (var i = 0; i < gradient.points.length; i++) {
            var x = (float) (gradient.points[i].x * width);
            var y = (float) (gradient.points[i].y * height);
            var color = Gdk.RGBA ();
            color.parse (gradient.points[i].color);

            var handle = circle (x, y, HANDLE_RADIUS);
            snapshot.append_outset_shadow (handle, shadow, 0, 2, 0, 6);
            snapshot.append_outset_shadow (handle, edge, 0, 0, 1, 0);
            snapshot.push_rounded_clip (handle);
            snapshot.append_color (color, handle.bounds);
            snapshot.pop ();
            snapshot.append_border (handle, { HANDLE_BORDER, HANDLE_BORDER, HANDLE_BORDER, HANDLE_BORDER }, { white, white, white, white });

            if (i == selected)
                snapshot.append_border (circle (x, y, HANDLE_RADIUS + RING_OFFSET + RING_WIDTH),
                                        { RING_WIDTH, RING_WIDTH, RING_WIDTH, RING_WIDTH }, { accent, accent, accent, accent });
        }
    }

    private static Gsk.RoundedRect circle (float x, float y, float radius) {
        Gsk.RoundedRect rect = {};
        rect.init_from_rect (Graphene.Rect ().init (x - radius, y - radius, 2 * radius, 2 * radius), radius);
        return rect;
    }
}
