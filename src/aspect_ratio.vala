[Compact]
public class Gd.AspectRatio {
    public static double parse (string text) {
        var t = text.strip ();
        if (t == "")
            return 0;
        int rw, rh;
        if (parse_resolution (t, out rw, out rh))
            return (double) rw / rh;
        if (":" in t) {
            var parts = t.split (":", 2);
            double num = 0, denom = 0;
            if (!double.try_parse (parts[0].strip (), out num) || !double.try_parse (parts[1].strip (), out denom) || denom == 0)
                return -1;
            return num / denom;
        }
        double v = 0;
        if (!double.try_parse (t, out v))
            return -1;
        return v;
    }

    public static bool parse_resolution (string text, out int width, out int height) {
        var parts = text.strip ().split ("x");
        width = parts.length == 2 ? int.parse (parts[0]) : 0;
        height = parts.length == 2 ? int.parse (parts[1]) : 0;
        return width > 0 && height > 0;
    }

    public static bool check_bounds (double ratio, double min_ratio = 0.2, double max_ratio = 5) {
        return min_ratio <= ratio <= max_ratio;
    }
}
