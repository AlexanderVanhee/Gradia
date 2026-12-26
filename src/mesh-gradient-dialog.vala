public class Gd.MeshView : Gtk.Widget {
    private const float HANDLE_RADIUS = 13;
    private const float HANDLE_BORDER = 3;
    private const float RING_OFFSET = 3;
    private const float RING_WIDTH = 3;
    private const float ABOVE_GAP = 12;
    private const string[] NEW_COLORS = { "#ff6b6b", "#feca57", "#48dbfb", "#ff9ff3", "#1dd1a1", "#5f27cd", "#54a0ff", "#ff9f43" };

    public bool editable { get; construct; }
    public float corner_radius { get; set; default = 12; }
    public int selected { get; private set; default = -1; }
    public weak Gtk.Widget? above { get; set; }

    public signal void changed ();
    public signal void point_activated (int index);

    private Gtk.Widget? _center_child;
    public Gtk.Widget? center_child {
        get { return _center_child; }
        set {
            _center_child?.unparent ();
            _center_child = value;
            _center_child?.set_parent (this);
        }
    }

    private Gradient gradient = Gradient.mesh ({});
    private Gdk.Texture? texture = null;
    private int dragged = -1;
    private double drag_x;
    private double drag_y;

    public MeshView (Gradient? gradient = null, bool editable = false) {
        Object (editable: editable);
        if (gradient != null)
            set_gradient (gradient);
    }

    construct {
        notify["corner-radius"].connect (queue_draw);
        if (!editable)
            return;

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
            remove_selected ();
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

    public Gradient get_gradient () {
        return gradient.copy ();
    }

    public void set_gradient (Gradient gradient) {
        this.gradient = gradient.copy ();
        this.gradient.mode = "mesh";
        this.gradient.points = gradient.mesh_points ();
        if (selected >= this.gradient.points.length)
            selected = -1;
        invalidate ();
    }

    public void set_grain (double grain) {
        gradient.grain = grain;
        update ();
    }

    public Gdk.RGBA selected_color () {
        var color = Gdk.RGBA ();
        if (selected >= 0)
            color.parse (gradient.points[selected].color);
        return color;
    }

    public void set_selected_color (Gdk.RGBA color) {
        if (selected < 0)
            return;
        gradient.points[selected].color = Colors.rgba_to_rgb_string (color);
        update ();
    }

    public bool can_remove () {
        return selected >= 0 && gradient.points.length > 2;
    }

    public void remove_selected () {
        if (!can_remove ())
            return;
        MeshPoint[] points = {};
        for (var i = 0; i < gradient.points.length; i++)
            if (i != selected)
                points += gradient.points[i];
        gradient.points = points;
        selected = -1;
        update ();
    }

    private void update () {
        invalidate ();
        changed ();
    }

    private void invalidate () {
        texture = null;
        queue_draw ();
    }

    public override bool contains (double x, double y) {
        return area ().contains_point ({ (float) x, (float) y });
    }

    public override void dispose () {
        center_child = null;
        base.dispose ();
    }

    public override void size_allocate (int width, int height, int baseline) {
        texture = null;
        if (_center_child == null)
            return;
        Gtk.Requisition size;
        _center_child.get_preferred_size (null, out size);
        var center = area ().get_center ();
        _center_child.allocate_size ({ (int) (center.x - size.width / 2), (int) (center.y - size.height / 2), size.width, size.height }, -1);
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
            var points = gradient.points;
            points += MeshPoint () { x = x / get_width (), y = y / get_height (), color = NEW_COLORS[points.length % NEW_COLORS.length] };
            gradient.points = points;
            index = points.length - 1;
            update ();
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

    private Graphene.Rect area () {
        var bounds = Graphene.Rect ().init (0, 0, get_width (), get_height ());
        Graphene.Rect above_bounds = {};
        if (above == null || !above.compute_bounds (this, out above_bounds))
            return bounds;
        var top = above_bounds.get_y () + above_bounds.get_height () + ABOVE_GAP;
        return Graphene.Rect ().init (0, top, bounds.get_width (), float.max (1, bounds.get_height () - top));
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        var width = get_width ();
        var height = get_height ();
        if (width <= 0 || height <= 0)
            return;

        if (texture == null) {
            var document = new Document ();
            document.set_size (width, height);
            document.background = new GradientBackground (gradient);
            try {
                texture = Renderer.get_default ().render (document, get_scale_factor ());
            } catch (Error e) {
                warning ("Failed to render mesh gradient: %s", e.message);
                return;
            }
        }

        Gsk.RoundedRect clip = {};
        clip.init_from_rect (area (), corner_radius);
        snapshot.push_rounded_clip (clip);
        snapshot.append_texture (texture, Graphene.Rect ().init (0, 0, width, height));
        snapshot.pop ();
        if (_center_child != null)
            snapshot_child (_center_child, snapshot);

        if (!editable)
            return;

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

public class Gd.MeshGradientDialog : Adw.Dialog {
    private MeshView view;
    private Adw.ActionRow color_row;
    private Gtk.ColorDialogButton color_button;
    private Gtk.Button remove_button;
    private Gtk.Scale grain_scale;
    private bool updating = false;
    private bool edited = false;

    public signal void applied (Gradient gradient);

    construct {
        title = _("Mesh Gradient");
        content_width = 520;

        view = new MeshView (null, true) { height_request = 300 };
        view.changed.connect (() => {
            edited = true;
            sync_controls ();
        });
        view.notify["selected"].connect (sync_controls);
        view.point_activated.connect (() => pick_color.begin ());
        closed.connect (() => {
            if (edited)
                applied (view.get_gradient ());
        });

        color_button = new Gtk.ColorDialogButton (new Gtk.ColorDialog () { with_alpha = false }) { valign = Gtk.Align.CENTER };
        color_button.notify["rgba"].connect (() => {
            if (updating)
                return;
            var value = Value (typeof (Gdk.RGBA));
            color_button.get_property ("rgba", ref value);
            view.set_selected_color ((Gdk.RGBA?) value.get_boxed ());
        });

        remove_button = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
            valign = Gtk.Align.CENTER, tooltip_text = _("Remove Point")
        };
        remove_button.add_css_class ("flat");
        remove_button.add_css_class ("destructive-action");
        remove_button.clicked.connect (() => view.remove_selected ());

        color_row = new Adw.ActionRow () { title = _("Point Color") };
        color_row.add_suffix (color_button);
        color_row.add_suffix (remove_button);

        grain_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 1) {
            valign = Gtk.Align.CENTER, width_request = 200, draw_value = false
        };
        grain_scale.value_changed.connect (() => {
            if (!updating)
                view.set_grain (grain_scale.get_value () / 100);
        });
        var grain_row = new Adw.ActionRow () { title = _("Grain") };
        grain_row.add_suffix (grain_scale);

        var group = new Adw.PreferencesGroup () {
            description = _("Click to add a point, drag to move it and press Delete to remove it. Up to eight points.")
        };
        group.add (color_row);
        group.add (grain_row);

        var frame = new Gtk.Frame (null) { child = view };
        frame.add_css_class ("card");

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 18) {
            margin_top = 12, margin_bottom = 24, margin_start = 24, margin_end = 24
        };
        box.append (frame);
        box.append (group);

        var toolbar = new Adw.ToolbarView () { content = box };
        toolbar.add_top_bar (new Adw.HeaderBar ());
        child = toolbar;
    }

    public void set_gradient (Gradient gradient) {
        updating = true;
        view.set_gradient (gradient);
        grain_scale.set_value (gradient.grain * 100);
        updating = false;
        sync_controls ();
    }

    private async void pick_color () {
        var color = yield ColorPicker.choose_color (this, view.selected_color (), false);
        if (color != null)
            view.set_selected_color (color);
    }

    private void sync_controls () {
        updating = true;
        color_row.sensitive = view.selected >= 0;
        if (view.selected >= 0)
            color_button.rgba = view.selected_color ();
        remove_button.sensitive = view.can_remove ();
        updating = false;
    }
}
