[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/ocr_model_page.ui")]
public class Gd.OCRModelPage : Adw.NavigationPage {
    private class Row : Adw.ActionRow {
        public OCRModel model;
    }

    [GtkChild] private unowned Gtk.ListBox models_list;
    [GtkChild] private unowned Gtk.SearchEntry search_entry;
    [GtkChild] private unowned Gtk.Stack models_stack;

    private weak Adw.PreferencesDialog preferences;
    private int matches;

    public OCRModelPage (Adw.PreferencesDialog preferences, bool can_pop = true) {
        this.preferences = preferences;
        this.can_pop = can_pop;

        foreach (var installed in new bool[] { true, false })
            foreach (var model in OCR.get_default ().models)
                if ((model.folder != null) == installed)
                    models_list.append (build_row (model));

        models_list.set_filter_func ((row) => {
            var query = search_entry.text.strip ().down ();
            var model = ((Row) row).model;
            var visible = query in model.name.down () || query in model.code;
            if (visible)
                matches++;
            return visible;
        });
        search_entry.search_changed.connect (() => {
            matches = 0;
            models_list.invalidate_filter ();
            models_stack.visible_child_name = matches > 0 ? "list" : "empty";
        });
    }

    private Row build_row (OCRModel model) {
        var row = new Row () { model = model, title = model.name, subtitle = format_size ((uint64) model.size) };
        var button = new Gtk.Button () { valign = Gtk.Align.CENTER };
        var check = new Gtk.Image.from_icon_name ("object-select-symbolic") { margin_end = 10 };
        check.add_css_class ("success");
        row.add_suffix (button);
        row.add_suffix (check);
        show_state (model, button, check);

        button.clicked.connect (() => {
            if (model.folder == null) {
                download.begin (model, button, check);
            } else {
                OCR.get_default ().remove (model);
                show_state (model, button, check);
            }
        });
        return row;
    }

    private static void show_state (OCRModel model, Gtk.Button button, Gtk.Image check) {
        var installed = model.folder != null;
        check.visible = installed;
        button.visible = !installed || model.folder == OCR.get_default ().user_folder;
        button.icon_name = installed ? "user-trash-symbolic" : "folder-download-symbolic";
        button.tooltip_text = installed ? _("Delete Model") : _("Download Model");
        button.css_classes = installed ? new string[] { "flat", "destructive-action" } : new string[] { "flat" };
    }

    private async void download (OCRModel model, Gtk.Button button, Gtk.Image check) {
        button.sensitive = false;
        button.child = new Adw.Spinner ();
        try {
            yield OCR.get_default ().download (model);
            preferences?.add_toast (new Adw.Toast (_("Downloaded '%s' Successfully").printf (model.name)) { timeout = 3 });
        } catch (Error e) {
            warning ("Download failed: %s", e.message);
            preferences?.add_toast (ErrorDialog.create_toast (button, _("Failed to Download '%s'").printf (model.name), e.message));
        }
        button.sensitive = true;
        show_state (model, button, check);
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/ocr_dialog.ui")]
public class Gd.OCRDialog : Adw.Dialog {
    public static async void run (Gdk.Texture image, Gtk.Widget? parent, bool auto_copy = false) {
        SourceFunc resume = run.callback;
        if (!OCR.get_default ().has_models ()) {
            var prefs = new Adw.PreferencesDialog () { content_width = 600, content_height = 500, title = _("OCR Language Models") };
            prefs.push_subpage (new OCRModelPage (prefs, false));
            prefs.closed.connect (() => resume ());
            prefs.present (parent);
            yield;
            if (!OCR.get_default ().has_models ())
                return;
        }
        var dialog = new OCRDialog (image, auto_copy);
        dialog.closed.connect (() => resume ());
        dialog.present (parent);
        yield;
    }

    [GtkChild] private unowned Gtk.Label ocr_text_view;
    [GtkChild] private unowned Gtk.Stack ocr_stack;
    [GtkChild] private unowned Adw.StatusPage error_page;
    [GtkChild] private unowned Adw.ToastOverlay toast_overlay;
    [GtkChild] private unowned Gtk.MenuButton language_button;
    [GtkChild] private unowned Adw.WindowTitle window_title;

    private Gdk.Texture image;
    private bool auto_copy;
    private OCRModel? model;
    private uint run_id;

    public string language {
        owned get { return model?.code ?? ""; }
        set {
            var found = OCR.get_default ().find (value);
            if (found?.folder == null || found == model)
                return;
            model = found;
            language_button.label = found.name;
            Settings.get_default ().trained_data = found.code;
            recognize.begin ();
        }
    }

    private OCRDialog (Gdk.Texture image, bool auto_copy) {
        this.image = image;
        this.auto_copy = auto_copy;
        if (auto_copy)
            window_title.subtitle = "";

        var menu = new Menu ();
        string? first = null;
        foreach (var model in OCR.get_default ().models) {
            if (model.folder != null) {
                menu.append (model.name, "ocr.language::" + model.code);
                if (first == null)
                    first = model.code;
            }
        }
        language_button.menu_model = menu;
        var actions = new SimpleActionGroup ();
        actions.add_action (new PropertyAction ("language", this, "language"));
        insert_action_group ("ocr", actions);
        var saved = OCR.get_default ().find (Settings.get_default ().trained_data);
        language = saved?.folder != null ? saved.code : first;
    }

    private async void recognize () {
        var id = ++run_id;
        ocr_stack.visible_child_name = "loading";
        try {
            var text = yield OCR.get_default ().recognize (image, model);
            if (id != run_id)
                return;
            ocr_text_view.label = text;
            ocr_stack.visible_child_name = text == "" ? "no-text" : "text";
            if (auto_copy && text != "")
                copy_text ();
        } catch (Error e) {
            if (id != run_id)
                return;
            error_page.description = e.message;
            ocr_stack.visible_child_name = "error";
        }
    }

    [GtkCallback]
    private void copy_text () {
        Misc.copy_text_to_clipboard (ocr_text_view.label);
        toast_overlay.add_toast (new Adw.Toast (_("Copied!")) { timeout = 1 });
    }
}
