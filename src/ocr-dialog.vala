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

    public static async void present_standalone (Gtk.Widget? parent) {
        SourceFunc resume = present_standalone.callback;
        var prefs = new Adw.PreferencesDialog () { content_width = 600, content_height = 500, title = _("OCR Language Models") };
        prefs.push_subpage (new OCRModelPage (prefs, false));
        prefs.closed.connect (() => resume ());
        prefs.present (parent);
        yield;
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
            preferences?.add_toast (new Adw.Toast (_("Failed to Download '%s'").printf (model.name)) { timeout = 5 });
        }
        button.sensitive = true;
        show_state (model, button, check);
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/ocr_dialog.ui")]
public class Gd.OCRDialog : Adw.Dialog {
    public static async void run (Gdk.Texture image, Gtk.Widget? parent, bool auto_copy = false) {
        SourceFunc resume = run.callback;
        var codes = yield QrScan.run (image);
        if (!OCR.get_default ().has_models () && codes.length == 0) {
            yield OCRModelPage.present_standalone (parent);
            if (!OCR.get_default ().has_models ())
                return;
        }
        var dialog = new OCRDialog (image, codes, auto_copy);
        dialog.closed.connect (() => resume ());
        dialog.present (parent);
        yield;
    }

    [GtkChild] private unowned Gtk.Label ocr_text_view;
    [GtkChild] private unowned Gtk.Stack ocr_stack;
    [GtkChild] private unowned Gtk.Button qr_button;
    [GtkChild] private unowned Adw.NavigationView navigation_view;
    [GtkChild] private unowned Adw.NavigationPage qr_page;
    [GtkChild] private unowned Adw.StatusPage qr_status_page;
    [GtkChild] private unowned Gtk.Button open_code_button;
    [GtkChild] private unowned Adw.StatusPage no_text_page;
    [GtkChild] private unowned Adw.StatusPage error_page;
    [GtkChild] private unowned Adw.ToastOverlay toast_overlay;
    [GtkChild] private unowned Gtk.MenuButton language_button;
    [GtkChild] private unowned Adw.WindowTitle window_title;

    private Gdk.Texture image;
    private string[] codes;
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

    private OCRDialog (Gdk.Texture image, string[] codes, bool auto_copy) {
        this.image = image;
        this.codes = codes;
        this.auto_copy = auto_copy;
        if (auto_copy)
            window_title.subtitle = "";

        if (codes.length > 0)
            setup_qr_page ();
        else if (QrScan.AVAILABLE)
            no_text_page.title = _("No Text or QR Codes Found");

        var installed = OCR.get_default ().installed_models ();
        if (installed.length == 0) {
            navigation_view.replace ({ qr_page });
            if (auto_copy)
                copy_codes ();
            return;
        }

        var menu = new Menu ();
        foreach (var model in installed)
            menu.append (model.name, "ocr.language::" + model.code);
        language_button.menu_model = menu;
        var actions = new SimpleActionGroup ();
        actions.add_action (new PropertyAction ("language", this, "language"));
        insert_action_group ("ocr", actions);
        var saved = OCR.get_default ().find (Settings.get_default ().trained_data);
        language = saved?.folder != null ? saved.code : installed[0].code;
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
            else if (auto_copy && codes.length > 0)
                copy_codes ();
        } catch (Error e) {
            if (id != run_id)
                return;
            error_page.description = e.message;
            ocr_stack.visible_child_name = "error";
        }
    }

    private void setup_qr_page () {
        qr_button.visible = true;
        no_text_page.description = null;
        qr_page.title = qr_status_page.title = ngettext ("QR Code", "QR Codes", codes.length);
        if (codes.length == 1) {
            qr_status_page.description = Markup.escape_text (codes[0]);
            open_code_button.visible = is_link (codes[0]);
            return;
        }
        var list = new Gtk.ListBox () { selection_mode = Gtk.SelectionMode.NONE, valign = Gtk.Align.START };
        list.add_css_class ("boxed-list");
        foreach (var code in codes)
            list.append (build_code_row (code));
        qr_status_page.child = new Adw.Clamp () { child = list, maximum_size = 500, tightening_threshold = 400 };
    }

    private Adw.ActionRow build_code_row (string code) {
        var row = new Adw.ActionRow () { use_markup = false, title = code };
        add_row_button (row, "edit-copy-symbolic", _("Copy")).clicked.connect (() => copy (code));
        if (is_link (code))
            add_row_button (row, "adw-external-link-symbolic", _("Open Link")).clicked.connect (() => open_link (code));
        return row;
    }

    private static Gtk.Button add_row_button (Adw.ActionRow row, string icon_name, string tooltip) {
        var button = new Gtk.Button.from_icon_name (icon_name) { valign = Gtk.Align.CENTER, tooltip_text = tooltip };
        button.add_css_class ("flat");
        row.add_suffix (button);
        row.activatable_widget = button;
        return button;
    }

    private static bool is_link (string code) {
        var scheme = Uri.peek_scheme (code);
        return scheme == "https" || scheme == "http";
    }

    private void open_link (string link) {
        new Gtk.UriLauncher (link).launch.begin (get_root () as Gtk.Window, null);
    }

    [GtkCallback]
    private void open_first_code () {
        open_link (codes[0]);
    }

    [GtkCallback]
    private void copy_codes () {
        copy (string.joinv ("\n", codes));
    }

    [GtkCallback]
    private void copy_text () {
        copy (ocr_text_view.label);
    }

    private void copy (string text) {
        Misc.copy_text_to_clipboard (text);
        toast_overlay.add_toast (new Adw.Toast (_("Copied!")) { timeout = 1 });
    }
}
