public sealed class Gd.GradientStop : Gtk.Widget {
    public const float SIZE = 34;
    private const float ICON_SIZE = 18;
    private const double KEY_STEP = 0.01;
    private const double PAGE_STEP = 0.1;

    private double _position;
    public double position {
        get { return _position; }
        set {
            _position = value;
            update_property (Gtk.AccessibleProperty.VALUE_NOW, value * 100,
                             Gtk.AccessibleProperty.VALUE_TEXT, percent_text);
        }
    }

    public string percent_text {
        owned get { return "%d%%".printf ((int) Math.round (position * 100)); }
    }

    public Gdk.RGBA color { get; set; default = { 0, 0, 0, 1 }; }
    public bool selected { get; set; }

    private Gtk.IconPaintable? edit_icon;

    private GradientEditor editor {
        get { return (GradientEditor) get_parent (); }
    }

    static construct {
        set_css_name ("gradient-stop");
        set_accessible_role (Gtk.AccessibleRole.SLIDER);

        install_action ("stop.move", "d", (w, n, p) => {
            var self = (GradientStop) w;
            self.editor.move_stop (self, self.position + p.get_double ());
            self.editor.gradient_changed ();
        });
        add_binding_action (Gdk.Key.Right, 0, "stop.move", "d", KEY_STEP);
        add_binding_action (Gdk.Key.Left, 0, "stop.move", "d", -KEY_STEP);
        add_binding_action (Gdk.Key.Page_Up, 0, "stop.move", "d", PAGE_STEP);
        add_binding_action (Gdk.Key.Page_Down, 0, "stop.move", "d", -PAGE_STEP);

        install_action ("stop.edit", null, (w, n, p) => {
            var self = (GradientStop) w;
            self.editor.edit_color.begin (self);
        });
        add_binding_action (Gdk.Key.Return, 0, "stop.edit", null);
        add_binding_action (Gdk.Key.KP_Enter, 0, "stop.edit", null);
        add_binding_action (Gdk.Key.space, 0, "stop.edit", null);

        install_action ("stop.remove", null, (w, n, p) => {
            var self = (GradientStop) w;
            self.editor.remove_stop (self);
        });
        add_binding_action (Gdk.Key.Delete, 0, "stop.remove", null);
        add_binding_action (Gdk.Key.BackSpace, 0, "stop.remove", null);

        install_action ("stop.add", null, (w, n, p) => ((GradientStop) w).editor.add_in_widest_gap ());
        add_binding_action (Gdk.Key.Insert, 0, "stop.add", null);
        add_binding_action (Gdk.Key.plus, 0, "stop.add", null);
        add_binding_action (Gdk.Key.KP_Add, 0, "stop.add", null);
    }

    construct {
        focusable = true;
        cursor = new Gdk.Cursor.from_name ("pointer", null);
        update_property (Gtk.AccessibleProperty.VALUE_MIN, 0.0,
                         Gtk.AccessibleProperty.VALUE_MAX, 100.0);

        notify["color"].connect (queue_draw);
        notify["selected"].connect (queue_draw);
        notify["has-focus"].connect (() => {
            if (has_focus)
                editor.selected = this;
        });
    }

    public override void measure (Gtk.Orientation orientation, int for_size,
                                  out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum = natural = (int) SIZE;
        minimum_baseline = natural_baseline = -1;
    }

    public override void snapshot (Gtk.Snapshot s) {
        var circle = Gsk.RoundedRect ();
        circle.init_from_rect (Graphene.Rect ().init (0, 0, SIZE, SIZE), SIZE / 2);
        s.push_rounded_clip (circle);
        s.append_color (color, circle.bounds);
        s.pop ();

        var ring = selected ? Adw.StyleManager.get_default ().get_accent_color_rgba () : get_color ();
        if (!selected)
            ring.alpha *= 0.15f;
        s.append_border (circle, { 2, 2, 2, 2 }, { ring, ring, ring, ring });

        if (edit_icon == null)
            edit_icon = Gtk.IconTheme.get_for_display (get_display ())
                .lookup_icon ("edit-symbolic", null, (int) ICON_SIZE, scale_factor, get_direction (), 0);
        var shade = Colors.is_light_color_rgba (color) ? 0f : 1f;
        s.save ();
        s.translate ({ (SIZE - ICON_SIZE) / 2, (SIZE - ICON_SIZE) / 2 });
        edit_icon.snapshot_symbolic (s, ICON_SIZE, ICON_SIZE, { { shade, shade, shade, 1 } });
        s.restore ();
    }
}

