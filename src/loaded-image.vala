public enum Gd.ImageOrigin {
    FILE,
    CLIPBOARD,
    SCREENSHOT,
    GENERATED
}

public class Gd.PixelBuffer : Object {
    public int width { get; construct; }
    public int height { get; construct; }
    public size_t stride { get; construct; }
    public Bytes bytes { get; construct; }

    public PixelBuffer (Gdk.Texture texture) {
        var downloader = new Gdk.TextureDownloader (texture);
        downloader.set_format (Gdk.MemoryFormat.R8G8B8A8);
        size_t stride;
        var bytes = downloader.download_bytes (out stride);
        Object (width: texture.width, height: texture.height, stride: stride, bytes: bytes);
    }

    public PixelBuffer.from_data (int width, int height, size_t stride, Bytes bytes) {
        Object (width: width, height: height, stride: stride, bytes: bytes);
    }

    private const uint8 OPAQUE = 230;

    public void find_content (out Graphene.Rect content, out float content_radius) {
        content = Graphene.Rect ().init (0, 0, 1, 1);
        content_radius = 0;
        unowned uint8[] px = bytes.get_data ();
        int w = width, h = height;
        int left = w, top = h, right = -1, bottom = -1;
        for (var y = 0; y < h; y++) {
            var row = y * (int) stride + 3;
            for (var x = 0; x < w; x++) {
                if (px[row + x * 4] < OPAQUE)
                    continue;
                left = int.min (left, x);
                right = int.max (right, x);
                top = int.min (top, y);
                bottom = y;
            }
        }
        if (right < 0)
            return;
        var k = 0;
        while (left + k <= right && top + k <= bottom && px[(top + k) * (int) stride + (left + k) * 4 + 3] < OPAQUE)
            k++;
        content_radius = k * 3.414f;
        content = Graphene.Rect ().init ((float) left / w, (float) top / h, (float) (right + 1 - left) / w, (float) (bottom + 1 - top) / h);
    }

    public Gdk.Texture to_texture () {
        return new Gdk.MemoryTexture (width, height, Gdk.MemoryFormat.R8G8B8A8, bytes, stride);
    }

    private bool is_similar (uint8[] data, int x, int y, uint8[] reference, int tolerance) {
        var i = y * stride + x * 4;
        for (var c = 0; c < 4; c++)
            if (((int) data[i + c] - (int) reference[c]).abs () > tolerance)
                return false;
        return true;
    }

    private bool row_similar (uint8[] data, int y, uint8[] reference, int tolerance) {
        for (var x = 0; x < width; x++)
            if (!is_similar (data, x, y, reference, tolerance))
                return false;
        return true;
    }

    private bool column_similar (uint8[] data, int x, uint8[] reference, int tolerance) {
        for (var y = 0; y < height; y++)
            if (!is_similar (data, x, y, reference, tolerance))
                return false;
        return true;
    }

    public BalancedPadding analyze_padding (int tolerance = 5) {
        unowned uint8[] data = bytes.get_data ();
        uint8[] reference = { data[0], data[1], data[2], data[3] };

        var top = 0;
        while (top < height && row_similar (data, top, reference, tolerance))
            top++;
        var bottom = 0;
        while (bottom < height && row_similar (data, height - 1 - bottom, reference, tolerance))
            bottom++;
        var left = 0;
        while (left < width && column_similar (data, left, reference, tolerance))
            left++;
        var right = 0;
        while (right < width && column_similar (data, width - 1 - right, reference, tolerance))
            right++;

        var max_padding = int.max (int.max (top, bottom), int.max (left, right));
        var opaque = reference[3] == 255;
        return BalancedPadding () {
            top = max_padding - top,
            bottom = max_padding - bottom,
            left = max_padding - left,
            right = max_padding - right,
            color = opaque ? Gdk.RGBA () { red = reference[0] / 255f, green = reference[1] / 255f, blue = reference[2] / 255f, alpha = 1 }
                           : Gdk.RGBA () { alpha = 0 }
        };
    }

    public ImageAnalysis analyze () {
        var analysis = new ImageAnalysis () { balance = analyze_padding () };
        find_content (out analysis.content, out analysis.content_radius);
        return analysis;
    }
}

public class Gd.ImageAnalysis {
    public BalancedPadding balance;
    public Graphene.Rect content = Graphene.Rect ().init (0, 0, 1, 1);
    public float content_radius;

    public static ImageAnalysis of (Gdk.Texture texture) {
        return new PixelBuffer (texture).analyze ();
    }

    public static async ImageAnalysis of_async (Gdk.Texture texture) {
        if (!(texture is Gdk.MemoryTexture))
            return of (texture);
        ImageAnalysis? result = null;
        new Thread<void> ("analyze-image", () => {
            result = of (texture);
            Idle.add (of_async.callback);
        });
        yield;
        return result;
    }
}

public struct Gd.BalancedPadding {
    public int top;
    public int bottom;
    public int left;
    public int right;
    public Gdk.RGBA color;
}

