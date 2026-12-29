[Compact]
public class Gd.SystemNotifier {
    public static void send_notification (string title, string body, Icon icon) {
        var notification = new Notification (title);
        notification.set_icon (icon);
        if (body != "")
            notification.set_body (body);
        Application.get_default ()?.send_notification ("screenshot-notification", notification);
    }
}

public class Gd.ExportManager : Object {
    private const int NOTIFICATION_ICON_SIZE = 256;

    private weak MainWindow window;

    public ExportManager (MainWindow window) {
        this.window = window;
    }

    public async Gdk.Texture render (bool include_annotations = true) throws Error {
        double scale;
        Graphene.Rect region;
        var scene = prepare_export (include_annotations, out scale, out region);
        return yield Renderer.get_default ().render_pixels (scene.document, scale, region);
    }

    private Gdk.Texture render_on_gpu () throws Error {
        double scale;
        Graphene.Rect region;
        var scene = prepare_export (true, out scale, out region);
        return Renderer.get_default ().render (scene.document, scale, region);
    }

    private Scene prepare_export (bool include_annotations, out double scale, out Graphene.Rect region) throws Error {
        var composition = window.composition;
        if (composition.image == null)
            throw new IOError.FAILED ("No processed image available for export");

        var scene = window.drawing_overlay.export_scene (include_annotations);
        if (scene == null)
            throw new IOError.FAILED ("Nothing to export");

        double cx, cy, cw, ch;
        window.image_bin.crop_overlay.get_crop_rectangle (out cx, out cy, out cw, out ch);
        var width = (int) scene.document.width;
        var height = (int) scene.document.height;
        var px = (int) (cx * width);
        var py = (int) (cy * height);
        var pw = ((int) (cw * width)).clamp (1, width - px);
        var ph = ((int) (ch * height)).clamp (1, height - py);

        region = Graphene.Rect ().init (px, py, pw, ph);
        scale = 1.0;
        int rw = 0, rh = 0;
        if (composition.frame_enabled && AspectRatio.parse_resolution (composition.aspect_ratio, out rw, out rh)
            && AspectRatio.check_bounds ((double) rw / rh)) {
            scale = (double) rw / width;
            if (cw >= 1 && ch >= 1)
                region = Graphene.Rect ().init (0, 0, (float) (rw / scale), (float) (rh / scale));
        }
        return scene;
    }

    private string suggested_name () {
        var image = window.image;
        var name = image.get_proper_name (false);
        return image.has_proper_name () ? "%s (%s)".printf (name, _("Edit")) : name;
    }

    private static async Bytes encode (Gdk.Texture texture, string name) throws Error {
        var format = AppConstants.find_export_format_for (name);
        if (format == null)
            throw new IOError.NOT_SUPPORTED ("Unsupported image file extension");
        var quality = format.quality > 0 && Settings.get_default ().export_compress ? format.quality : 0;
        return yield ImageIO.encode_async (texture, format.mime_type, quality);
    }

    public static async void write (Gdk.Texture texture, File file) throws Error {
        var bytes = yield encode (texture, file.get_basename ());
        yield file.replace_contents_bytes_async (bytes, null, false, FileCreateFlags.REPLACE_DESTINATION, null, null);
    }

    public async void save_to_file () {
        var format = AppConstants.find_export_format (Settings.get_default ().export_format)
                     ?? AppConstants.find_export_format (AppConstants.DEFAULT_EXPORT_FORMAT);
        var dialog = new Gtk.FileDialog () { title = _("Save Image As"), modal = true, initial_name = suggested_name () + format.extensions[0] };
        var folder = Settings.get_default ().last_save_folder;
        var image = window.image;
        if (image.has_proper_folder () && image.host_path != "")
            folder = Path.get_dirname (image.host_path);
        if (folder != "")
            dialog.initial_folder = File.new_for_path (folder);
        File file;
        try {
            file = yield dialog.save (window, null);
        } catch (Error e) {
            return;
        }
        var path = file.get_path ();
        if (path != null) {
            var host_path = LoadedImage.resolve_host_path (path);
            Settings.get_default ().last_save_folder = Path.get_dirname (host_path);
        }

        try {
            yield write (yield render (), file);
            window.show_close_confirmation = false;
            window.show_notification (_("Image Saved"), _("Show in Files"), () => {
                new Gtk.FileLauncher (file).open_containing_folder.begin (window, null);
            });
        } catch (IOError.NOT_SUPPORTED e) {
            window.show_notification (_("Unsupported image file extension"));
        } catch (Error e) {
            window.show_notification (_("Export Failed"));
            warning ("Failed to save image: %s", e.message);
        }
    }

    public void copy_to_clipboard (bool silent = false) {
        try {
            Misc.copy_texture_to_clipboard (render_on_gpu ());
            if (!silent) {
                window.show_close_confirmation = false;
                window.show_notification (_("Image Copied"));
            }
        } catch (Error e) {
            window.show_notification (_("Failed to copy image to clipboard"));
            warning ("Error copying to clipboard: %s", e.message);
        }
    }

