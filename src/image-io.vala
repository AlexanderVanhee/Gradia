namespace Gd.ImageIO {
    private static string[]? mime_types = null;

    public static unowned string[] supported_mime_types () {
        if (mime_types == null)
            mime_types = Gly.Loader.get_mime_types ();
        return mime_types;
    }

    public static bool is_supported (string path) {
        bool uncertain;
        var mime = ContentType.get_mime_type (ContentType.guess (path, null, out uncertain));
        return mime != null && mime in supported_mime_types ();
    }

    public static Gdk.Texture load (File file, int max_width = 0, int max_height = 0) throws Error {
        var image = new Gly.Loader (file).load ();
        return GlyGtk4.frame_get_texture (image.get_specific_frame (frame_request (image, max_width, max_height)));
    }

    public static Gdk.Texture load_resource (string path) throws Error {
        return load (File.new_for_uri ("resource://" + path));
    }

    public static async Gdk.Texture load_async (File file, int max_width = 0, int max_height = 0, Gtk.Widget? scaler = null) throws Error {
        return yield decode (new Gly.Loader (file), max_width, max_height, scaler);
    }

    public static async Gdk.Texture load_bytes_async (Bytes bytes, int max_width = 0, int max_height = 0, Gtk.Widget? scaler = null) throws Error {
        return yield decode (new Gly.Loader.for_bytes (bytes), max_width, max_height, scaler);
    }

    public static Gdk.Texture load_bytes (Bytes bytes) throws Error {
        var image = new Gly.Loader.for_bytes (bytes).load ();
        return GlyGtk4.frame_get_texture (image.next_frame ());
    }

    public static async Gdk.Texture? read_clipboard (Gdk.Clipboard clipboard) throws Error {
        string[] offered = {};
        foreach (var mime in clipboard.formats.get_mime_types ())
            if (mime in supported_mime_types ())
                offered += mime;
        if (offered.length == 0)
            return null;
        string mime;
        var stream = yield clipboard.read_async (offered, Priority.DEFAULT, null, out mime);
        return yield decode (new Gly.Loader.for_stream (stream), 0, 0);
    }

    private static async Gdk.Texture decode (Gly.Loader loader, int max_width, int max_height, Gtk.Widget? scaler = null) throws Error {
        var image = yield loader.load_async (null);
        var frame = yield image.get_specific_frame_async (frame_request (image, max_width, max_height), null);
        return fit (GlyGtk4.frame_get_texture (frame), max_width, max_height, scaler?.get_native ()?.get_renderer ());
    }

    private static Gdk.Texture fit (Gdk.Texture texture, int max_width, int max_height, Gsk.Renderer? renderer) {
        if (renderer == null || max_width <= 0 || max_height <= 0 || (texture.width <= max_width && texture.height <= max_height))
            return texture;
        var scale = float.min ((float) max_width / texture.width, (float) max_height / texture.height);
        var bounds = Graphene.Rect ().init (0, 0, float.max (1, Math.roundf (texture.width * scale)), float.max (1, Math.roundf (texture.height * scale)));
        var snapshot = new Gtk.Snapshot ();
        snapshot.append_scaled_texture (texture, Gsk.ScalingFilter.TRILINEAR, bounds);
        return renderer.render_texture (snapshot.free_to_node (), bounds);
    }

    public static Gdk.Texture thumbnail (Gdk.Texture texture, int size, Gsk.Renderer renderer) {
        var scale = float.min (1, (float) size / int.max (texture.width, texture.height));
        var width = float.max (1, Math.roundf (texture.width * scale));
        var height = float.max (1, Math.roundf (texture.height * scale));
        var bounds = Graphene.Rect ().init (Math.floorf ((size - width) / 2), Math.floorf ((size - height) / 2), width, height);
        var snapshot = new Gtk.Snapshot ();
        snapshot.append_scaled_texture (texture, Gsk.ScalingFilter.TRILINEAR, bounds);
        return renderer.render_texture (snapshot.free_to_node (), Graphene.Rect ().init (0, 0, size, size));
    }

    public static Gdk.Texture crop (Gdk.Texture texture, int x, int y, int width, int height) {
        var pixels = new PixelBuffer (texture);
        unowned uint8[] source = pixels.bytes.get_data ();
        var row = width * 4;
        var data = new uint8[(size_t) row * height];
        for (var i = 0; i < height; i++)
            Memory.copy (&data[(size_t) i * row], &source[(y + i) * pixels.stride + x * 4], row);
        return new Gdk.MemoryTexture (width, height, Gdk.MemoryFormat.R8G8B8A8, new Bytes.take ((owned) data), row);
    }

    private static Gly.FrameRequest frame_request (Gly.Image image, int max_width, int max_height) {
        var request = new Gly.FrameRequest ();
        if (max_width > 0 && max_height > 0) {
            var scale = double.min (1, double.min ((double) max_width / image.get_width (), (double) max_height / image.get_height ()));
            if (scale < 1)
                request.set_scale (uint32.max (1, (uint32) (image.get_width () * scale)), uint32.max (1, (uint32) (image.get_height () * scale)));
        }
        return request;
    }

    private static Gly.Creator creator (Gdk.Texture texture, string mime_type, int quality) throws Error {
        var pixels = new PixelBuffer (texture);
        var creator = new Gly.Creator (mime_type);
        if (mime_type == "image/jpeg") {
            unowned uint8[] src = pixels.bytes.get_data ();
            var rgb = new uint8[pixels.width * pixels.height * 3];
            for (var y = 0; y < pixels.height; y++) {
                for (var x = 0; x < pixels.width; x++) {
                    var s = y * pixels.stride + x * 4;
                    var d = (y * pixels.width + x) * 3;
                    var a = src[s + 3];
                    for (var c = 0; c < 3; c++)
                        rgb[d + c] = (uint8) ((src[s + c] * a + 255 * (255 - a)) / 255);
                }
            }
            creator.add_frame_with_stride (pixels.width, pixels.height, pixels.width * 3, Gly.MemoryFormat.R8G8B8, new Bytes.take ((owned) rgb));
        } else {
            creator.add_frame_with_stride (pixels.width, pixels.height, (uint32) pixels.stride, Gly.MemoryFormat.R8G8B8A8, pixels.bytes);
        }
        if (quality > 0)
            creator.set_encoding_quality ((uint8) quality);
        return creator;
    }

    public static Bytes encode (Gdk.Texture texture, string mime_type = "image/png", int quality = 0) throws Error {
        return creator (texture, mime_type, quality).create ().get_data ();
    }

    public static async Bytes encode_async (Gdk.Texture texture, string mime_type = "image/png", int quality = 0) throws Error {
        if (!(texture is Gdk.MemoryTexture))
            return (yield creator (texture, mime_type, quality).create_async (null)).get_data ();
        Bytes? encoded = null;
        Error? error = null;
        new Thread<void> ("encode", () => {
            try {
                encoded = encode (texture, mime_type, quality);
            } catch (Error e) {
                error = e;
            }
            Idle.add (encode_async.callback);
        });
        yield;
        if (error != null)
            throw error;
        return encoded;
    }

    public static void save_png (Gdk.Texture texture, string path) throws Error {
        var bytes = encode (texture);
        FileUtils.set_data (path, bytes.get_data ());
    }
}
