[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/solid_selector.ui")]
public class Gd.SolidSelector : Adw.PreferencesGroup {
    private const int COLUMNS = 5;

    [GtkChild] private unowned Gtk.Grid color_presets_grid;

    public SolidBackground solid { get; construct; }

    private ColorSwatchButton[] preset_buttons = {};
    private ColorSwatchButton custom_button;
    private Gdk.RGBA? custom_color = null;

    public SolidSelector (SolidBackground solid) {
        Object (solid: solid);
    }

    construct {
        string[,] colors = {
            { "#f66151", _("Red") },
            { "#e66100", _("Orange") },
            { "#f6d32d", _("Yellow") },
            { "#33d17a", _("Green") },
            { "#3584e4", _("Blue") },
            { "#c061cb", _("Purple") },
            { "#ffd1dc", _("Pastel Pink") },
            { "#fff4d1", _("Pastel Yellow") },
            { "#d1ffd1", _("Pastel Green") },
            { "#d1f0ff", _("Pastel Cyan") },
            { "#ffffff", _("White") },
            { "#000000", _("Black") },
            { "#77767b", _("Gray") },
            { "transparent", _("Transparent") }
        };

        var count = colors.length[0];
        for (var i = 0; i < count; i++) {
            var color = Colors.hex_to_rgba (colors[i, 0]);
            var button = new ColorSwatchButton (color, colors[i, 1], 40);
            button.clicked.connect (() => set_color (color));
            color_presets_grid.attach (button, i % COLUMNS, i / COLUMNS, 1, 1);
            preset_buttons += button;
        }

        custom_button = new ColorSwatchButton (null, _("More Colors…"), 40);
        custom_button.clicked.connect (() => pick_custom_color.begin ());
        color_presets_grid.attach (custom_button, count % COLUMNS, count / COLUMNS, 1, 1);

        update_selected_preset ();
    }

    private async void pick_custom_color () {
        var chosen = yield ColorPicker.choose_color (this, { 0.5f, 0.5f, 0.5f, 1 }, true);
        if (chosen == null)
            return;
        custom_color = chosen;
        set_color (chosen);
    }

    private void set_color (Gdk.RGBA color) {
        solid.color = "#%02x%02x%02x".printf ((int) Math.round (color.red * 255), (int) Math.round (color.green * 255),
                                              (int) Math.round (color.blue * 255));
        solid.alpha = color.alpha;
        update_selected_preset ();
        solid.changed ();
    }

    private void update_selected_preset () {
        var current = Colors.hex_to_rgba (solid.color, solid.alpha);
        foreach (var button in preset_buttons)
            button.selected = ColorPicker.colors_match (button.color, current);
        custom_button.selected = custom_color != null && ColorPicker.colors_match (custom_color, current);
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/gradient_selector.ui")]
public class Gd.GradientSelector : Adw.PreferencesGroup {
    [GtkChild] private unowned GradientEditor gradient_editor;
    [GtkChild] private unowned Gtk.Entry angle_entry;
    [GtkChild] private unowned AngleSelector angle_selector;
    [GtkChild] private unowned Adw.ToggleGroup type_group;
    [GtkChild] private unowned GradientPresetButton preset_button;
    [GtkChild] private unowned GradientStepDialogButton step_dialog_button;
    [GtkChild] private unowned Gtk.Box angle_box;
    [GtkChild] private unowned MeshView mesh_view;

    public GradientBackground gradient_background { get; construct; }

    private MeshPoint[] mesh_points = {};
    private double grain = 0;
    private Adw.Animation? mesh_fade = null;

    private bool updating_entry = false;
    private bool updating = false;

    public GradientSelector (GradientBackground background) {
        Object (gradient_background: background);
    }

    construct {
        angle_entry.activate.connect (on_angle_entry_activate);
        gradient_editor.gradient_changed.connect (notify_gradient);

        set_widget_properties_from_gradient (gradient_background.gradient);
        preset_button.gradient_selected.connect ((g) => {
            set_widget_properties_from_gradient (g);
            notify_gradient ();
        });
        step_dialog_button.set_gradient (gradient_background.gradient);
        step_dialog_button.gradient_applied.connect ((g) => {
            set_widget_properties_from_gradient (g);
            notify_gradient ();
        });

        mesh_view.above = type_group;
        var click = new Gtk.GestureClick ();
        click.released.connect (() => {
            if (mesh_view.visible)
                open_mesh_dialog ();
        });
        mesh_view.add_controller (click);

        var edit_button = new Gtk.Button.from_icon_name ("edit-symbolic") { tooltip_text = _("Edit Mesh Gradient") };
        edit_button.add_css_class ("circular");
        edit_button.add_css_class ("osd");
        edit_button.clicked.connect (open_mesh_dialog);
        mesh_view.center_child = edit_button;
    }

    private void open_mesh_dialog () {
        var dialog = new MeshGradientDialog ();
        dialog.set_gradient (gradient_background.gradient);
        dialog.applied.connect ((g) => {
            mesh_points = g.points;
            grain = g.grain;
            notify_gradient ();
        });
        dialog.present (this);
    }

    private void notify_gradient () {
        if (updating)
            return;
        var gradient = new Gradient (type_group.active_name ?? "linear", gradient_editor.get_gradient_data (), angle_selector.angle);
        gradient.points = mesh_points;
        gradient.grain = grain;
        if (gradient.is_mesh && mesh_points.length == 0)
            gradient.points = mesh_points = gradient.mesh_points ();
        mesh_view.set_gradient (gradient);
        gradient_background.gradient = gradient;
        step_dialog_button.set_gradient (gradient);
        gradient_background.changed ();
    }

    private void set_widget_properties_from_gradient (Gradient gradient) {
        updating = true;
        angle_selector.angle = (int) gradient.angle;
        update_angle_entry (angle_selector.angle);
        type_group.active_name = gradient.mode;
        gradient_editor.set_gradient_data (gradient.steps);
        mesh_points = gradient.points;
        grain = gradient.grain;
        mesh_view.set_gradient (gradient);
        updating = false;
    }

    private bool validate_and_set_angle (string text) {
        double angle;
        if (!double.try_parse (text.replace ("°", "").strip (), out angle)) {
            updating_entry = true;
            angle_entry.text = "%d°".printf (angle_selector.angle);
            updating_entry = false;
            return false;
        }
        var clamped = angle.clamp (0, 360);
        angle_selector.angle = (int) clamped;
        if (clamped != angle) {
            updating_entry = true;
            angle_entry.text = "%.0f°".printf (clamped);
            updating_entry = false;
        }
        return true;
    }

    private void on_angle_entry_activate () {
        if (!updating_entry && validate_and_set_angle (angle_entry.text))
            notify_gradient ();
    }

    [GtkCallback]
    private void on_remove_clicked () {
        gradient_editor.remove_selected ();
    }

    [GtkCallback]
    private void on_angle_changed () {
        update_angle_entry (angle_selector.angle);
        notify_gradient ();
    }

    private void update_angle_entry (int angle) {
        if (updating_entry)
            return;
        updating_entry = true;
        angle_entry.text = "%d°".printf (angle);
        updating_entry = false;
    }

    [GtkCallback]
    private void on_toggle_changed () {
        var radial = type_group.active_name == "radial";
        var mesh = type_group.active_name == "mesh";
        angle_selector.sensitive = !radial && !mesh;
        angle_entry.sensitive = !radial;
        angle_box.sensitive = !mesh;
        gradient_editor.sensitive = !mesh;
        step_dialog_button.visible = !mesh;

        mesh_fade?.pause ();
        mesh_fade = new Adw.TimedAnimation (this, mesh_view.visible ? mesh_view.opacity : 0, mesh ? 1 : 0, 200,
                                            new Adw.CallbackAnimationTarget ((value) => {
            mesh_view.visible = value > 0;
            mesh_view.opacity = value;
            angle_selector.opacity = (1 - value) * (radial ? 0.30 : 1);
            angle_box.opacity = 1 - value;
            gradient_editor.opacity = 1 - value;
        }));
        mesh_fade.play ();
        notify_gradient ();
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/image_selector.ui")]
public class Gd.ImageSelector : Adw.PreferencesGroup {
    [GtkChild] private unowned ImagePresetButton preset_button;
    [GtkChild] private unowned Gtk.Picture preview_picture;
    [GtkChild] private unowned Gtk.FileDialog open_image_dialog;
    [GtkChild] private unowned Gtk.FileFilter image_filter;

    public ImageBackground image_background { get; construct; }

    public ImageSelector (ImageBackground background) {
        Object (image_background: background);
    }

    construct {
        image_background.changed.connect (update_preview);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (image_filter);
        open_image_dialog.filters = filters;

        var drop = new Gtk.DropTarget (typeof (File), Gdk.DragAction.COPY);
        drop.drop.connect ((value) => {
            var path = ((File) value.get_object ()).get_path ();
            if (path == null)
                return false;
            load_image.begin (path);
            return true;
        });
        preview_picture.add_controller (drop);

        var click = new Gtk.GestureClick ();
        click.pressed.connect (() => open_dialog.begin ());
        preview_picture.add_controller (click);

        preset_button.image_selected.connect ((path) => load_image.begin (path));
        update_preview ();
    }

    [GtkCallback]
    private void _on_select_clicked () {
        open_dialog.begin ();
    }

    private async void open_dialog () {
        try {
            var file = yield open_image_dialog.open (get_root () as Gtk.Window, null);
            var path = file.get_path ();
            if (path != null)
                yield load_image (path);
        } catch (Error e) {
            debug ("FileDialog cancelled or failed: %s", e.message);
        }
    }

    private async void load_image (string path) {
        Error? error = null;
        new Thread<void> ("load-background", () => {
            try {
                image_background.load_image (path);
            } catch (Error e) {
                error = e;
            }
            Idle.add (load_image.callback);
        });
        yield;

        if (error != null) {
            warning ("Error loading image: %s", error.message);
            return;
        }
        image_background.save_image_copy_async ();
        image_background.changed ();
    }

    private void update_preview () {
        preview_picture.paintable = image_background.texture;
    }
}
