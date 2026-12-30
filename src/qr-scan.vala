namespace Gd.QrScan {
#if HAVE_ZXING
    public const bool AVAILABLE = true;

    public static async string[] run (Gdk.Texture image) {
        string[] codes = {};
        SourceFunc resume = run.callback;
        new Thread<void> ("scan-qr-codes", () => {
            var pixels = new PixelBuffer (image);
            var view = new ZXing.ImageView (pixels.bytes.get_data (), pixels.width, pixels.height, ZXing.RGBA, (int) pixels.stride, 4);
            var found = ZXing.read_barcodes (view);
            for (var i = 0; found != null && i < found.size (); i++) {
                var text = found.at (i).text ();
                if (text != "" && !(text in codes))
                    codes += text;
            }
            Idle.add ((owned) resume);
        });
        yield;
        return codes;
    }
#else
    public const bool AVAILABLE = false;

    public static async string[] run (Gdk.Texture image) {
        return {};
    }
#endif
}
