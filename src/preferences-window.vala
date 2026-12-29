[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/preferences_window.ui")]
public class Gd.PreferencesWindow : Adw.PreferencesDialog {
    private const string[] EXIT_METHODS = { "confirm", "copy", "none" };

    [GtkChild] private unowned Adw.SwitchRow background_switch;
    [GtkChild] private unowned Adw.SwitchRow overlay_switch;
    [GtkChild] private unowned Adw.SwitchRow delete_screenshot_switch;
    [GtkChild] private unowned Adw.SwitchRow overwrite_screenshot_switch;
    [GtkChild] private unowned Adw.SwitchRow close_after_copy_switch;
    [GtkChild] private unowned Adw.SwitchRow confirm_upload_switch;
    [GtkChild] private unowned Adw.ComboRow save_format_combo;
    [GtkChild] private unowned Gtk.Label provider_name;
    [GtkChild] private unowned Adw.ComboRow exiting_combo;
    [GtkChild] private unowned Gtk.Label folder_label;

    public bool ocr_enabled { get; default = Config.OCR_ENABLED; }

    construct {
        var settings = Settings.get_default ();

        var formats = AppConstants.supported_export_formats ();
        string[] format_names = {};
        foreach (var format in formats)
            format_names += format.shortname;
        save_format_combo.model = new Gtk.StringList (format_names);
        settings.bind_property ("export-format", save_format_combo, "selected", BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL,
            (b, from, ref to) => {
                for (var i = 0; i < formats.length; i++)
                    if (formats[i].id == from.get_string ())
                        to.set_uint (i);
                return true;
            },
            (b, from, ref to) => {
                var index = from.get_uint ();
                if (index >= formats.length)
                    return false;
                to.set_string (formats[index].id);
                return true;
            });

        settings.bind_property ("exit-method", exiting_combo, "selected", BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL,
            (b, from, ref to) => {
                for (var i = 0; i < EXIT_METHODS.length; i++)
                    if (EXIT_METHODS[i] == from.get_string ())
                        to.set_uint (i);
                return true;
            },
            (b, from, ref to) => {
                var index = from.get_uint ();
                if (index >= EXIT_METHODS.length)
                    return false;
                to.set_string (EXIT_METHODS[index]);
                return true;
            });

        settings.bind_property ("provider-name", provider_name, "label", BindingFlags.SYNC_CREATE, (b, from, ref to) => {
            var name = from.get_string ();
            to.set_string (name != "" ? name : _("None Selected"));
            return true;
        });
        settings.bind_property ("screenshot-folder", folder_label, "label", BindingFlags.SYNC_CREATE, (b, from, ref to) => {
            var folder = from.get_string ();
            to.set_string (Path.get_basename (folder != "" ? folder : "Screenshots"));
            return true;
        });

        settings.bind ("trash-screenshots-on-close", delete_screenshot_switch, "active");
        settings.bind ("show-export-confirm-dialog", confirm_upload_switch, "active");
        settings.bind ("overwrite-screenshot", overwrite_screenshot_switch, "active");
        settings.bind ("close-after-copy", close_after_copy_switch, "active");
        settings.bind ("run-in-background", background_switch, "active");
        settings.bind ("overlay-shortcut", overlay_switch, "active");
        background_switch.notify["active"].connect (() => update_shortcuts.begin (background_switch.active));
        overlay_switch.notify["active"].connect (() => update_shortcuts.begin (overlay_switch.active));
    }

    private async void update_shortcuts (bool switched_on) {
        if (!yield request_background ())
            background_switch.active = overlay_switch.active = false;
        else if (switched_on)
            yield request_screenshot_permission ();
        yield App.update_daemon ();
    }

    private async bool request_background () {
        var command = App.daemon_command ();
        var enabled = command.length > 1;
        var snap_data = Environment.get_variable ("SNAP_USER_DATA");
        if (snap_data != null) {
            var dir = Path.build_filename (snap_data, ".config", "autostart");
            var file = Path.build_filename (dir, "gradia-background.desktop");
            try {
                if (enabled) {
                    DirUtils.create_with_parents (dir, 0755);
                    FileUtils.set_contents (file, "[Desktop Entry]\nType=Application\nName=Gradia\nExec=%s\n".printf (string.joinv (" ", command)));
                } else {
                    FileUtils.remove (file);
                }
            } catch (FileError e) {
                warning ("Could not update the background setting: %s", e.message);
            }
            return true;
        }
        var commandline = new GenericArray<weak string> ();
        foreach (unowned var arg in command)
            commandline.add (arg);
        try {
            var granted = yield new Xdp.Portal ().request_background (Xdp.parent_new_gtk ((Gtk.Window) get_root ()),
                                                                      _("Take screenshots with a keyboard shortcut"), commandline,
                                                                      enabled ? Xdp.BackgroundFlags.AUTOSTART : Xdp.BackgroundFlags.NONE, null);
            return granted || !enabled;
        } catch (Error e) {
            warning ("Background request failed: %s", e.message);
            return true;
        }
    }

    private async void request_screenshot_permission () {
        try {
            var uri = yield new Xdp.Portal ().take_screenshot (Xdp.parent_new_gtk ((Gtk.Window) get_root ()),
                                                               Xdp.ScreenshotFlags.NONE, null);
            if (uri != null)
                yield File.new_for_uri (uri).delete_async (Priority.DEFAULT, null);
        } catch (Error e) {
            warning ("Screenshot permission request failed: %s", e.message);
        }
    }

    [GtkCallback]
    private void on_choose_provider_clicked () {
        var providers = new ProviderListPage (this);
        providers.selected.connect (() => pop_subpage ());
        push_subpage (providers);
    }

    [GtkCallback]
    private void on_folder_row_clicked () {
        choose_folder.begin ();
    }

    private async void choose_folder () {
        try {
            var path = (yield new Gtk.FileDialog ().select_folder (get_root () as Gtk.Window, null))?.get_path ();
            if (path != null)
                Settings.get_default ().screenshot_folder = path;
        } catch (Error e) {
        }
    }

    [GtkCallback]
    private void on_manage_language_models_clicked () {
        push_subpage (new OCRModelPage (this));
    }
}
