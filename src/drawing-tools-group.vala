[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/drawing_tools_group.ui")]
public class Gd.DrawingToolsGroup : Gtk.Box {
    [GtkChild] private unowned Gtk.Scale size_scale;
    [GtkChild] private unowned QuickColorPicker color_picker;
    [GtkChild] private unowned Gtk.Stack extra_stack;
    [GtkChild] private unowned Gtk.Revealer extra_stack_revealer;
    [GtkChild] private unowned SimpleColorPicker fill_0;
    [GtkChild] private unowned SimpleColorPicker fill_2;
    [GtkChild] private unowned SimpleColorPicker outline_2;
    [GtkChild] private unowned DrawingToolsGrid drawing_tools_grid;
    [GtkChild] private unowned FontDropdown font_dropdown;
    [GtkChild] private unowned Gtk.DropDown line_style_dropdown;

    private ToolOptionsManager tool_manager = new ToolOptionsManager ();
    private ToolLayout? current_tool_layout = null;
    private ToolOption? current_tool_option = null;
    private bool updating_ui = false;
    private double scroll_accum = 0.0;

    private bool is_temp_editing = false;
    private ToolOption? temp_editing_tool_option = null;
    private ToolLayout? temp_editing_tool_layout = null;

    construct {
        ulong handler = 0;
        handler = realize.connect (() => {
            disconnect (handler);
            var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES);
            scroll.scroll.connect (on_scroll);
            window.image_bin.add_controller (scroll);
            overlay.selection_changed.connect (on_overlay_selected_changed);
        });
    }

    private MainWindow window {
        get { return (MainWindow) get_root (); }
    }

    private DrawingOverlay overlay {
        get { return window.drawing_overlay; }
    }

    private ToolOption? active_tool_option () {
        return is_temp_editing ? temp_editing_tool_option : current_tool_option;
    }

    private ToolLayout? active_tool_layout () {
        return is_temp_editing ? temp_editing_tool_layout : current_tool_layout;
    }

    private void apply_changes () {
        if (is_temp_editing)
            overlay.queue_draw ();
        else if (current_tool_option != null)
            overlay.set_tool_option (current_tool_option);
    }

    [GtkCallback]
    private void on_tool_changed (DrawingToolsGrid grid, ToolLayout layout) {
        overlay.selected_action = null;
        overlay.queue_draw ();
        current_tool_layout = layout;
        current_tool_option = tool_manager.get_tool (layout.mode);
        update_ui_for_tool (layout, current_tool_option);
        apply_changes ();
    }

    private void update_ui_for_tool (ToolLayout layout, ToolOption option) {
        updating_ui = true;

        size_scale.sensitive = layout.has_scale;
        color_picker.sensitive = layout.has_primary_color;
        extra_stack.visible_child_name = layout.shown_stack;
        extra_stack_revealer.reveal_child = layout.shown_stack != "empty";

        color_picker.set_color_list (layout.primary_color_list);
        foreach (var picker in secondary_pickers ())
            picker.set_color_list (layout.secondary_color_list);

        if (layout.has_scale)
            size_scale.set_value (option.size);
        if (layout.has_primary_color)
            color_picker.color = option.primary_color;

        foreach (var picker in fill_pickers ())
            picker.color = option.fill_color;
        outline_2.color = option.border_color;
        font_dropdown.font = option.font;
        line_style_dropdown.selected = option.line_style;
        update_arrow_icon ();

        updating_ui = false;
    }

    private void update_arrow_icon () {
        var option = active_tool_option ();
        if (option == null || option.mode != DrawingMode.ARROW)
            option = tool_manager.get_tool (DrawingMode.ARROW);
        drawing_tools_grid.set_tool_icon (DrawingMode.ARROW, option.line_style.icon_name ());
    }

    private SimpleColorPicker[] fill_pickers () {
        return { fill_0, fill_2 };
    }

    private SimpleColorPicker[] secondary_pickers () {
        return { fill_0, fill_2, outline_2 };
    }

    private bool on_scroll (Gtk.EventControllerScroll controller, double dx, double dy) {
        var option = active_tool_option ();
        if (option == null || !size_scale.sensitive)
            return Gdk.EVENT_PROPAGATE;

        var modifiers = controller.get_current_event_state ();
        var is_zoomed = window.image_bin.get_zoom_level () != 1;
        var should_adjust = (Gdk.ModifierType.SHIFT_MASK in modifiers && Gdk.ModifierType.CONTROL_MASK in modifiers) || !is_zoomed;
        if (!should_adjust)
            return Gdk.EVENT_PROPAGATE;
        if (dy == 0)
            return Gdk.EVENT_PROPAGATE;

        const double STEP_UNIT = 0.35;
        scroll_accum += dy > 0 ? -STEP_UNIT : STEP_UNIT;
        var delta = (int) scroll_accum;
        if (delta != 0) {
            scroll_accum -= delta;
            var adjustment = size_scale.adjustment;
            var new_size = (option.size + delta).clamp ((int) adjustment.lower, (int) adjustment.upper);
            if (new_size != option.size) {
                option.size = new_size;
                size_scale.set_value (new_size);
                apply_changes ();
            }
        }
        return Gdk.EVENT_STOP;
    }

    [GtkCallback]
    private void on_fill_color_changed (SimpleColorPicker button, Gdk.RGBA color) {
        if (updating_ui)
            return;
        var option = active_tool_option ();
        if (option == null)
            return;
        option.fill_color = color;
        foreach (var picker in fill_pickers ())
            picker.color = color;
        apply_changes ();
    }

    [GtkCallback]
    private void on_outline_color_changed (SimpleColorPicker button, Gdk.RGBA color) {
        if (updating_ui)
            return;
        var option = active_tool_option ();
        if (option == null)
            return;
        option.border_color = color;
        outline_2.color = color;
        apply_changes ();
    }

    [GtkCallback]
    private void on_size_scale_changed (Gtk.Adjustment adjustment) {
        if (updating_ui)
            return;
        var option = active_tool_option ();
        if (option == null)
            return;
        option.size = (int) adjustment.value;
        apply_changes ();
    }

    [GtkCallback]
    private void on_primary_color_changed (QuickColorPicker picker, Gdk.RGBA color) {
        if (updating_ui)
            return;
        var option = active_tool_option ();
        var layout = active_tool_layout ();
        if (option == null || layout == null)
            return;

        if (layout.match_primary_to_secondary) {
            var fill = fill_0.palette_color (picker.selected_index);
            if (fill != null) {
                option.fill_color = fill;
                foreach (var fill_picker in fill_pickers ())
                    fill_picker.color = fill;
            }
            option.border_color = { 0, 0, 0, 0 };
            outline_2.color = option.border_color;
        }

        option.primary_color = color;
        apply_changes ();
    }

    [GtkCallback]
    private void on_font_changed () {
        if (updating_ui)
            return;
        var option = active_tool_option ();
        if (option == null)
            return;
        option.font = font_dropdown.font;
        apply_changes ();
    }

    [GtkCallback]
    private void on_line_style_changed () {
        if (updating_ui)
            return;
        var option = active_tool_option ();
        if (option == null)
            return;
        option.line_style = (LineStyle) line_style_dropdown.selected;
        update_arrow_icon ();
        apply_changes ();
    }

    public ToolOption? get_current_tool () {
        return current_tool_layout != null ? tool_manager.get_tool (current_tool_layout.mode) : null;
    }

    public void set_current_tool (DrawingMode mode) {
        if (is_temp_editing)
            return;
        drawing_tools_grid.set_current_tool (mode);
        current_tool_layout = ToolLayout.for_mode (mode);
        if (current_tool_layout != null) {
            current_tool_option = tool_manager.get_tool (mode);
            update_ui_for_tool (current_tool_layout, current_tool_option);
            apply_changes ();
        }
    }

    private void on_overlay_selected_changed (ToolOption? option) {
        if (option != null)
            enter_temp_editing_mode (option);
        else
            exit_temp_editing_mode ();
    }

    private void enter_temp_editing_mode (ToolOption option) {
        is_temp_editing = true;
        temp_editing_tool_option = option;
        temp_editing_tool_layout = ToolLayout.for_mode (option.mode);
        if (temp_editing_tool_layout != null)
            update_ui_for_tool (temp_editing_tool_layout, option);
        drawing_tools_grid.set_secondary_highlight_tool (option.mode);
    }

    private void exit_temp_editing_mode () {
        if (!is_temp_editing)
            return;
        is_temp_editing = false;
        temp_editing_tool_option = null;
        temp_editing_tool_layout = null;
        drawing_tools_grid.set_secondary_highlight_tool (-1);
        if (current_tool_layout != null && current_tool_option != null)
            update_ui_for_tool (current_tool_layout, current_tool_option);
    }
}
