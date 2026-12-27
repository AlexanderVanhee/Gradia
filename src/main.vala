string? take_startup_screenshot (Xdp.ScreenshotFlags flags, int delay_ms) {
    var loop = new MainLoop ();
    string? result = null;

    SourceFunc start = () => {
        try {
            var portal = new Xdp.Portal.initable_new ();
            portal.take_screenshot.begin (null, flags, null, (obj, res) => {
                try {
                    var uri = portal.take_screenshot.end (res);
                    result = uri != null ? File.new_for_uri (uri).get_path () : null;
                    if (result == null)
                        printerr ("Screenshot failed: Failed to get local file path from URI\n");
                } catch (Error e) {
                    printerr ("Screenshot failed: %s\n", e.message);
                }
                loop.quit ();
            });
        } catch (Error e) {
            printerr ("Screenshot failed: %s\n", e.message);
            loop.quit ();
        }
        return Source.REMOVE;
    };

    if (delay_ms > 0)
        Timeout.add (delay_ms, (owned) start);
    else
        start ();
    loop.run ();
    return result;
}

int main (string[] args) {
    // Keeps glibc from raising the threshold, so freed image buffers go back to the system
    Malloc.set_option (Malloc.MMAP_THRESHOLD, 1024 * 1024);
    Intl.bindtextdomain (Config.GETTEXT_PACKAGE, Config.LOCALE_DIR);
    Intl.bind_textdomain_codeset (Config.GETTEXT_PACKAGE, "UTF-8");
    Intl.textdomain (Config.GETTEXT_PACKAGE);
    Environment.set_prgname ("gradia");

    string[] argv = args;
    string? mode = null;
    var delay = 0;
    foreach (var arg in args[1:args.length]) {
        if (arg.has_prefix ("--screenshot-file")) {
            continue;
        } else if (arg.has_prefix ("--screenshot")) {
            var parts = arg.split ("=", 2);
            mode = parts.length == 2 ? parts[1].strip ().up () : "INTERACTIVE";
        } else if (arg.has_prefix ("--delay")) {
            var parts = arg.split ("=", 2);
            if (parts.length == 2 && !int.try_parse (parts[1], out delay)) {
                printerr ("Invalid delay value. Using default of 0.\n");
                delay = 0;
            }
        }
    }

    if (mode == "INTERACTIVE" || mode == "FULL" || mode == "OVERLAY") {
        var flags = mode == "INTERACTIVE" ? Xdp.ScreenshotFlags.INTERACTIVE : Xdp.ScreenshotFlags.NONE;
        var path = take_startup_screenshot (flags, delay);
        if (path == null) {
            printerr ("Screenshot was cancelled or failed. Exiting.\n");
            return 1;
        }
        argv += (mode == "OVERLAY" ? "--overlay-file=" : "--screenshot-file=") + path;
    }

    var stdin_image = Gd.App.read_image_from_stdin ();
    if (stdin_image != null)
        argv += stdin_image;
    return new Gd.App ().run (argv);
}
