public class Gd.GradientStepDialogButton : Gtk.Button {
    private Gradient? gradient = null;
    private GradientStepDialog? dialog = null;

    public signal void gradient_applied (Gradient gradient);

    construct {
        icon_name = "edit-symbolic";
        valign = Gtk.Align.CENTER;
        add_css_class ("flat");
        clicked.connect (() => {
            if (gradient == null)
                return;
            if (dialog == null) {
                dialog = new GradientStepDialog ();
                dialog.applied.connect ((g) => {
                    gradient = g;
                    gradient_applied (g);
                });
            }
            dialog.set_gradient (gradient);
            dialog.present (this);
        });
    }

    public void set_gradient (Gradient gradient) {
        this.gradient = gradient;
    }
}

public class Gd.GradientStepRow : Adw.ActionRow {
    private Gtk.ColorDialogButton color_button;
    private Gtk.SpinButton position_spinbutton;
    private Gtk.Button remove_button;

    public signal void changed ();
    public signal void remove_requested ();

    public GradientStepRow (double position, string color) {
        color_button = new Gtk.ColorDialogButton (new Gtk.ColorDialog () { with_alpha = false }) { valign = Gtk.Align.CENTER };
        var rgba = Gdk.RGBA ();
        if (rgba.parse (color)) {
            rgba.alpha = 1;
            color_button.rgba = rgba;
        }
        color_button.notify["rgba"].connect (() => changed ());
        add_prefix (color_button);

        var adjustment = new Gtk.Adjustment (position * 100, 0, 100, 1, 10, 0);
        position_spinbutton = new Gtk.SpinButton (adjustment, 1, 1);
        position_spinbutton.value_changed.connect (() => changed ());

        var position_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        position_box.append (position_spinbutton);

        remove_button = new Gtk.Button.from_icon_name ("user-trash-symbolic");
        remove_button.add_css_class ("destructive-action");
        remove_button.clicked.connect (() => remove_requested ());

        var controls = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { valign = Gtk.Align.CENTER };
        controls.append (position_box);
        controls.append (remove_button);
        add_suffix (controls);
    }

    public double get_position () {
        return position_spinbutton.value / 100.0;
    }

    public string get_color () {
        var value = Value (typeof (Gdk.RGBA));
        color_button.get_property ("rgba", ref value);
        return Colors.rgba_to_rgb_string (*((Gdk.RGBA*) value.get_boxed ()));
    }

    public void update_remove_button_sensitivity (bool can_remove) {
        remove_button.sensitive = can_remove;
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/gradient_step_dialog.ui")]
public class Gd.GradientStepDialog : Adw.Dialog {
    private const int MAX_STEPS = 5;

    [GtkChild] private unowned Gtk.Box preview_box;
    [GtkChild] private unowned Adw.PreferencesGroup steps_group;
    [GtkChild] private unowned Gtk.Button add_step_button;

    private Gradient? gradient = null;
    private string initial_css = "";
    private Gee.ArrayList<GradientStepRow> step_rows = new Gee.ArrayList<GradientStepRow> ();
    private Gtk.CssProvider preview_provider = new Gtk.CssProvider ();

    public signal void applied (Gradient gradient);

    construct {
        preview_box.get_style_context ().add_provider (preview_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 5);
        add_step_button.clicked.connect (on_add_step_clicked);
        closed.connect (on_closed);
    }

    public void set_gradient (Gradient gradient) {
        this.gradient = gradient.copy ();
        initial_css = gradient.to_css ();
        populate_steps ();
        update_preview ();
    }

    private void add_row (double position, string color) {
        var row = new GradientStepRow (position, color);
        row.changed.connect (on_step_changed);
        row.remove_requested.connect (() => {
            if (step_rows.size > 2) {
                steps_group.remove (row);
                step_rows.remove (row);
            }
            on_step_changed ();
        });
        step_rows.add (row);
        steps_group.add (row);
    }

    private void populate_steps () {
        foreach (var row in step_rows)
            steps_group.remove (row);
        step_rows.clear ();
        foreach (var step in gradient.steps)
            add_row (step.position, step.color);
        update_buttons ();
    }

    private void update_buttons () {
        foreach (var row in step_rows)
            row.update_remove_button_sensitivity (step_rows.size > 2);
        add_step_button.sensitive = step_rows.size < MAX_STEPS;
    }

    private void on_step_changed () {
        GradientStep[] steps = {};
        foreach (var row in step_rows)
            steps += GradientStep () { position = row.get_position (), color = row.get_color () };
        sort_steps (steps);
        gradient = new Gradient (gradient.mode, steps, gradient.angle);
        update_preview ();
        update_buttons ();
    }

    private static void sort_steps (GradientStep[] steps) {
        for (var i = 1; i < steps.length; i++) {
            var current = steps[i];
            var j = i - 1;
            while (j >= 0 && steps[j].position > current.position) {
                steps[j + 1] = steps[j];
                j--;
            }
            steps[j + 1] = current;
        }
    }

    private void on_add_step_clicked () {
        if (step_rows.size >= MAX_STEPS)
            return;

        var new_position = 0.5;
        if (step_rows.size >= 2) {
            var positions = new double[step_rows.size];
            for (var i = 0; i < step_rows.size; i++)
                positions[i] = step_rows[i].get_position ();
            for (var i = 1; i < positions.length; i++) {
                var current = positions[i];
                var j = i - 1;
                while (j >= 0 && positions[j] > current) {
                    positions[j + 1] = positions[j];
                    j--;
                }
                positions[j + 1] = current;
            }
            for (var i = 0; i < positions.length - 1; i++) {
                var gap = positions[i + 1] - positions[i];
                if (gap > 0.1) {
                    new_position = positions[i] + gap / 2;
                    break;
                }
            }
        }
        add_row (new_position, "rgb(128,128,128)");
        on_step_changed ();
    }

    private void update_preview () {
        if (gradient != null)
            preview_provider.load_from_string (".gradient-preview { background-image: %s; }".printf (gradient.to_css ()));
    }

    private void on_closed () {
        if (gradient == null || gradient.to_css () == initial_css)
            return;
        ensure_minimum_spacing ();
        applied (gradient);
    }

    private void ensure_minimum_spacing (double min_gap = 0.18) {
        GradientStep[] steps = gradient.steps;
        sort_steps (steps);
        if (steps.length < 2)
            return;

        for (var i = 1; i < steps.length; i++) {
            if (steps[i].position - steps[i - 1].position < min_gap)
                steps[i].position = steps[i - 1].position + min_gap;
            if (steps[i].position > 1.0)
                steps[i].position = 1.0;
        }
        for (var i = steps.length - 2; i >= 0; i--) {
            if (steps[i + 1].position - steps[i].position < min_gap)
                steps[i].position = double.max (0.0, steps[i + 1].position - min_gap);
        }
        gradient = new Gradient (gradient.mode, steps, gradient.angle);
    }
}
