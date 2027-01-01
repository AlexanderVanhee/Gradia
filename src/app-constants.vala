public struct Gd.ExportFormat {
    public string id;
    public string name;
    public string shortname;
    public string mime_type;
    public string[] extensions;
    public int quality;
}

[Compact]
public class Gd.AppConstants {
    public const string[] PRESET_IMAGES = {
        "/be/alexandervanhee/gradia/images/adwaita.webp",
        "/be/alexandervanhee/gradia/images/blobs.webp",
        "/be/alexandervanhee/gradia/images/fold-dark.webp",
        "/be/alexandervanhee/gradia/images/drool.webp",
        "/be/alexandervanhee/gradia/images/graph.png",
        "/be/alexandervanhee/gradia/images/dune.webp",
        "/be/alexandervanhee/gradia/images/blendpills.webp",
        "/be/alexandervanhee/gradia/images/curvy.webp",
        "/be/alexandervanhee/gradia/images/sheet.webp",
        "/be/alexandervanhee/gradia/images/fold.webp",
        "/be/alexandervanhee/gradia/images/glass-chip.webp",
    };

    public static Gradient[] predefined_gradients () {
        return {
            new Gradient ("linear", { { 0.0, "#f66151" }, { 1.0, "#ed333b" } }, 45, _("Red Flame")),
            new Gradient ("linear", { { 0.0, "#ff5f6d" }, { 1.0, "#ffc371" } }, 45, _("Sunset Orange")),
            new Gradient ("linear", { { 0.0, "#ffd200" }, { 1.0, "#f7971e" } }, 135, _("Golden Hour")),
            new Gradient ("linear", { { 0.0, "#DFFFCD" }, { 0.5, "#90F9C4" }, { 1.0, "#39F3BB" } }, 135, _("Mint Fresh")),
            new Gradient ("linear", { { 0.0, "#57e389" }, { 1.0, "#3584e4" } }, 135, _("Ocean Breeze")),
            new Gradient ("linear", { { 0.0, "#23d4fd" }, { 0.5, "#3a98f0" }, { 1.0, "#b721ff" } }, 45, _("Purple Dream")),
            Gradient.mesh ({ { 0.08, 0.13, "#26a269" }, { 0.88, 0.38, "#57e389" }, { 0.57, 0.85, "#f9f06b" } }, _("Meadow"), 0.13),
            Gradient.mesh ({ { 0.1, 0.15, "#ffecd2" }, { 0.85, 0.25, "#fcb69f" }, { 0.7, 0.9, "#ff8a80" }, { 0.25, 0.6, "#ffd1ff" } }, _("Peach Sorbet")),
            Gradient.mesh ({ { 0.2, 0.25, "#43e97b" }, { 0.9, 0.3, "#0061ff" }, { 0.75, 0.85, "#60efff" }, { 0.15, 0.85, "#38f9d7" } }, _("Lagoon")),
            Gradient.mesh ({ { 0.13, 0.2, "#e01b24" }, { 0.9, 0.79, "#5f27cd" }, { 0.23, 0.86, "#c061cb" } }, _("Berry"), 0.48),
            Gradient.mesh ({ { 0.2, 0.2, "#a18cd1" }, { 0.8, 0.2, "#fbc2eb" }, { 0.8, 0.8, "#8fd3f4" }, { 0.2, 0.8, "#f9c5d1" } }, _("Candy")),
            Gradient.mesh ({ { 0.1, 0.8, "#f12711" }, { 0.6, 0.2, "#f5af19" }, { 0.9, 0.85, "#8e0e00" }, { 0.35, 0.45, "#ff6a00" } }, _("Ember")),
            new Gradient ("linear", { { 0.0, "#1a5fb4" }, { 1.0, "#62a0ea" } }, 135, _("Deep Sea")),
            new Gradient ("linear", { { 0.0, "#c3a6ff" }, { 1.0, "#f6d5ff" } }, 135, _("Lavender")),
            new Gradient ("linear", { { 0.0, "#241f31" }, { 1.0, "#3a5ba0" } }, 135, _("Midnight")),
            new Gradient ("linear", { { 0.0, "#ff758c" }, { 1.0, "#ff7eb3" } }, 45, _("Rose")),
            new Gradient ("linear", { { 0.0, "#134e5e" }, { 1.0, "#71b280" } }, 135, _("Forest")),
        };
    }

    public static ExportFormat[] supported_export_formats () {
        return {
            { "png", _("PNG Image (*.png)"), "PNG", "image/png", { ".png" }, -1 },
            { "jpeg", _("JPEG Image (*.jpg)"), "JPEG", "image/jpeg", { ".jpg", ".jpeg" }, 90 },
            { "webp", _("WebP Image (*.webp)"), "WebP", "image/webp", { ".webp" }, 90 },
        };
    }

    public static ExportFormat? find_export_format (string id) {
        foreach (var format in AppConstants.supported_export_formats ())
            if (format.id == id)
                return format;
        return null;
    }

    public static ExportFormat? find_export_format_for (string filename) {
        var lower = filename.down ();
        foreach (var format in AppConstants.supported_export_formats ())
            foreach (var ext in format.extensions)
                if (lower.has_suffix (ext))
                    return format;
        return null;
    }

    public const string DEFAULT_EXPORT_FORMAT = "jpeg";
}