    private static bool is_web_link (string text) {
        try {
            var scheme = Uri.parse (text, UriFlags.NONE).get_scheme ();
            return scheme == "http" || scheme == "https";
        } catch (UriError e) {
            return false;
        }
    }

    private static async Subprocess spawn (string[] argv) throws Error {
        Subprocess? process = null;
        Error? error = null;
        new Thread<void> ("spawn", () => {
            try {
                process = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            } catch (Error e) {
                error = e;
            }
            Idle.add (spawn.callback);
        });
        yield;
        if (error != null)
            throw error;
        return process;
    }

    public async void upload () {
        try {
            window.set_uploading (true);
            var command = Settings.get_default ().custom_export_command;
            if (!("$1" in command))
                throw new IOError.INVALID_ARGUMENT ("Custom export command must include $1 as a placeholder for the image path");
            FileIOStream stream;
            var tmp = File.new_tmp ("gradia-XXXXXX.png", out stream);
            var bytes = yield encode (yield render (), tmp.get_basename ());
            size_t written;
            yield stream.output_stream.write_all_async (bytes.get_data (), Priority.DEFAULT, null, out written);
            yield stream.close_async ();
            window.show_progress (_("Uploading…"));
            info ("running custom command: %s", command);

            var process = yield spawn ({ "/usr/bin/env", "bash", "-c", command, "gradia", tmp.get_path () });
            string? stdout_text, stderr_text;
            yield process.communicate_utf8_async (null, null, out stdout_text, out stderr_text);
            tmp.delete_async.begin (Priority.DEFAULT, null);

            var err = (stderr_text ?? "").strip ();
            var output = (stdout_text ?? "").strip ();
            info ("exit %d, stdout: %s, stderr: %s", process.get_exit_status (), output, err);

            if (!process.get_successful ()) {
                window.show_notification (_("Custom command failed: ") + (err != "" ? err : "Unknown error"));
                return;
            }
            if (err != "")
                window.show_notification (_("Warning: ") + err);

            if (output == "") {
                window.show_notification (_("No output from command"));
                return;
            }

            window.show_close_confirmation = false;
            Misc.copy_text_to_clipboard (output);
            if (is_web_link (output)) {
                window.show_notification (_("Link generated successfully"), _("Open Link"), () => {
                    new Gtk.UriLauncher (output).launch.begin (window, null);
                });
            } else {
                window.show_notification (_("Result copied to clipboard"));
            }
        } catch (Error e) {
            window.show_notification (_("Failed to run custom export command"));
            warning ("Error running custom export command: %s", e.message);
        } finally {
            window.set_uploading (false);
        }
    }

    public async bool copy_for_close () {
        try {
            copy_and_hold (yield render (), window.get_renderer ());
            window.show_close_confirmation = false;
            return true;
        } catch (Error e) {
            window.show_notification (_("Failed to copy image to clipboard"));
            warning ("Error copying to clipboard: %s", e.message);
            return false;
        }
    }

    public static void copy_and_hold (Gdk.Texture texture, Gsk.Renderer renderer) {
        Misc.copy_texture_to_clipboard (texture);
        SystemNotifier.send_notification (_("Image Copied"), _("You can now paste it from the clipboard."), thumbnail_icon (texture, renderer));
        keep_clipboard_alive ();
    }

    private static Icon thumbnail_icon (Gdk.Texture texture, Gsk.Renderer renderer) {
        try {
            return new BytesIcon (ImageIO.encode (ImageIO.thumbnail (texture, NOTIFICATION_ICON_SIZE, renderer)));
        } catch (Error e) {
            warning ("Failed to create notification thumbnail: %s", e.message);
            return new ThemedIcon ("edit-copy-symbolic");
        }
    }

    public async void close_handler (bool copy, bool save) {
        var image = window.image;
        if (!copy && (!save || !image.is_screenshot ()))
            return;

        try {
            var texture = yield render ();

            if (save && image.is_screenshot ()) {
                info ("Overwriting %s with annotated version.", image.file.get_uri ());
                yield write (texture, image.file);
            }

            if (copy) {
                copy_and_hold (texture, window.get_renderer ());
                window.show_close_confirmation = false;
            }
        } catch (Error e) {
            SystemNotifier.send_notification (_("Close Operation Failed"), _("Failed to export image"), new ThemedIcon ("dialog-error"));
            warning ("Error in close handler: %s", e.message);
        }
    }

    private const uint CLIPBOARD_HOLD_SECONDS = 600;

    private static void keep_clipboard_alive () {
        var app = Application.get_default ();
        var clipboard = Gdk.Display.get_default ().get_clipboard ();
        app.hold ();

        uint timeout_id = 0;
        ulong handler = 0;
        var released = false;
        SourceFunc release = () => {
            if (released)
                return Source.REMOVE;
            released = true;
            clipboard.disconnect (handler);
            if (timeout_id != 0)
                Source.remove (timeout_id);
            app.release ();
            return Source.REMOVE;
        };
        handler = clipboard.notify["local"].connect (() => {
            if (!clipboard.local)
                release ();
        });
        timeout_id = Timeout.add_seconds (CLIPBOARD_HOLD_SECONDS, () => {
            timeout_id = 0;
            return release ();
        });
    }
}
