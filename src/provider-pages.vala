namespace Gd.Http {
    private Soup.Session? session;

    public async Bytes fetch (string url) throws Error {
        session = session ?? new Soup.Session ();
        var message = new Soup.Message ("GET", url);
        var bytes = yield session.send_and_read_async (message, Priority.DEFAULT, null);
        if (message.status_code != Soup.Status.OK)
            throw new IOError.FAILED ("HTTP error status %u", message.status_code);
        return bytes;
    }

    public async void load_icon (Gtk.Picture picture, string url, int size) {
        try {
            if (url == "")
                throw new IOError.INVALID_ARGUMENT ("No icon");
            picture.paintable = yield ImageIO.load_bytes_async (yield fetch (url), size, size, picture);
        } catch (Error e) {
            warning ("Failed to load image from %s: %s", url, e.message);
            picture.paintable = Gtk.IconTheme.get_for_display (picture.get_display ())
                .lookup_icon ("image-missing-symbolic", null, size, 1, Gtk.TextDirection.NONE, 0);
        }
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/provider_list_page.ui")]
public class Gd.ProviderListPage : Adw.NavigationPage {
    [GtkChild] private unowned Adw.ViewStack view_stack;
    [GtkChild] private unowned Adw.PreferencesGroup providers_group;
    [GtkChild] private unowned Adw.PreferencesGroup error_group;
    [GtkChild] private unowned Adw.StatusPage error_status;

    private weak Adw.PreferencesDialog preferences_dialog;

    public signal void selected ();

    public ProviderListPage (Adw.PreferencesDialog preferences_dialog, bool can_pop = true) {
        this.preferences_dialog = preferences_dialog;
        this.can_pop = can_pop;
        view_stack.visible_child_name = "loading";
        load_providers.begin ();
    }

    private async void load_providers () {
        var url = "https://gradia.alexandervanhee.be/upload-providers/%s.json".printf (Config.RELEASE_VER);
        try {
            var providers = Misc.parse_json_object ((string) (yield Http.fetch (url)).get_data ());
            if (providers == null)
                throw new IOError.INVALID_DATA ("Invalid providers data");
            foreach (var id in providers.get_members ())
                providers_group.add (create_provider_row (id, providers.get_object_member (id)));
        } catch (Error e) {
            warning ("Failed to load providers data from %s: %s", url, e.message);
            error_status.description = e.message;
            error_group.visible = true;
            providers_group.description = null;
        }
        providers_group.add (create_custom_provider_row ());
        view_stack.visible_child_name = "content";
    }

    private void open (ProviderPage page) {
        page.chosen.connect ((name, command) => {
            var settings = Settings.get_default ();
            settings.provider_name = name;
            settings.custom_export_command = command;
            preferences_dialog.pop_subpage ();
            selected ();
        });
        preferences_dialog.push_subpage (page);
    }

    private Adw.ActionRow create_provider_row (string id, Json.Object data) {
        var row = new Adw.ActionRow () {
            title = data.get_string_member_with_default ("name", id),
            subtitle = data.get_string_member_with_default ("description", ""),
            activatable = true
        };
        var picture = new Gtk.Picture () { content_fit = Gtk.ContentFit.SCALE_DOWN, width_request = 32, height_request = 32 };
        Http.load_icon.begin (picture, data.get_string_member_with_default ("icon_url", ""), 32);
        row.add_prefix (picture);
        row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        row.activated.connect (() => open (new ProviderDetailPage (data)));
        return row;
    }

    private Adw.ActionRow create_custom_provider_row () {
        var row = new Adw.ActionRow () {
            title = _("_Custom Provider"),
            subtitle = _("Create your own custom upload command"),
            activatable = true,
            use_underline = true
        };
        var icon = new Gtk.Image.from_icon_name ("engineering-symbolic") { valign = Gtk.Align.CENTER };
        icon.add_css_class ("symbolic-circular");
        row.add_prefix (icon);
        row.add_suffix (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        row.activated.connect (() => open (new CustomProviderPage ()));
        return row;
    }
}

public abstract class Gd.ProviderPage : Adw.NavigationPage {
    public signal void chosen (string name, string command);
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/provider_detail_page.ui")]
public class Gd.ProviderDetailPage : ProviderPage {
    [GtkChild] private unowned Gtk.Label title_label;
    [GtkChild] private unowned Gtk.Label subtitle_label;
    [GtkChild] private unowned Gtk.Picture provider_picture;
    [GtkChild] private unowned Adw.PreferencesGroup details_group;
    [GtkChild] private unowned Adw.ActionRow homepage_row;
    [GtkChild] private unowned Adw.ActionRow tos_row;
    [GtkChild] private unowned Adw.PreferencesGroup features_group;
    [GtkChild] private unowned Adw.PreferencesGroup command_group;
    [GtkChild] private unowned Gtk.Label command_label;

    private string provider_name;
    private string command;

    public ProviderDetailPage (Json.Object data) {
        provider_name = title = title_label.label = data.get_string_member_with_default ("name", "");
        command = command_label.label = data.get_string_member_with_default ("upload_command", "");
        command_group.visible = command != "";
        subtitle_label.label = data.get_string_member_with_default ("description", "");
        details_group.description = data.get_string_member_with_default ("details", "");
        Http.load_icon.begin (provider_picture, data.get_string_member_with_default ("icon_url", ""), 64);
        show_link (homepage_row, data.get_string_member_with_default ("homepage_url", ""));
        show_link (tos_row, data.get_string_member_with_default ("tos_url", ""));

        var features = data.get_member ("features");
        if (features == null || features.get_node_type () != Json.NodeType.ARRAY)
            return;
        foreach (var node in features.get_array ().get_elements ()) {
            var feature = node.get_object ();
            var row = new Adw.ActionRow () { title = feature.get_string_member_with_default ("text", "") };
            row.add_prefix (feature_icon (feature.get_string_member_with_default ("type", "")));
            features_group.add (row);
        }
    }

    private static Gtk.Image feature_icon (string type) {
        switch (type) {
        case "positive":
            return new Gtk.Image.from_icon_name ("object-select-symbolic") { css_classes = { "success" } };
        case "negative":
            return new Gtk.Image.from_icon_name ("dialog-error-symbolic") { css_classes = { "error" } };
        default:
            return new Gtk.Image.from_icon_name ("dialog-information-symbolic") { css_classes = { "info" } };
        }
    }

    private static void show_link (Adw.ActionRow row, string url) {
        row.subtitle = url;
        row.visible = url != "";
    }

    [GtkCallback]
    private void _on_select_provider () {
        chosen (provider_name, command);
    }

    [GtkCallback]
    private void _on_link_activated (Adw.ActionRow row) {
        var url = row.subtitle;
        if (url != null && url != "")
            new Gtk.UriLauncher (url).launch.begin (get_root () as Gtk.Window, null);
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/custom_provider_page.ui")]
public class Gd.CustomProviderPage : ProviderPage {
    private const string ORIGINAL_TEXT = "echo $1";

    [GtkChild] private unowned Gtk.Button custom_save_button;
    [GtkChild] private unowned GtkSource.View source_view;

    construct {
        var buffer = (GtkSource.Buffer) source_view.buffer;
        buffer.language = GtkSource.LanguageManager.get_default ().get_language ("sh");
        buffer.text = ORIGINAL_TEXT;
        Adw.StyleManager.get_default ().bind_property ("dark", buffer, "style-scheme", BindingFlags.SYNC_CREATE, (b, from, ref to) => {
            to.set_object (GtkSource.StyleSchemeManager.get_default ().get_scheme (from.get_boolean () ? "Adwaita-dark" : "Adwaita"));
            return true;
        });
        buffer.changed.connect (update_save_button_sensitivity);
    }

    private void update_save_button_sensitivity () {
        var text = source_view.buffer.text.strip ();
        custom_save_button.sensitive = text != ORIGINAL_TEXT && text != "";
    }

    [GtkCallback]
    private void _on_save_custom_provider () {
        chosen (_("Custom"), source_view.buffer.text);
    }
}
