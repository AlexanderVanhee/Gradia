public class Gd.App : Adw.Application {
    public static string? read_image_from_stdin () {
        if (Posix.isatty (Posix.STDIN_FILENO))
            return null;

        try {
            var output = new MemoryOutputStream.resizable ();
            output.splice (new UnixInputStream (Posix.STDIN_FILENO, false), OutputStreamSpliceFlags.CLOSE_TARGET);
            var bytes = output.steal_as_bytes ();
            if (bytes.get_size () == 0)
                return null;

            var texture = ImageIO.load_bytes (bytes);
            var dir = Path.build_filename (Environment.get_user_cache_dir (), "gradia", "stdin");
            DirUtils.create_with_parents (dir, 0755);
            var path = Path.build_filename (dir, Misc.timestamped_name (_("Edited Image From %Y-%m-%d %H-%M-%S")) + ".png");
            ImageIO.save_png (texture, path);
            info ("Temporary image file written to: %s", path);
            return path;
        } catch (Error e) {
            critical ("Failed to read image from stdin: %s", e.message);
            return null;
        }
    }


    public App () {
        Object (application_id: Config.APP_ID,
                flags: ApplicationFlags.HANDLES_COMMAND_LINE | ApplicationFlags.HANDLES_OPEN,
                resource_base_path: Config.ROOT_PATH);
    }

    construct {
    }

    private static void ensure_types () {
        typeof (WelcomePage).ensure ();
        typeof (RecentPicker).ensure ();
        typeof (ImageStack).ensure ();
        typeof (ImageSidebar).ensure ();
        typeof (ZoomController).ensure ();
        typeof (DrawingOverlay).ensure ();
        typeof (CropOverlay).ensure ();
        typeof (TransparencyBackground).ensure ();
        typeof (DrawingToolsGroup).ensure ();
        typeof (DrawingToolsGrid).ensure ();
        typeof (QuickColorPicker).ensure ();
        typeof (SimpleColorPicker).ensure ();
        typeof (FontDropdown).ensure ();
        typeof (LinePreview).ensure ();
        typeof (AspectRatioButton).ensure ();
        typeof (AspectRatioSelector).ensure ();
        typeof (BackgroundSelector).ensure ();
        typeof (SolidSelector).ensure ();
        typeof (GradientSelector).ensure ();
        typeof (ImageSelector).ensure ();
        typeof (GradientEditor).ensure ();
        typeof (GradientStepDialogButton).ensure ();
        typeof (GradientPresetButton).ensure ();
        typeof (MeshView).ensure ();
        typeof (GradientView).ensure ();
        typeof (ImagePresetButton).ensure ();
        typeof (AngleSelector).ensure ();
        typeof (ConfirmCloseDialog).ensure ();
        typeof (PreferencesWindow).ensure ();
        typeof (ProviderListPage).ensure ();
        typeof (ProviderDetailPage).ensure ();
        typeof (CustomProviderPage).ensure ();
        typeof (OCRModelPage).ensure ();
        typeof (OCRDialog).ensure ();
        typeof (SourceImageGeneratorWindow).ensure ();
        typeof (GtkSource.View).ensure ();
        typeof (GtkSource.Buffer).ensure ();
    }

    public bool capture_early { get; set; }

    public override void startup () {
        if (capture_early)
            CaptureSession.request_early ();
        base.startup ();
        ensure_types ();

        var pin_action = new SimpleAction ("pin", VariantType.STRING);
        pin_action.activate.connect ((param) => open_pin_window (param.get_string ()));
        add_action (pin_action);

        var open_action = new SimpleAction ("open", VariantType.STRING);
        open_action.activate.connect ((param) => open_window (param.get_string ()));
        add_action (open_action);

        var new_window_action = new SimpleAction ("new-window", null);
        new_window_action.activate.connect (() => open_window ());
        add_action (new_window_action);

        var screenshot_action = new SimpleAction ("take-screenshot", null);
        screenshot_action.activate.connect (() => take_screenshot (Xdp.ScreenshotFlags.INTERACTIVE));
        add_action (screenshot_action);

        var full_screenshot_action = new SimpleAction ("take-fullscreen-screenshot", null);
        full_screenshot_action.activate.connect (() => take_screenshot (Xdp.ScreenshotFlags.NONE));
        add_action (full_screenshot_action);

        update_daemon.begin ();
    }

    private void take_screenshot (Xdp.ScreenshotFlags flags) {
        hold ();
        var portal = new Xdp.Portal ();
        portal.take_screenshot.begin (null, flags, null, (obj, res) => {
            try {
                var uri = portal.take_screenshot.end (res);
                var path = uri != null ? File.new_for_uri (uri).get_path () : null;
                if (path != null)
                    open_window (null, path);
            } catch (Error e) {
                warning ("Screenshot failed: %s", e.message);
            }
            release ();
        });
    }

    public static string[] daemon_command () {
        var settings = Settings.get_default ();
        string[] command = { "gradia-daemon" };
        if (settings.run_in_background)
            command += "--screenshot";
        if (settings.overlay_shortcut)
            command += "--overlay";
        return command;
    }

    public static async void update_daemon () {
        var settings = Settings.get_default ();
        var name = Config.APP_ID + ".Daemon";
        var snap = Environment.get_variable ("SNAP");
        var command = daemon_command ();
        var start = command.length > 1;
        try {
            var bus = yield Bus.get (BusType.SESSION);
            yield bus.call (name, "/be/alexandervanhee/gradia/Daemon", name, "SetShortcuts",
                            new Variant ("(bb)", settings.run_in_background, settings.overlay_shortcut), null,
                            start && snap == null ? DBusCallFlags.NONE : DBusCallFlags.NO_AUTO_START, -1, null);
        } catch (Error e) {
            if (start && snap != null)
                spawn_daemon (Path.build_filename (snap, "usr", "bin", command[0]), command);
            else if (start)
                warning ("Failed to reach the background service: %s", e.message);
        }
    }

    private static void spawn_daemon (string path, string[] command) {
        command[0] = path;
        try {
            Process.spawn_async (null, command, null, 0, null, null);
        } catch (SpawnError e) {
            warning ("Failed to start the background service: %s", e.message);
        }
    }

    public override int command_line (ApplicationCommandLine command_line) {
        var args = command_line.get_arguments ();
        string[] files_to_open = {};
        string? screenshot_file = null;
        var overlay = false;
        var delay = 0;
        string? ocr_file = null;
        var pin = false;

        for (var i = 1; i < args.length; i++) {
            var arg = args[i];
            if (arg == "--help" || arg == "-h") {
                print_help (command_line);
                return 0;
            }
            if (arg.has_prefix ("--screenshot-file=")) {
                screenshot_file = arg.substring ("--screenshot-file=".length);
            } else if (arg.has_prefix ("--screenshot=")) {
                overlay = arg.substring ("--screenshot=".length).strip ().up () == "OVERLAY";
            } else if (arg.has_prefix ("--delay=")) {
                int.try_parse (arg.substring ("--delay=".length), out delay);
            } else if (arg.has_prefix ("--ocr-file=")) {
                ocr_file = arg.substring ("--ocr-file=".length);
            } else if (arg == "--pin") {
                pin = true;
            } else if (!arg.has_prefix ("--")) {
                var path = command_line.create_file_for_arg (arg).get_path ();
                if (path != null)
                    files_to_open += path;
                else
                    warning ("Argument %s does not have a valid path.", arg);
            }
        }

        if (overlay) {
            CaptureSession.capture (this, delay);
        } else if (ocr_file != null) {
            open_ocr_standalone (ocr_file);
        } else if (pin) {
            foreach (var path in files_to_open)
                open_pin_window (path);
            if (files_to_open.length == 0)
                warning ("--pin specified but no files provided.");
        } else if (files_to_open.length > 0) {
            foreach (var path in files_to_open)
                open_window (path);
        } else if (screenshot_file != null) {
            open_window (null, screenshot_file);
        } else {
            activate ();
        }
        return 0;
    }

    private void print_help (ApplicationCommandLine command_line) {
        try {
            var bytes = resources_lookup_data (Config.ROOT_PATH + "/help.txt", ResourceLookupFlags.NONE);
            command_line.print ("%s\n", (string) bytes.get_data ());
        } catch (Error e) {
            warning ("Failed to read help text: %s", e.message);
        }
    }

    public override void open (File[] files, string hint) {
        foreach (var file in files) {
            var path = file.get_path ();
            if (path != null)
                open_window (path);
        }
    }

    public override void activate () {
        open_window ();
    }

    public void open_window (string? file_path = null, string? start_screenshot = null) {
        new MainWindow (this, file_path, start_screenshot).present ();
    }

    public void open_pin_window (string? file_path) {
        new PinWindow (this, file_path).present ();
    }

    private void open_ocr_standalone (string image_path) {
        if (!FileUtils.test (image_path, FileTest.IS_REGULAR)) {
            warning ("OCR file does not exist: %s", image_path);
            return;
        }
        Gdk.Texture texture;
        try {
            texture = ImageIO.load (File.new_for_path (image_path));
        } catch (Error e) {
            warning ("Failed to load image for OCR %s: %s", image_path, e.message);
            return;
        }

        hold ();
        OCRDialog.run.begin (texture, null, true, () => release ());
    }
}
