[CCode (cheader_filename = "ZXing/ZXingC.h", cprefix = "ZXing_", lower_case_cprefix = "ZXing_")]
namespace ZXing {
    [CCode (cname = "ZXing_ImageFormat_RGBA")]
    public const int RGBA;

    [Compact]
    [CCode (free_function = "ZXing_ImageView_delete")]
    public class ImageView {
        [CCode (cname = "ZXing_ImageView_new")]
        public ImageView ([CCode (array_length = false)] uint8[] data, int width, int height, int format, int row_stride, int pixel_stride);
    }

    [Compact]
    [CCode (free_function = "ZXing_Barcodes_delete")]
    public class Barcodes {
        [CCode (cname = "ZXing_Barcodes_size")]
        public int size ();
        [CCode (cname = "ZXing_Barcodes_at")]
        public unowned Barcode at (int index);
    }

    [Compact]
    [CCode (free_function = "ZXing_Barcode_delete")]
    public class Barcode {
        [CCode (cname = "ZXing_Barcode_text")]
        public string text ();
    }

    [CCode (cname = "ZXing_ReadBarcodes")]
    public Barcodes? read_barcodes (ImageView view, void* options = null);
}
