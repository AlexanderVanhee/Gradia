public class Gd.DrawingToolsGrid : Gtk.Grid {
    private Gtk.ToggleButton[] buttons = new Gtk.ToggleButton[DrawingMode.ALL.length];
    private int current_tool = -1;
    private bool updating = false;

    public signal void tool_changed (ToolLayout layout);

    construct {
        row_spacing = 9;
        column_spacing = 7;
        column_homogeneous = true;
        row_homogeneous = true;

        foreach (var layout in ToolLayout.get_all ()) {
            var button = new Gtk.ToggleButton () {
                icon_name = layout.icon,
                tooltip_text = layout.mode.label (),
                width_request = 40,
                height_request = 40,
                css_classes = { "flat", "circular" }
            };
            ((Gtk.Image) button.get_first_child ()).pixel_size = 18;

            var mode = layout.mode;
            button.toggled.connect (() => on_button_toggled (button, mode));
            buttons[mode] = button;
            attach (button, layout.column, layout.row, 1, 1);
        }

        var stamp = new Gtk.Button.from_icon_name ("face-smile-big-symbolic") {
            tooltip_text = _("Stamp"),
            sensitive = false,
            width_request = 40,
            height_request = 40,
            css_classes = { "flat", "circular" }
        };
        ((Gtk.Image) stamp.get_first_child ()).pixel_size = 18;
        attach (stamp, 5, 0, 1, 1);

        ulong handler = 0;
        handler = realize.connect (() => {
            disconnect (handler);
            var initial = DrawingMode.from_name (Settings.get_default ().draw_mode, DrawingMode.SELECT);
            select_tool (initial);
            current_tool = initial;
            tool_changed (ToolLayout.for_mode (initial));
        });
    }

    private void on_button_toggled (Gtk.ToggleButton button, DrawingMode mode) {
        if (updating)
            return;

        if (button.active) {
            updating = true;
            foreach (var other in buttons)
                if (other != button && other.active)
                    other.active = false;
            updating = false;

            var old_tool = current_tool;
            current_tool = mode;
            Settings.get_default ().draw_mode = mode.to_name ();
            if (old_tool != (int) mode)
                tool_changed (ToolLayout.for_mode (mode));
        } else if (current_tool == (int) mode) {
            updating = true;
            button.active = true;
            updating = false;
        }
    }

    private void select_tool (DrawingMode mode) {
        buttons[mode].active = true;
    }

    public ToolLayout? get_current_tool () {
        return current_tool >= 0 ? ToolLayout.for_mode ((DrawingMode) current_tool) : null;
    }

    public void set_current_tool (DrawingMode mode) {
        select_tool (mode);
    }

    public void set_secondary_highlight_tool (int mode) {
        foreach (var button in buttons) {
            button.add_css_class ("flat");
            button.remove_css_class ("accent");
        }
        if (mode >= 0) {
            buttons[mode].remove_css_class ("flat");
            buttons[mode].add_css_class ("accent");
        }
    }
}
