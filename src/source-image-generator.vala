public class Gd.ResizableContainer : Gtk.Box {
    private const int SNIPPET_DEFAULT_WIDTH = 600;
    private const int SNIPPET_MIN_WIDTH = 150;
    private const int SNIPPET_MAX_WIDTH = 1200;

    private Gtk.Box content_box;
    private int initial_width = SNIPPET_DEFAULT_WIDTH;

    construct {
        orientation = Gtk.Orientation.HORIZONTAL;
        halign = Gtk.Align.CENTER;
        valign = Gtk.Align.START;

        content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        content_box.set_size_request (SNIPPET_DEFAULT_WIDTH, -1);

        var handle = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { cursor = new Gdk.Cursor.from_name ("ew-resize", null) };
        handle.set_size_request (10, -1);
        handle.add_css_class ("resize-handle");
        handle.append (new Gtk.Separator (Gtk.Orientation.VERTICAL) { valign = Gtk.Align.FILL, opacity = 0 });

        var drag = new Gtk.GestureDrag () { button = 1 };
        drag.drag_begin.connect (() => initial_width = content_box.get_width ());
        drag.drag_update.connect ((offset_x, offset_y) => {
            content_box.set_size_request (((int) (initial_width + offset_x)).clamp (SNIPPET_MIN_WIDTH, SNIPPET_MAX_WIDTH), -1);
        });
        handle.add_controller (drag);

        append (content_box);
        append (handle);
    }

    public void set_child_widget (Gtk.Widget? widget) {
        var child = content_box.get_first_child ();
        if (child != null)
            content_box.remove (child);
        if (widget != null)
            content_box.append (widget);
    }
}

public class Gd.SnippetTitleBar : Adw.Bin {
    private Gdk.RGBA background;
    private Gdk.RGBA line;
    private bool colored = false;

    public SnippetTitleBar (Gtk.Widget header_bar) {
        header_bar.margin_bottom = 1;
        child = header_bar;
        add_css_class ("snippet-title-bar");
    }

    public void set_colors (Gdk.RGBA background, Gdk.RGBA foreground) {
        clear_colors ();
        colored = true;
        this.background = background;
        line = foreground;
        line.alpha *= 0.1f;
        var brightness = 0.299 * foreground.red + 0.587 * foreground.green + 0.114 * foreground.blue;
        add_css_class (brightness > 0.5 ? "dark" : "light");
    }

    public void clear_colors () {
        colored = false;
        remove_css_class ("light");
        remove_css_class ("dark");
        queue_draw ();
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        if (colored) {
            snapshot.append_color (background, Graphene.Rect ().init (0, 0, get_width (), get_height ()));
            snapshot.append_color (line, Graphene.Rect ().init (0, get_height () - 1, get_width (), 1));
        }
        base.snapshot (snapshot);
    }
}

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/image_generator_window.ui")]
public class Gd.SourceImageGeneratorWindow : Adw.Window {
    private const string[] STYLE_SCHEMES = {
        "Adwaita", "classic", "cobalt-light", "kate", "solarized-light", "tango",
        "Adwaita-dark", "classic-dark", "cobalt", "kate-dark", "oblivion", "solarized-dark",
        "clone-of-ubuntu", "builder-dark", "vscode-dark"
    };
    private const int EXPORT_PADDING = 24;
    private const float EXPORT_SCALE = 2;
    private const float EXPORT_RADIUS = 12;

    [GtkChild] private unowned Gtk.Button export_button;
    [GtkChild] private unowned Gtk.ScrolledWindow scroller;
    [GtkChild] private unowned Gtk.DropDown language_dropdown;
    [GtkChild] private unowned Gtk.Popover style_scheme_popover;
    [GtkChild] private unowned Gtk.FlowBox style_scheme_flowbox;
    [GtkChild] private unowned Gtk.Label style_scheme_label;
    [GtkChild] private unowned Gtk.Switch fake_window_button;
    [GtkChild] private unowned Gtk.Switch line_numbers_button;

    public signal void exported (Gdk.Texture texture);

    private ResizableContainer resizable_container;
    private GtkSource.View source_view;
    private GtkSource.Buffer source_buffer;
    private string[] languages;
    private string current_scheme_id;
    private HashTable<string, GtkSource.StyleSchemePreview> previews = new HashTable<string, GtkSource.StyleSchemePreview> (str_hash, str_equal);

    private Gtk.Box? fake_window;
    private SnippetTitleBar? title_bar;
    private Gtk.Entry? title_entry;

