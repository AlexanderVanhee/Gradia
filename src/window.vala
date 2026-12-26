public delegate void Gd.ToastCallback ();

[GtkTemplate (ui = "/be/alexandervanhee/gradia/ui/main_window.ui")]
public class Gd.MainWindow : Adw.ApplicationWindow {
    private const int SIDEBAR_WIDTH = 300;
    private const string PAGE_IMAGE = "image";
    private const string PAGE_LOADING = "loading";
    private const uint RENDERER_DELAY = 250;
    private const uint IMAGE_WAIT = 200;

    [GtkChild] private unowned Adw.ToastOverlay toast_overlay;
    [GtkChild] private unowned Adw.ToolbarView toolbar_view;
    [GtkChild] private unowned Adw.Bin welcome_page;
    [GtkChild] private unowned Gtk.Stack main_stack;
    [GtkChild] private unowned Adw.OverlaySplitView split_view;
    [GtkChild] private unowned Adw.Breakpoint breakpoint;

    private LoadedImage? _image;
    public LoadedImage? image {
        get { return _image; }
    }
    public bool show_close_confirmation { get; set; default = false; }
    public bool image_ready { get; private set; default = false; }
    public bool loading { get; set; default = false; }
    private bool uploading = false;

    public Composition composition { get; private set; }
    public ImageStack image_bin { get; private set; }
    public ImageSidebar sidebar { get; private set; }
    public ExportManager export_manager { get; private set; }
    public ImportManager import_manager { get; private set; }
    private WelcomePage? welcome_content;

    private HashTable<string, string> entry_disabled_actions = new HashTable<string, string> (str_hash, str_equal);

    public DrawingOverlay drawing_overlay {
        get { return image_bin.drawing_overlay; }
    }

    private App app {
        get { return (App) application; }
    }

    public MainWindow (App app, string? file_path = null, string? start_screenshot = null) {
        Object (application: app);

        setup_actions ();
        setup_accelerator_handling ();

        if (file_path != null)
            import_manager.open (File.new_for_path (file_path));

        if (start_screenshot != null) {
            import_manager.open_screenshot (File.new_for_path (start_screenshot));
        } else if (file_path == null) {
            show_welcome_page ();
        }
    }

    private void show_welcome_page () {
        if (welcome_content == null) {
            welcome_content = new WelcomePage ();
            welcome_page.child = welcome_content;
        }
        main_stack.visible_child = welcome_page;
    }

    construct {
        if (Config.BUILD_TYPE == "debug")
            add_css_class ("devel");

        composition = new Composition ();
        export_manager = new ExportManager (this);
        import_manager = new ImportManager (this);

        setup_image_stack ();
        setup_sidebar ();
        bind_composition ();

        split_view.sidebar = sidebar;
        split_view.content = image_bin;
        image_bin.stack.hexpand = true;
        sidebar.hexpand = false;

        close_request.connect (on_close_request);
    }

    private void setup_image_stack () {
        image_bin = new ImageStack ();
        image_bin.picture.paintable = composition;
        breakpoint.add_setter (image_bin, "compact", true);
    }

    private void setup_sidebar () {
        sidebar = new ImageSidebar () { visible = false };
        sidebar.set_size_request (SIDEBAR_WIDTH, -1);
    }

    private void bind_composition () {
        var settings = Settings.get_default ();
        settings.bind ("image-padding", composition, "padding", SettingsBindFlags.GET);
        settings.bind ("image-corner-radius", composition, "corner-radius", SettingsBindFlags.GET);
        settings.bind ("image-shadow-strength", composition, "shadow-strength", SettingsBindFlags.GET);
        settings.bind ("image-auto-balance", composition, "auto-balance", SettingsBindFlags.GET);
        drawing_overlay.selection_changed.connect (() => sidebar.edit_picture (drawing_overlay.selected_picture));
        sidebar.picture_changed.connect (() => drawing_overlay.queue_draw ());
        settings.bind ("image-aspect-ratio", composition, "aspect-ratio", SettingsBindFlags.GET);

        var selector = sidebar.background_selector;
        selector.bind_property ("current-background", composition, "background", BindingFlags.SYNC_CREATE);
        selector.bind_property ("current-mode", composition, "frame-enabled", BindingFlags.SYNC_CREATE,
                                (b, from, ref to) => {
                                    to.set_boolean (from.get_string () != "none");
                                    return true;
                                });
        composition.frame_progress = composition.frame_enabled ? 1 : 0;
        var frame_animation = new Adw.TimedAnimation (this, 0, 1, 300,
                                                      new Adw.PropertyAnimationTarget (composition, "frame-progress")) {
            easing = Adw.Easing.EASE_OUT_CUBIC
        };
        composition.notify["frame-enabled"].connect (() => {
            frame_animation.pause ();
            frame_animation.value_from = composition.frame_progress;
            frame_animation.value_to = composition.frame_enabled ? 1 : 0;
            frame_animation.play ();
        });

        var ratio_animation = new Adw.TimedAnimation (this, 0, 1, 300,
                                                      new Adw.PropertyAnimationTarget (composition, "ratio-progress")) {
            easing = Adw.Easing.EASE_OUT_CUBIC
        };
        composition.notify["aspect-ratio"].connect (() => {
            composition.ratio_progress = 0;
            ratio_animation.play ();
        });

        composition.changed.connect (() => {
            int rw = 0, rh = 0;
            var resolution = composition.frame_enabled && AspectRatio.parse_resolution (composition.aspect_ratio, out rw, out rh);
            sidebar.processed_size_row.subtitle = "%d×%d".printf (resolution ? rw : composition.output_width,
                                                                  resolution ? rh : composition.output_height);
        });
    }