public class Gd.LoadedImage : Object {
    private const int MAX_PREVIEW_PIXELS = 1024 * 1024;

    public File? file { get; construct; }
    public string name { get; construct; }
    public ImageOrigin origin { get; construct; }

    public Gdk.Texture texture { get; private set; }
    public ImageAnalysis analysis { get; private set; }

    public double unit_scale { get; private set; default = 1.0; }
    public string host_path { get; private set; default = ""; }
    public bool uploaded { get; private set; }

    private static File? preload_file;
    private static Thread<Gdk.Texture?>? preload_thread;

    private LoadedImage (File? file, string name, ImageOrigin origin) {
        Object (file: file, name: name, origin: origin);
    }

    public static void preload (string arg) {
        if (arg.has_prefix ("-"))
            return;
        preload_file = File.new_for_commandline_arg (arg);
        preload_thread = new Thread<Gdk.Texture?> ("preload-image", () => {
            try {
                return ImageIO.load (preload_file);
            } catch (Error e) {
                return null;
            }
        });
    }

    private static Gdk.Texture decode (File file) throws Error {
        Gdk.Texture? texture = null;
        if (preload_thread != null && file.equal (preload_file))
            texture = ((owned) preload_thread).join ();
        return texture ?? ImageIO.load (file);
    }

    public static async LoadedImage load (File file, ImageOrigin origin) throws Error {
        return yield prepare (new LoadedImage (file, file.get_basename (), origin), null);
    }

    public static async LoadedImage from_texture (Gdk.Texture texture, ImageOrigin origin, string name = "") throws Error {
        return yield prepare (new LoadedImage (null, name, origin), texture);
    }

    private static async LoadedImage prepare (LoadedImage image, Gdk.Texture? decoded) throws Error {
        Error? error = null;
        new Thread<void> ("load-image", () => {
            try {
                image.texture = decoded ?? decode (image.file);
                image.analysis = ImageAnalysis.of (image.texture);
                image.unit_scale = compute_unit_scale (image.texture.width, image.texture.height);
                if (image.file?.get_path () != null)
                    image.host_path = resolve_host_path (image.file.get_path ());
            } catch (Error e) {
                error = e;
            }
            Idle.add (prepare.callback, Priority.DEFAULT);
        });
        yield;

        if (error != null)
            throw error;
        if (Renderer.ready)
            yield image.upload ();
        return image;
    }

    public async void upload () {
        try {
            texture = yield Renderer.get_default ().to_gpu (texture);
        } catch (Error e) {
            warning ("Keeping the image in memory, GPU upload failed: %s", e.message);
        }
        uploaded = true;
    }

    public static string resolve_host_path (string path) {
        var prefix = Path.build_filename (Environment.get_user_runtime_dir (), "doc") + "/";
        if (!path.has_prefix (prefix))
            return path;
        var id = path.substring (prefix.length).split ("/")[0];
        try {
            var reply = Bus.get_sync (BusType.SESSION).call_sync ("org.freedesktop.portal.Documents", "/org/freedesktop/portal/documents",
                                                                 "org.freedesktop.portal.Documents", "GetHostPaths",
                                                                 new Variant.tuple ({ new Variant.strv ({ id }) }),
                                                                 new VariantType ("(a{say})"), DBusCallFlags.NONE, -1);
            var host = reply.get_child_value (0).lookup_value (id, VariantType.BYTESTRING);
            if (host != null)
                return host.get_bytestring ();
        } catch (Error e) {
            info ("Could not resolve host path: %s", e.message);
        }
        return path;
    }

    private static double compute_unit_scale (int width, int height) {
        var count = (double) width * height;
        if (count <= MAX_PREVIEW_PIXELS)
            return 1.0;
        var factor = Math.sqrt (MAX_PREVIEW_PIXELS / count);
        var preview_w = int.max (1, (int) (width * factor));
        var preview_h = int.max (1, (int) (height * factor));
        return double.max ((double) width / preview_w, (double) height / preview_h);
    }

    public string get_proper_name (bool with_extension = true) {
        switch (origin) {
        case CLIPBOARD:
            return _("Clipboard Image");
        case SCREENSHOT:
            return _("Screenshot");
        case GENERATED:
            return _("Generated Image");
        default:
            var dot = name.last_index_of_char ('.');
            return with_extension || dot <= 0 ? name : name.substring (0, dot);
        }
    }

    public string get_proper_folder () {
        switch (origin) {
        case CLIPBOARD:
            return _("From clipboard");
        case SCREENSHOT:
            return _("Screenshot");
        case GENERATED:
            return _("Source");
        default:
            return host_path != "" ? Path.get_basename (Path.get_dirname (host_path)) : "";
        }
    }

    public bool has_proper_name () {
        return origin == FILE;
    }

    public bool has_proper_folder () {
        return origin == FILE && file?.get_path () != null;
    }

    public bool is_screenshot () {
        return origin == SCREENSHOT;
    }
}