    public SourceImageGeneratorWindow (Gtk.Window parent) {
        Object (title: _("Source Snippets"), modal: true, transient_for: parent);

        var settings = Settings.get_default ();
        current_scheme_id = settings.source_snippet_style_scheme;

        setup_source_view ();
        setup_language_dropdown ();
        setup_style_scheme_flowbox ();

        fake_window_button.active = true;
        line_numbers_button.active = true;
        settings.bind ("source-snippet-show-frame", fake_window_button, "active");
        settings.bind ("source-snippet-show-line-numbers", line_numbers_button, "active");
        update_view_mode ();
        update_line_numbers ();

        export_button.clicked.connect (on_export_clicked);
        fake_window_button.notify["active"].connect (update_view_mode);
        line_numbers_button.notify["active"].connect (update_line_numbers);

        var shortcuts = new Gtk.ShortcutController ();
        shortcuts.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("Escape"),
                                                  Gtk.ShortcutAction.parse_string ("action(window.close)")));
        add_controller (shortcuts);
    }

    static construct {
        GtkSource.init ();
    }

    private void setup_source_view () {
        source_buffer = new GtkSource.Buffer (null) { highlight_matching_brackets = false, highlight_syntax = true };
        source_view = new GtkSource.View.with_buffer (source_buffer) {
            top_margin = 10, right_margin = 10, left_margin = 10, bottom_margin = 10,
            valign = Gtk.Align.START, monospace = true, wrap_mode = Gtk.WrapMode.WORD_CHAR, show_line_numbers = true
        };

        resizable_container = new ResizableContainer ();
        scroller.child = resizable_container;

        var settings = Settings.get_default ();
        source_buffer.text = settings.source_snippet_code_text;
        var scheme = get_current_scheme ();
        if (scheme != null)
            source_buffer.style_scheme = scheme;
        source_buffer.changed.connect (() => settings.source_snippet_code_text = source_buffer.text);
    }

    private void setup_language_dropdown () {
        var manager = GtkSource.LanguageManager.get_default ();
        var ids = new Gee.ArrayList<string> ();
        foreach (var id in manager.get_language_ids ())
            ids.add (id);
        ids.sort ();
        languages = ids.to_array ();

        language_dropdown.model = new Gtk.StringList (languages);
        language_dropdown.expression = new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string");

        var initial = Settings.get_default ().source_snippet_language;
        for (var i = 0; i < languages.length; i++) {
            if (languages[i] == initial) {
                language_dropdown.selected = i;
                source_buffer.language = manager.get_language (initial);
            }
        }

        language_dropdown.notify["selected"].connect (() => {
            var index = language_dropdown.selected;
            if (index < languages.length) {
                source_buffer.language = manager.get_language (languages[index]);
                Settings.get_default ().source_snippet_language = languages[index];
            }
        });
    }

    private void setup_style_scheme_flowbox () {
        var manager = GtkSource.StyleSchemeManager.get_default ();
        manager.append_search_path ("resource:///be/alexandervanhee/gradia/source-styles");

        foreach (var id in STYLE_SCHEMES) {
            var scheme = manager.get_scheme (id);
            if (scheme == null)
                continue;
            var preview = new GtkSource.StyleSchemePreview (scheme) { valign = Gtk.Align.START, hexpand = true, vexpand = false };
            var child = new Gtk.FlowBoxChild () { valign = Gtk.Align.START, child = preview };
            style_scheme_flowbox.append (child);
            previews[id] = preview;
            if (id == current_scheme_id) {
                preview.selected = true;
                style_scheme_label.label = scheme.name;
            }
            var scheme_id = id;
            preview.activate.connect (() => on_style_scheme_selected (scheme_id));
        }
    }

    private GtkSource.StyleScheme? get_current_scheme () {
        if (current_scheme_id == null || current_scheme_id == "")
            return null;
        var manager = GtkSource.StyleSchemeManager.get_default ();
        manager.append_search_path ("resource:///be/alexandervanhee/gradia/source-styles");
        return manager.get_scheme (current_scheme_id);
    }

    private void on_style_scheme_selected (string scheme_id) {
        current_scheme_id = scheme_id;
        Settings.get_default ().source_snippet_style_scheme = scheme_id;
        previews.foreach ((id, preview) => preview.selected = id == scheme_id);

        var scheme = get_current_scheme ();
        if (scheme != null) {
            source_buffer.style_scheme = scheme;
            update_header_colors (scheme);
            style_scheme_label.label = scheme.name;
        }
        style_scheme_popover.popdown ();
    }

    private static void unparent_from_box (Gtk.Widget widget) {
        var parent = widget.get_parent ();
        if (parent is Gtk.Box)
            ((Gtk.Box) parent).remove (widget);
        else if (parent is Gtk.Frame)
            ((Gtk.Frame) parent).child = null;
    }

    private Gtk.Frame create_card_frame () {
        var frame = new Gtk.Frame (null) { valign = Gtk.Align.START, margin_top = 12 };
        frame.add_css_class ("window-border");
        frame.add_css_class ("card");
        return frame;
    }

    private Gtk.Widget create_fake_window () {
        var frame = create_card_frame ();
        fake_window = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        fake_window.add_css_class ("adw-window");

        var header_bar = new Adw.HeaderBar ();
        header_bar.add_css_class ("flat");

        title_entry = new Gtk.Entry () {
            xalign = 0.5f, focus_on_click = false, halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER,
            width_chars = 45, max_length = 100, has_frame = false,
            text = Settings.get_default ().source_snippet_title
        };
        title_entry.add_css_class ("title");
        title_entry.add_css_class ("title-entry");
        title_entry.changed.connect (() => Settings.get_default ().source_snippet_title = title_entry.text);
        header_bar.title_widget = title_entry;

        var source_container = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        source_container.append (source_view);

        title_bar = new SnippetTitleBar (header_bar);
        fake_window.append (title_bar);
        fake_window.append (source_container);
        frame.child = fake_window;
        return frame;
    }

    private void update_header_colors (GtkSource.StyleScheme scheme) {
        if (title_bar == null || title_entry == null)
            return;

        string? background = null, foreground = null;
        scheme.get_style ("text")?.get ("background", out background, "foreground", out foreground);
        var back = Gdk.RGBA ();
        var fore = Gdk.RGBA ();
        var attributes = new Pango.AttrList ();
        if (background != null && foreground != null && back.parse (background) && fore.parse (foreground)) {
            title_bar.set_colors (back, fore);
            attributes.insert (Pango.attr_foreground_new ((uint16) (fore.red * 65535), (uint16) (fore.green * 65535),
                                                          (uint16) (fore.blue * 65535)));
        } else {
            title_bar.clear_colors ();
        }
        title_entry.attributes = attributes;
    }

    private void destroy_fake_window () {
        fake_window = null;
        title_bar = null;
        title_entry = null;
    }

    private void update_view_mode () {
        resizable_container.set_child_widget (null);
        unparent_from_box (source_view);
        destroy_fake_window ();

        if (fake_window_button.active) {
            resizable_container.set_child_widget (create_fake_window ());
            var scheme = get_current_scheme ();
            if (scheme != null)
                update_header_colors (scheme);
        } else {
            var frame = create_card_frame ();
            frame.child = source_view;
            resizable_container.set_child_widget (frame);
        }
    }

    private void update_line_numbers () {
        source_view.show_line_numbers = line_numbers_button.active;
    }

    private Gtk.Widget get_export_widget () {
        return fake_window_button.active && fake_window != null ? (Gtk.Widget) fake_window : source_view;
    }

    private void on_export_clicked () {
        var widget = get_export_widget ();
        set_focus (null);
        source_view.add_css_class ("no-highlights");
        title_entry?.add_css_class ("no-highlights");

        Timeout.add (50, () => {
            try {
                exported (render_snippet (widget));
            } catch (Error e) {
                warning ("Failed to export source snippet: %s", e.message);
            }
            close ();
            return Source.REMOVE;
        });
    }

    private Gdk.Texture render_snippet (Gtk.Widget widget) throws Error {
        var width = widget.get_width ();
        var height = widget.get_height ();

        var snapshot = new Gtk.Snapshot ();
        snapshot.scale (EXPORT_SCALE, EXPORT_SCALE);
        snapshot.translate ({ EXPORT_PADDING, EXPORT_PADDING });
        var rounded = Gsk.RoundedRect ();
        rounded.init_from_rect (Graphene.Rect ().init (0, 0, width, height), EXPORT_RADIUS);
        snapshot.push_rounded_clip (rounded);
        new Gtk.WidgetPaintable (widget).snapshot (snapshot, width, height);
        snapshot.pop ();

        var node = snapshot.free_to_node ();
        if (node == null)
            throw new IOError.FAILED ("Nothing to export");

        var bounds = Graphene.Rect ().init (0, 0, (width + EXPORT_PADDING * 2) * EXPORT_SCALE, (height + EXPORT_PADDING * 2) * EXPORT_SCALE);
        return get_native ().get_renderer ().render_texture (node, bounds);
    }
}
