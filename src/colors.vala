[Compact]
public class Gd.Colors {
    public static Gdk.RGBA hex_to_rgba (string hex_color, double alpha = -1) {
        var rgba = Gdk.RGBA ();
        rgba.parse (hex_color);
        if (alpha >= 0)
            rgba.alpha = (float) alpha;
        return rgba;
    }

    public static string rgba_to_hex (Gdk.RGBA rgba) {
        return "#%02x%02x%02x%02x".printf (
            (int) (rgba.red * 255), (int) (rgba.green * 255),
            (int) (rgba.blue * 255), (int) (rgba.alpha * 255));
    }

    public static bool has_visible_color (Gdk.RGBA c) {
        return c.red > 0 || c.green > 0 || c.blue > 0 || c.alpha > 0;
    }

    private static double luminance (double r, double g, double b, double a) {
        if (a == 0)
            return 255;
        return 0.299 * r * 255 + 0.587 * g * 255 + 0.114 * b * 255;
    }

    public static bool is_light_color_rgba (Gdk.RGBA rgba) {
        return luminance (rgba.red, rgba.green, rgba.blue, rgba.alpha) > 130;
    }

    public static string rgba_to_rgb_string (Gdk.RGBA c) {
        return "rgb(%d,%d,%d)".printf ((int) Math.round (c.red * 255),
                                       (int) Math.round (c.green * 255),
                                       (int) Math.round (c.blue * 255));
    }
}
