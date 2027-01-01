public class Gd.GradientStopRow : Adw.ActionRow {
    private Gtk.ColorDialogButton color_button;
    private Gtk.SpinButton? spin;

    public signal void changed ();
    public signal void remove_requested ();

    public GradientStopRow (string color, double? position, bool removable) {
        color_button = new Gtk.ColorDialogButton (new Gtk.ColorDialog () { with_alpha = false }) { valign = Gtk.Align.CENTER };
        var rgba = Gdk.RGBA ();
        if (rgba.parse (color)) {
            rgba.alpha = 1;
            color_button.rgba = rgba;
        }
        update_title ();
        color_button.notify["rgba"].connect (() => {
            update_title ();
            changed ();
        });
        add_prefix (color_button);

        if (position != null) {
            spin = new Gtk.SpinButton.with_range (0, 100, 1) { value = position * 100, valign = Gtk.Align.CENTER };
            spin.value_changed.connect (() => changed ());
            add_suffix (spin);
        }

        var remove = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
            valign = Gtk.Align.CENTER, tooltip_text = _("Remove"), sensitive = removable
        };
        remove.add_css_class ("flat");
        remove.clicked.connect (() => remove_requested ());
        add_suffix (remove);
    }

    public double position {
        get { return spin != null ? spin.value / 100 : 0; }
    }

    public string color {
        owned get { return Colors.rgba_to_rgb_string (rgba ()); }
    }

    private Gdk.RGBA rgba () {
        var value = Value (typeof (Gdk.RGBA));
        color_button.get_property ("rgba", ref value);
        return *((Gdk.RGBA*) value.get_boxed ());
    }

    private void update_title () {
        title = Colors.rgba_to_hex_rgb (rgba ());
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/gradient_dialog.ui")]
public class Gd.GradientDialog : Adw.Dialog {
    private const int MAX_STEPS = 5;
    private const double MIN_GAP = 0.18;

    [GtkChild] private unowned Gtk.Stack preview_stack;
    [GtkChild] private unowned GradientView preview;
    [GtkChild] private unowned Adw.ToggleGroup type_group;
    [GtkChild] private unowned Adw.PreferencesGroup angle_group;
    [GtkChild] private unowned Adw.SpinRow angle_row;
    [GtkChild] private unowned Adw.PreferencesGroup grain_group;
    [GtkChild] private unowned Gtk.Scale grain_scale;
    [GtkChild] private unowned Adw.PreferencesGroup stops_group;
    [GtkChild] private unowned Gtk.Button add_button;
    [GtkChild] private unowned Gtk.Button apply_button;

    private MeshView mesh_view;
    private GradientStep[] steps;
    private Gee.ArrayList<GradientStopRow> rows = new Gee.ArrayList<GradientStopRow> ();
    private bool ready;

    public signal void applied (Gradient gradient);

    public GradientDialog (Gradient gradient, bool editing) {
        if (editing) {
            title = _("Edit Gradient");
            apply_button.label = _("_Apply");
        }
        steps = gradient.steps;
        mesh_view = new MeshView (gradient);
        mesh_view.changed.connect (() => {
            if (mesh_view.gradient.points.length != rows.size)
                rebuild_rows ();
        });
        mesh_view.point_activated.connect ((index) => pick_point_color.begin (index));
        preview_stack.add_named (mesh_view, "mesh");

        angle_row.value = gradient.angle;
        grain_scale.set_value (gradient.grain * 100);
        type_group.active_name = gradient.mode;
        ready = true;
        on_type_changed ();
    }

    private bool mesh {
        get { return type_group.active_name == "mesh"; }
    }

    [GtkCallback]
    private void on_type_changed () {
        if (!ready)
            return;
        var mode = type_group.active_name;
        preview_stack.visible_child_name = mesh ? "mesh" : "steps";
        angle_group.visible = !mesh;
        angle_group.sensitive = mode != "radial";
        grain_group.visible = mesh;
        stops_group.title = mesh ? _("Color Points") : _("Color Stops");
        add_button.tooltip_text = mesh ? _("Add Color Point") : _("Add Color Stop");
        rebuild_rows ();
        update_preview ();
    }

    [GtkCallback]
    private void on_angle_changed () {
        update_preview ();
    }

    [GtkCallback]
    private void on_grain_changed () {
        if (ready)
            mesh_view.set_grain (grain_scale.get_value () / 100);
    }

    private void add_row (GradientStopRow row) {
        rows.add (row);
        stops_group.add (row);
    }

    private void rebuild_rows () {
        foreach (var row in rows)
            stops_group.remove (row);
        rows.clear ();

        if (mesh) {
            var points = mesh_view.gradient.points;
            for (var i = 0; i < points.length; i++) {
                var index = i;
                var row = new GradientStopRow (points[i].color, null, points.length > 2);
                row.changed.connect (() => {
                    var color = Gdk.RGBA ();
                    color.parse (row.color);
                    mesh_view.set_point_color (index, color);
                });
                row.remove_requested.connect (() => mesh_view.remove_point (index));
                add_row (row);
            }
            add_button.sensitive = points.length < Gradient.MAX_MESH_POINTS;
            return;
        }

        for (var i = 0; i < steps.length; i++) {
            var index = i;
            var row = new GradientStopRow (steps[i].color, steps[i].position, steps.length > 2);
            row.changed.connect (() => {
                steps[index] = GradientStep () { position = row.position, color = row.color };
                update_preview ();
            });
            row.remove_requested.connect (() => {
                GradientStep[] kept = {};
                for (var j = 0; j < steps.length; j++)
                    if (j != index)
                        kept += steps[j];
                steps = kept;
                rebuild_rows ();
                update_preview ();
            });
            add_row (row);
        }
        add_button.sensitive = steps.length < MAX_STEPS;
    }

    [GtkCallback]
    private void on_add_clicked () {
        if (mesh) {
            mesh_view.add_point ();
            return;
        }
        var sorted = sorted_steps ();
        var position = 0.5;
        var widest = 0.0;
        for (var i = 0; i < sorted.length - 1; i++) {
            var gap = sorted[i + 1].position - sorted[i].position;
            if (gap > widest) {
                widest = gap;
                position = sorted[i].position + gap / 2;
            }
        }
        steps += GradientStep () { position = position, color = "rgb(128,128,128)" };
        rebuild_rows ();
        update_preview ();
    }

    private GradientStep[] sorted_steps () {
        GradientStep[] sorted = steps;
        for (var i = 1; i < sorted.length; i++) {
            var current = sorted[i];
            var j = i - 1;
            for (; j >= 0 && sorted[j].position > current.position; j--)
                sorted[j + 1] = sorted[j];
            sorted[j + 1] = current;
        }
        return sorted;
    }

    private GradientStep[] spaced_steps () {
        var result = sorted_steps ();
        for (var i = 1; i < result.length; i++)
            result[i].position = double.min (1, double.max (result[i].position, result[i - 1].position + MIN_GAP));
        for (var i = result.length - 2; i >= 0; i--)
            result[i].position = double.max (0, double.min (result[i].position, result[i + 1].position - MIN_GAP));
        return result;
    }

    private void update_preview () {
        if (ready && !mesh)
            preview.gradient = new Gradient (type_group.active_name, sorted_steps (), angle_row.value);
    }

    private async void pick_point_color (int index) {
        var color = yield ColorPicker.choose_color (this, mesh_view.point_color (index), false);
        if (color == null)
            return;
        mesh_view.set_point_color (index, color);
        rebuild_rows ();
    }

    [GtkCallback]
    private void on_cancel_clicked () {
        close ();
    }

    [GtkCallback]
    private void on_apply_clicked () {
        if (mesh) {
            applied (mesh_view.gradient.copy ());
        } else {
            applied (new Gradient (type_group.active_name, spaced_steps (), angle_row.value));
        }
        close ();
    }
}