    private SimpleAction create_action (string name, owned ActionCallback callback, string[]? shortcuts = null,
                                        bool enabled = true, string? vt = null, bool disable_on_entry_focus = false) {
        var action = new SimpleAction (name, vt != null ? new VariantType (vt) : null);
        action.activate.connect ((param) => callback (param));
        action.set_enabled (enabled);
        add_action (action);
        if (shortcuts != null) {
            app.set_accels_for_action ("win." + name, shortcuts);
            if (disable_on_entry_focus)
                entry_disabled_actions[name] = string.joinv ("\n", shortcuts);
        }
        return action;
    }

    public delegate void ActionCallback (Variant? param);

    private void next_pen_style () {
        var options = drawing_overlay.options;
        if (options.mode != DrawingMode.PEN)
            return;
        options.pen_style = options.pen_style.next ();
        show_notification (options.pen_style.label ());
    }

    private void setup_actions () {
        create_action ("about", () => Dialogs.present_about_dialog (this));
        create_action ("donate", () => new Gtk.UriLauncher ("https://ko-fi.com/alexandervanhee").launch.begin (this, null));
        create_action ("quit", () => close (), { "<primary>q", "<primary>w" });

        create_action ("open", () => import_manager.open_file_dialog.begin (), { "<Primary>o" });
        create_action ("add-image", () => import_manager.add_image_dialog.begin ());
        create_action ("create-source-image", () => open_source_generator (), { "<Primary>p" });
        create_action ("paste", () => {
            if (drawing_overlay.paste_selection ())
                return;
            if (drawing_overlay.has_canvas)
                drawing_overlay.paste_clipboard_image.begin ();
            else
                import_manager.load_from_clipboard.begin ();
        }, { "<Primary>v" }, true, null, true);
        create_action ("screenshot", () => import_manager.take_screenshot (), { "<Primary>a" });
        create_action ("open-path", (p) => import_manager.open (File.new_for_path (p.get_string ())), null, true, "s");

        create_action ("del-selected", () => drawing_overlay.remove_selected_action (), { "Delete" }, true, null, true);
        create_action ("cut-selection", () => drawing_overlay.cut_selection (), { "<Primary>x" }, true, null, true);
        create_action ("copy-selection", () => {
            if (!drawing_overlay.copy_selection () && ((SimpleAction) lookup_action ("copy")).get_enabled ())
                export_manager.copy_to_clipboard ();
        }, { "<Primary>c" }, true, null, true);

        create_action ("open-folder", () => open_loaded_image_folder (), null, false);
        create_action ("save", () => export_manager.save_to_file.begin (), { "<Primary>s" }, false);
        create_action ("copy", () => export_manager.copy_to_clipboard (), null, false);
        create_action ("command", () => request_upload (), { "<Primary>m" });

        create_action ("aspect-ratio-crop", (p) => image_bin.set_aspect_ratio (p.get_double ()), null, true, "d");
        create_action ("crop", () => image_bin.on_toggle_crop (), { "<Primary>r" });
        create_action ("crop-back", () => image_bin.crop_back ());
        create_action ("escape", () => {
            if (image_bin.crop_enabled)
                image_bin.crop_back ();
            else
                drawing_overlay.deselect ();
        }, { "Escape" }, true, null, true);
        create_action ("reset-crop", () => image_bin.reset_crop_selection (), { "<Primary><Shift>r" });
        create_action ("sidebar-shown", (p) => split_view.show_sidebar = p.get_boolean (), null, true, "b");
        create_action ("toggle-sidebar", () => split_view.show_sidebar = !split_view.show_sidebar, { "F9" });
        create_action ("next-pen-style", () => next_pen_style (), { "F5" });

        var ocr = new SimpleAction ("ocr", null);
        ocr.set_enabled (OCR.is_available ());
        ocr.activate.connect (() => on_ocr.begin ());
        add_action (ocr);

        create_action ("zoom-in", () => image_bin.zoom_in (), { "<Control>plus", "<Control>equal", "<Control>KP_Add" });
        create_action ("zoom-out", () => image_bin.zoom_out (), { "<Control>minus", "<Control>KP_Subtract" });
        create_action ("reset-zoom", () => image_bin.reset_zoom (), { "<Control>0", "<Control>KP_0" });
        create_action ("pan-left", () => image_bin.pan (50, 0), { "<Control>Left" });
        create_action ("pan-right", () => image_bin.pan (-50, 0), { "<Control>Right" });
        create_action ("pan-up", () => image_bin.pan (0, 50), { "<Control>Up" });
        create_action ("pan-down", () => image_bin.pan (0, -50), { "<Control>Down" });

        foreach (var mode in DrawingMode.ALL) {
            var m = mode;
            create_action ("set-drawing-mode-" + mode.to_name ().down (), () => sidebar.set_drawing_mode (m),
                           mode.shortcuts (), true, null, true);
        }

        var undo = create_action ("undo", () => drawing_overlay.undo (), { "<Primary>z" }, true, null, true);
        var redo = create_action ("redo", () => drawing_overlay.redo (), { "<Primary><Shift>z" }, true, null, true);
        drawing_overlay.history.bind_property ("can-undo", undo, "enabled", BindingFlags.SYNC_CREATE);
        drawing_overlay.history.bind_property ("can-redo", redo, "enabled", BindingFlags.SYNC_CREATE);
        var clear = create_action ("clear", () => drawing_overlay.clear_all (), null, false);
        drawing_overlay.history.changed.connect (() => clear.set_enabled (drawing_overlay.can_clear));
        create_action ("draw-mode", (p) => drawing_overlay.set_drawing_mode (DrawingMode.from_name (p.get_string ())), null, true, "s");

        create_action ("delete-screenshots", () => Dialogs.present_delete_screenshots_dialog.begin (this, import_manager.get_screenshot_uris ()),
                       { "<Primary><Shift>d" }, false);
        create_action ("preferences", () => new PreferencesWindow ().present (this), { "<primary>comma" });
    }

