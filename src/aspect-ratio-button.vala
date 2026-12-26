public class Gd.AspectRatioButton : Gtk.Button {
    private Gtk.Image icon;
    private Gtk.Popover popover;

    construct {
        tooltip_text = _("Aspect Ratio");
        add_css_class ("flat");

        icon = new Gtk.Image.from_icon_name ("aspect-ratio-symbolic");
        child = icon;

        popover = new Gtk.Popover () { position = Gtk.PositionType.TOP };
        popover.set_parent (this);

        var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
            margin_top = 6, margin_bottom = 6, margin_start = 6, margin_end = 6
        };
        add_ratio (vbox, _("Free"), "aspect-ratio-free-symbolic", 0.0);
        add_ratio (vbox, _("Square"), "aspect-ratio-square-symbolic", 1.0);
        add_ratio (vbox, "4:3", "aspect-ratio-4to3-symbolic", 4.0 / 3.0);
        add_ratio (vbox, "3:2", "aspect-ratio-3to2-symbolic", 3.0 / 2.0);
        add_ratio (vbox, "5:4", "aspect-ratio-5to4-symbolic", 5.0 / 4.0);
        add_ratio (vbox, "16:9", "aspect-ratio-16to9-symbolic", 16.0 / 9.0);
        popover.child = vbox;

        clicked.connect (() => popover.popup ());
    }

    private void add_ratio (Gtk.Box box, string label, string icon_name, double ratio) {
        var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12) { halign = Gtk.Align.START };
        hbox.append (new Gtk.Image.from_icon_name (icon_name) { icon_size = Gtk.IconSize.NORMAL });
        hbox.append (new Gtk.Label (label) { halign = Gtk.Align.START });

        var button = new Gtk.Button () { has_frame = false, child = hbox };
        button.clicked.connect (() => {
            icon.icon_name = icon_name;
            activate_action_variant ("win.aspect-ratio-crop", new Variant.double (ratio));
            popover.popdown ();
        });
        box.append (button);
    }

    public override void dispose () {
        if (popover != null) {
            popover.unparent ();
            popover = null;
        }
        base.dispose ();
    }
}
