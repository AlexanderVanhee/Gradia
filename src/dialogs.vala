[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/confirm_close_dialog.ui")]
public class Gd.ConfirmCloseDialog : Adw.AlertDialog {
    [GtkChild] private unowned Gtk.CheckButton dont_ask_switch;

    construct {
        var settings = Settings.get_default ();
        dont_ask_switch.active = settings.exit_method == "none";
        dont_ask_switch.toggled.connect (() => {
            settings.exit_method = dont_ask_switch.active ? "none" : "confirm";
        });
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/error_dialog.ui")]
public class Gd.ErrorDialog : Adw.Dialog {
    [GtkChild] private unowned Adw.ToastOverlay toast_overlay;
    [GtkChild] private unowned Gtk.Label title_label;
    [GtkChild] private unowned Gtk.TextView text_view;

    public ErrorDialog (string title, string description) {
        this.title = title;
        title_label.label = title;
        text_view.buffer.text = description;
    }

    public static Adw.Toast create_toast (Gtk.Widget parent, string title, string description) {
        var toast = new Adw.Toast (title) {
            button_label = _("Details"),
            priority = Adw.ToastPriority.HIGH,
            use_markup = false
        };
        toast.button_clicked.connect (() => new ErrorDialog (title, description).present (parent));
        return toast;
    }

    [GtkCallback]
    private void on_copy_clicked () {
        Misc.copy_text_to_clipboard (text_view.buffer.text);
        toast_overlay.add_toast (new Adw.Toast (_("Copied!")) { timeout = 2 });
    }
}

[Compact]
public class Gd.Dialogs {
    public static void present_about_dialog (Gtk.Widget parent) {
        var about = new Adw.AboutDialog () {
            application_name = "Gradia",
            version = Config.VERSION,
            comments = _("Make your images ready for all"),
            website = "https://github.com/AlexanderVanhee/Gradia",
            issue_url = "https://github.com/AlexanderVanhee/Gradia/issues",
            developer_name = "Alexander Vanhee",
            developers = {
                "Alexander Vanhee https://github.com/AlexanderVanhee",
                "tfuxu https://github.com/tfuxu",
            },
            designers = { "drpetrikov https://github.com/drpetrikov" },
            application_icon = Config.APP_ID,
            translator_credits = _("translator-credits"),
            copyright = "Copyright © 2025 Alexander Vanhee",
            license_type = Gtk.License.GPL_3_0
        };
        about.add_acknowledgement_section (_("Code and Design Borrowed from"), {
            "Switcheroo https://apps.gnome.org/en-GB/Converter/",
            "Halftone https://github.com/tfuxu/Halftone",
            "Gradience https://github.com/GradienceTeam/Gradience",
            "Emblem https://apps.gnome.org/en-GB/Emblem/",
            "Builder https://apps.gnome.org/en-GB/Builder/",
        });
        about.add_acknowledgement_section (_("Image Sources"), {
            "GNOME backgrounds https://gitlab.gnome.org/GNOME/gnome-backgrounds",
            "Fruit Basket https://unsplash.com/photos/background-pattern-oWr5S1bO2ak",
            "Codioful https://unsplash.com/@codioful",
        });
        about.present (parent);
    }

    public static async void present_delete_screenshots_dialog (MainWindow window, string[] uris) {
        if (uris.length == 0) {
            window.show_notification (_("No screenshots to delete"));
            return;
        }

        var file_list = new Gtk.ListBox () { selection_mode = Gtk.SelectionMode.NONE };
        file_list.add_css_class ("boxed-list");
        foreach (var uri in uris) {
            var path = File.new_for_uri (uri).get_path () ?? uri;
            var label = new Gtk.Label (Filename.display_basename (path)) {
                xalign = 0, wrap = true, margin_top = 6, margin_bottom = 6, margin_start = 12, margin_end = 12
            };
            file_list.append (new Adw.ActionRow () { child = label });
        }

        var single = uris.length == 1;
        var dialog = new Adw.AlertDialog (
            single ? _("Trash Screenshot?") : _("Trash Screenshots?"),
            single ? _("Are you sure you want to trash the following file?") : _("Are you sure you want to trash the following files?")) {
            close_response = "cancel",
            extra_child = file_list
        };
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("delete", _("Trash"));
        dialog.set_response_appearance ("delete", Adw.ResponseAppearance.DESTRUCTIVE);

        if ((yield dialog.choose (window, null)) == "delete") {
            window.import_manager.delete_screenshots ();
            window.show_notification (single ? _("Screenshot moved to trash") : _("Screenshots moved to trash"));
        }
    }
}