    private void setup_accelerator_handling () {
        notify["focus-widget"].connect (update_entry_accels);
        drawing_overlay.notify["text-editing"].connect (update_entry_accels);
    }

    private void update_entry_accels () {
        var widget = get_focus ();
        var editable = widget is Gtk.Editable && ((Gtk.Editable) widget).editable || widget is Gtk.TextView
                       || drawing_overlay.text_editing;
        entry_disabled_actions.foreach ((name, shortcuts) => {
            app.set_accels_for_action ("win." + name, editable ? new string[0] : shortcuts.split ("\n"));
        });
    }

    private SourceImageGeneratorWindow? generator_window;

    private void open_source_generator () {
        if (generator_window != null && generator_window.visible) {
            generator_window.present ();
            return;
        }
        generator_window = new SourceImageGeneratorWindow (this);
        generator_window.exported.connect ((texture) => import_manager.open_texture (texture, ImageOrigin.GENERATED));
        generator_window.close_request.connect (() => {
            generator_window = null;
            return false;
        });
        generator_window.present ();
    }

    private async void on_ocr () {
        if (image == null)
            return;
        Gdk.Texture texture;
        if (image_bin.crop_overlay.has_crop ()) {
            try {
                texture = yield export_manager.render (false);
            } catch (Error e) {
                warning ("Failed to render image for OCR: %s", e.message);
                return;
            }
        } else {
            texture = image.texture;
        }
        OCRDialog.run.begin (texture, this);
    }

    private bool on_close_request () {
        var settings = Settings.get_default ();
        switch (settings.exit_method) {
        case "confirm":
            if (show_close_confirmation) {
                confirm_close.begin ();
                break;
            }
            finalize_close (false);
            break;
        case "copy":
            finalize_close (true);
            break;
        default:
            finalize_close (false);
            break;
        }
        return true;
    }

    private async void confirm_close () {
        var response = yield new ConfirmCloseDialog ().choose (this, null);
        if (response == "close")
            finalize_close (false);
        else if (response == "copy")
            finalize_close (true);
    }

    private void finalize_close (bool copy) {
        var settings = Settings.get_default ();
        if (settings.trash_screenshots_on_close)
            import_manager.delete_screenshots ();

        if (!copy)
            hide ();

        var save = !settings.trash_screenshots_on_close && settings.overwrite_screenshot;
        if (image_ready) {
            export_manager.close_handler.begin (copy, save, () => on_close_finished ());
        } else {
            on_close_finished ();
        }
    }

