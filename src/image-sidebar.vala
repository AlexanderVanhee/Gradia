[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/image_sidebar.ui")]
public class Gd.ImageSidebar : Adw.Bin {
    [GtkChild] public unowned DrawingToolsGroup drawing_tools_group;
    [GtkChild] private unowned Adw.PreferencesGroup background_selector_group;
    [GtkChild] private unowned Adw.PreferencesGroup canvas_options_group;
    [GtkChild] private unowned Gtk.Adjustment padding_adjustment;
    [GtkChild] private unowned Adw.ActionRow corner_radius_row;
    [GtkChild] private unowned Adw.ActionRow shadow_strength_row;
    [GtkChild] private unowned Gtk.Adjustment corner_radius_adjustment;
    [GtkChild] private unowned Gtk.Scale shadow_strength_scale;
    [GtkChild] private unowned Gtk.Scale corner_radius_scale;
    [GtkChild] private unowned Gtk.Scale padding_scale;
    [GtkChild] private unowned Gtk.Label padding_value;
    [GtkChild] private unowned Gtk.Label corner_radius_value;
    [GtkChild] private unowned Gtk.Label shadow_strength_value;
    [GtkChild] private unowned Adw.SwitchRow auto_balance_toggle;
    [GtkChild] public unowned Adw.ActionRow filename_row;
    [GtkChild] public unowned Adw.ActionRow location_row;
    [GtkChild] public unowned Gtk.Stack share_stack;
    [GtkChild] public unowned Adw.ActionRow processed_size_row;
    [GtkChild] private unowned AspectRatioSelector aspect_ratio_selector;
    [GtkChild] private unowned Adw.PreferencesGroup image_options_group;

    public BackgroundSelector background_selector { get; private set; }

    public signal void picture_changed ();

    private ToolOption? picture;
    private bool showing_picture;

    construct {
        background_selector = new BackgroundSelector ();
        background_selector_group.add (background_selector);

        Misc.disable_wheel (corner_radius_scale);
        Misc.disable_wheel (shadow_strength_scale);
        Misc.disable_wheel (padding_scale);

        var settings = Settings.get_default ();
        settings.bind ("image-padding", padding_adjustment, "value");
        corner_radius_adjustment.value = settings.image_corner_radius;
        shadow_strength_scale.adjustment.value = settings.image_shadow_strength;
        corner_radius_adjustment.value_changed.connect (() => {
            var value = (int) corner_radius_adjustment.value;
            if (picture != null)
                picture.corner_radius = value;
            else if (!showing_picture)
                settings.image_corner_radius = value;
            picture_changed ();
        });
        shadow_strength_scale.adjustment.value_changed.connect (() => {
            var value = (int) shadow_strength_scale.adjustment.value;
            if (picture != null)
                picture.shadow_strength = value;
            else if (!showing_picture)
                settings.image_shadow_strength = value;
            picture_changed ();
        });
        auto_balance_toggle.active = settings.image_auto_balance;
        auto_balance_toggle.notify["active"].connect (() => {
            if (picture != null)
                picture.auto_balance = auto_balance_toggle.active;
            else if (!showing_picture)
                settings.image_auto_balance = auto_balance_toggle.active;
            picture_changed ();
        });
        show_value (padding_adjustment, padding_value);
        show_value (corner_radius_adjustment, corner_radius_value);
        show_value (shadow_strength_scale.adjustment, shadow_strength_value);
        aspect_ratio_selector.set_ratio (settings.image_aspect_ratio);

        background_selector.notify["current-mode"].connect (update_selective_visibility);
        update_selective_visibility ();
    }

    [GtkCallback (name = "_on_aspect_ratio_changed")]
    private void on_aspect_ratio_changed (AspectRatioSelector selector, string ratio) {
        Settings.get_default ().image_aspect_ratio = ratio;
    }

    private static void show_value (Gtk.Adjustment adjustment, Gtk.Label label) {
        label.label = "%d".printf ((int) Math.round (adjustment.value));
        adjustment.value_changed.connect (() => label.label = "%d".printf ((int) Math.round (adjustment.value)));
    }

    public void edit_picture (ToolOption? option) {
        var settings = Settings.get_default ();
        picture = null;
        showing_picture = true;
        corner_radius_adjustment.value = option != null ? option.corner_radius : settings.image_corner_radius;
        shadow_strength_scale.adjustment.value = option != null ? option.shadow_strength : settings.image_shadow_strength;
        auto_balance_toggle.active = option != null ? option.auto_balance : settings.image_auto_balance;
        showing_picture = false;
        picture = option;
        if (option != null)
            image_options_group.add_css_class ("editing-picture");
        else
            image_options_group.remove_css_class ("editing-picture");
        update_selective_visibility ();
    }

    private void update_selective_visibility () {
        var disabled = background_selector.current_mode == "none";
        var editing = picture != null;
        canvas_options_group.visible = !disabled;
        corner_radius_row.visible = editing || !disabled;
        shadow_strength_row.visible = editing || !disabled;
    }

    public void set_drawing_mode (DrawingMode mode) {
        drawing_tools_group.set_current_tool (mode);
    }
}