public sealed class Gd.GradientEditor : Gtk.Widget {
    private const float SIZE = GradientStop.SIZE;
    private const int MAX_STOPS = 5;

    private GradientStop? _selected;
    public GradientStop? selected {
        get { return _selected; }
        set {
            if (_selected != null)
                _selected.selected = false;
            _selected = value;
            if (value != null)
                value.selected = true;
            refresh_selection ();
        }
    }

    public bool has_selection { get; private set; }
    public bool can_remove { get; private set; }
    public string selected_text { get; private set; default = ""; }

    public signal void gradient_changed ();

    private Gtk.GestureDrag drag;
    private GradientStop? dragged;
    private bool moved;
    private double grab_offset;

    static construct {
        set_css_name ("gradient-editor");
        set_accessible_role (Gtk.AccessibleRole.GROUP);
    }

    construct {
        hexpand = true;

        drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect (on_drag_begin);
        drag.drag_update.connect (on_drag_update);
        drag.drag_end.connect (on_drag_end);
        add_controller (drag);

        Adw.StyleManager.get_default ().notify["accent-color"].connect (() => {
            foreach (var stop in stops ())
                stop.queue_draw ();
        });
    }

    public override void dispose () {
        for (var child = get_first_child (); child != null; child = get_first_child ())
            child.unparent ();
        base.dispose ();
    }

    public GradientStep[] get_gradient_data () {
        GradientStep[] data = {};
        foreach (var stop in stops ())
            data += GradientStep () { position = stop.position, color = stop.color.to_string () };
        return data;
    }

    public void set_gradient_data (GradientStep[] data) {
        selected = null;
        for (var child = get_first_child (); child != null; child = get_first_child ())
            child.unparent ();

        foreach (var step in data) {
            var color = Gdk.RGBA ();
            color.parse (step.color);
            var stop = new GradientStop () { position = step.position.clamp (0, 1), color = color };
            var after = get_last_child () as GradientStop;
            while (after != null && after.position > stop.position)
                after = after.get_prev_sibling () as GradientStop;
            stop.insert_after (this, after);
        }
        update_labels ();
        queue_allocate ();
    }

    public void remove_selected () {
        if (selected != null)
            remove_stop (selected);
    }

    internal void remove_stop (GradientStop stop) {
        if (stops ().length <= 2)
            return;
        var neighbor = (stop.get_next_sibling () ?? stop.get_prev_sibling ()) as GradientStop;
        var had_focus = stop.has_focus;
        stop.unparent ();
        selected = neighbor;
        if (had_focus)
            neighbor.grab_focus ();
        update_labels ();
        queue_allocate ();
        gradient_changed ();
    }

    internal void move_stop (GradientStop stop, double position) {
        var previous = stop.get_prev_sibling () as GradientStop;
        var next = stop.get_next_sibling () as GradientStop;
        var low = previous != null ? previous.position + min_gap () : 0;
        var high = next != null ? next.position - min_gap () : 1;
        if (low <= high)
            stop.position = position.clamp (low, high);
        if (stop == selected)
            refresh_selection ();
        queue_allocate ();
    }

    internal void add_in_widest_gap () {
        var all = stops ();
        var widest = -1;
        for (var i = 0; i < all.length - 1; i++)
            if (widest < 0 || all[i + 1].position - all[i].position > all[widest + 1].position - all[widest].position)
                widest = i;
        if (widest < 0)
            return;
        var stop = insert_stop ((all[widest].position + all[widest + 1].position) / 2);
        if (stop != null) {
            stop.grab_focus ();
            gradient_changed ();
        }
    }

    internal async void edit_color (GradientStop stop) {
        var color = yield ColorPicker.choose_color (this, stop.color, false);
        if (color == null)
            return;
        stop.color = color;
        queue_draw ();
        gradient_changed ();
    }