    private void on_close_finished () {
        hide ();
        Timeout.add (1000, () => {
            destroy ();
            return Source.REMOVE;
        });
    }

    public void set_image (LoadedImage image, bool copy_after_processing = false) {
        _image = image;
        drawing_overlay.clear_drawing ();
        image_bin.reset_crop_selection (true);
        sidebar.filename_row.subtitle = image.get_proper_name ();
        sidebar.location_row.subtitle = image.get_proper_folder ();
        if (welcome_content != null)
            welcome_content.recent_picker.visible = false;

        composition.load (image);
        image_bin.on_image_loaded ();
        show_editor (PAGE_IMAGE);

        finish_image.begin (image, copy_after_processing);
        set_export_ready (true);
        ((SimpleAction) lookup_action ("open-folder")).set_enabled (image.has_proper_folder ());
    }

    private async void finish_image (LoadedImage image, bool copy) {
        if (!image.uploaded) {
            Timeout.add (RENDERER_DELAY, finish_image.callback);
            yield;
            yield image.upload ();
            composition.invalidate_contents ();
            drawing_overlay.queue_draw ();
        }
        if (copy && image == this.image)
            export_manager.copy_to_clipboard (true);
    }

    public void wait_for_image () {
        var waiting = true;
        var timeout = Timeout.add (IMAGE_WAIT, () => waiting = false);
        while (waiting && (loading || (composition.background as ImageBackground)?.loading == true))
            MainContext.default ().iteration (true);
        if (waiting)
            Source.remove (timeout);
    }

    private void show_editor (string page) {
        image_bin.stack.visible_child_name = page;
        main_stack.visible_child_name = "main";
        show_close_confirmation = true;
        image_bin.stack.add_css_class ("view");
        sidebar.visible = true;
        toolbar_view.top_bar_style = Adw.ToolbarStyle.RAISED;
    }

    public void show_loading_state () {
        show_editor (PAGE_LOADING);
    }

    public void cancel_loading_state () {
        image_bin.stack.visible_child_name = PAGE_IMAGE;
        if (image == null)
            show_welcome_page ();
    }

    private void set_export_ready (bool enabled) {
        image_ready = true;
        foreach (var name in new string[] { "save", "copy" })
            ((SimpleAction) lookup_action (name)).set_enabled (enabled);
        update_upload_enabled ();
    }

    public void set_uploading (bool active) {
        uploading = active;
        sidebar.share_stack.visible_child_name = active ? "spinner" : "icon";
        update_upload_enabled ();
    }

    private void update_upload_enabled () {
        ((SimpleAction) lookup_action ("command")).set_enabled (image_ready && !uploading);
    }

    private Adw.Toast? progress_toast;

    public void show_progress (string message) {
        progress_toast?.dismiss ();
        progress_toast = new Adw.Toast (message) { timeout = 0 };
        toast_overlay.add_toast (progress_toast);
    }

    public void show_notification (string message, string? action_label = null, owned ToastCallback? callback = null) {
        progress_toast?.dismiss ();
        progress_toast = null;
        var toast = new Adw.Toast (message);
        if (action_label != null && callback != null) {
            toast.button_label = action_label;
            toast.button_clicked.connect (() => callback ());
        }
        toast_overlay.add_toast (toast);
    }

    public void show_error (string title, string description) {
        progress_toast?.dismiss ();
        progress_toast = null;
        toast_overlay.add_toast (ErrorDialog.create_toast (this, title, description));
    }

    private void open_loaded_image_folder () {
        if (image == null)
            return;
        var launcher = new Gtk.FileLauncher (image.file);
        launcher.open_containing_folder.begin (this, null);
    }

    private void request_upload () {
        var settings = Settings.get_default ();
        if (settings.custom_export_command.strip () == "") {
            var dialog = new Adw.PreferencesDialog () { content_width = 600, content_height = 500, title = _("Select Provider") };
            var providers = new ProviderListPage (dialog, false);
            providers.selected.connect (() => {
                dialog.close ();
                request_upload ();
            });
            dialog.push_subpage (providers);
            dialog.present (this);
            return;
        }
        if (!settings.show_export_confirm_dialog) {
            export_manager.upload.begin ();
            return;
        }

        var dialog = new Adw.AlertDialog (_("Confirm Upload"),
                                          _("Are you sure you want to upload this image to %s?").printf (settings.provider_name));
        dialog.add_response ("cancel", _("Cancel"));
        dialog.add_response ("confirm", _("Upload"));
        dialog.default_response = "cancel";
        dialog.set_response_appearance ("confirm", Adw.ResponseAppearance.SUGGESTED);
        dialog.response.connect ((response) => {
            if (response == "confirm")
                export_manager.upload.begin ();
        });
        dialog.present (this);
    }
}