    private GradientStop[] stops () {
        GradientStop[] result = {};
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ())
            result += (GradientStop) child;
        return result;
    }

    private void refresh_selection () {
        has_selection = selected != null;
        can_remove = has_selection && stops ().length > 2;
        selected_text = has_selection ? selected.percent_text : "";
    }

    private void update_labels () {
        var all = stops ();
        for (var i = 0; i < all.length; i++)
            all[i].update_property (Gtk.AccessibleProperty.LABEL, _("Color %d of %d").printf (i + 1, all.length));
        refresh_selection ();
    }

    private double min_gap () {
        return SIZE / double.max (1, get_width () - SIZE);
    }

    private double x_of (double position) {
        return SIZE / 2 + position * (get_width () - SIZE);
    }

    private double position_at (double x) {
        return ((x - SIZE / 2) / double.max (1, get_width () - SIZE)).clamp (0, 1);
    }

    private GradientStop? insert_stop (double position) {
        var all = stops ();
        if (all.length >= MAX_STOPS)
            return null;
        GradientStop? previous = null;
        foreach (var stop in all) {
            if ((stop.position - position).abs () < min_gap ())
                return null;
            if (stop.position < position)
                previous = stop;
        }
        var stop = new GradientStop () { position = position, color = color_at (position) };
        stop.insert_after (this, previous);
        update_labels ();
        queue_allocate ();
        return stop;
    }

    private Gdk.RGBA color_at (double position) {
        var all = stops ();
        if (position <= all[0].position)
            return all[0].color;
        for (var i = 0; i < all.length - 1; i++) {
            var a = all[i];
            var b = all[i + 1];
            if (position <= b.position) {
                var t = (float) ((position - a.position) / (b.position - a.position));
                return { a.color.red + t * (b.color.red - a.color.red),
                         a.color.green + t * (b.color.green - a.color.green),
                         a.color.blue + t * (b.color.blue - a.color.blue),
                         1 };
            }
        }
        return all[all.length - 1].color;
    }

    private void on_drag_begin (double x, double y) {
        dragged = pick (x, y, Gtk.PickFlags.DEFAULT) as GradientStop;
        moved = dragged == null;
        if (dragged == null)
            dragged = insert_stop (position_at (x));
        if (dragged == null)
            return;
        grab_offset = x - x_of (dragged.position);
        dragged.grab_focus ();
    }

    private void on_drag_update (double offset_x, double offset_y) {
        if (dragged == null)
            return;
        double x, y;
        drag.get_start_point (out x, out y);
        moved = moved || Math.hypot (offset_x, offset_y) > 1;
        move_stop (dragged, position_at (x + offset_x - grab_offset));
        queue_draw ();
        gradient_changed ();
    }

    private void on_drag_end () {
        if (dragged == null)
            return;
        if (moved)
            gradient_changed ();
        else
            edit_color.begin (dragged);
        dragged = null;
    }

    public override void measure (Gtk.Orientation orientation, int for_size,
                                  out int minimum, out int natural,
                                  out int minimum_baseline, out int natural_baseline) {
        minimum = natural = (int) (orientation == Gtk.Orientation.HORIZONTAL ? SIZE * (MAX_STOPS + 1) : SIZE);
        minimum_baseline = natural_baseline = -1;
    }

    public override void size_allocate (int width, int height, int baseline) {
        foreach (var stop in stops ())
            stop.allocate ((int) SIZE, (int) SIZE, -1, new Gsk.Transform ().translate ({
                (float) (x_of (stop.position) - SIZE / 2), (height - SIZE) / 2
            }));
    }

    public override void snapshot (Gtk.Snapshot s) {
        var all = stops ();
        if (all.length == 0)
            return;

        var bar = Gsk.RoundedRect ();
        bar.init_from_rect (Graphene.Rect ().init (0, (get_height () - SIZE) / 2, get_width (), SIZE), SIZE / 2);
        s.push_rounded_clip (bar);
        if (all.length == 1) {
            s.append_color (all[0].color, bar.bounds);
        } else {
            var start = x_of (all[0].position);
            var end = x_of (all[all.length - 1].position);
            var color_stops = new Gsk.ColorStop[all.length];
            for (var i = 0; i < all.length; i++)
                color_stops[i] = { (float) ((x_of (all[i].position) - start) / (end - start)), all[i].color };
            s.append_linear_gradient (bar.bounds, { (float) start, 0 }, { (float) end, 0 }, color_stops);
        }
        s.pop ();

        foreach (var stop in all)
            snapshot_child (stop, s);
    }
}
