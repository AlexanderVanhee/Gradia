public enum Gd.DrawingMode {
    SELECT,
    PEN,
    TEXT,
    ARROW,
    SQUARE,
    CIRCLE,
    HIGHLIGHTER,
    CENSOR,
    NUMBER,
    SPOTLIGHT;

    public const DrawingMode[] ALL = { SELECT, PEN, TEXT, ARROW, SQUARE, CIRCLE, HIGHLIGHTER, CENSOR, NUMBER, SPOTLIGHT };

    public string to_name () {
        switch (this) {
        case SELECT: return "SELECT";
        case PEN: return "PEN";
        case TEXT: return "TEXT";
        case ARROW: return "ARROW";
        case SQUARE: return "SQUARE";
        case CIRCLE: return "CIRCLE";
        case HIGHLIGHTER: return "HIGHLIGHTER";
        case CENSOR: return "CENSOR";
        case SPOTLIGHT: return "SPOTLIGHT";
        default: return "NUMBER";
        }
    }

    public static DrawingMode from_name (string name, DrawingMode fallback = PEN) {
        foreach (var mode in ALL)
            if (mode.to_name () == name)
                return mode;
        return fallback;
    }

    public string label () {
        switch (this) {
        case PEN: return _("Pen");
        case ARROW: return _("Arrow");
        case SQUARE: return _("Rectangle");
        case CIRCLE: return _("Oval");
        case TEXT: return _("Text");
        case SELECT: return _("Select");
        case HIGHLIGHTER: return _("Smart Highlighter");
        case CENSOR: return _("Censor");
        case SPOTLIGHT: return _("Spotlight");
        default: return _("Number");
        }
    }

    public string[] shortcuts () {
        switch (this) {
        case SELECT: return { "0", "KP_0", "grave", "s" };
        case PEN: return { "1", "KP_1", "d", "p" };
        case TEXT: return { "2", "KP_2", "t" };
        case ARROW: return { "3", "KP_3", "4", "KP_4", "a", "l" };
        case SQUARE: return { "5", "KP_5", "r" };
        case CIRCLE: return { "6", "KP_6", "o" };
        case HIGHLIGHTER: return { "7", "KP_7", "h" };
        case CENSOR: return { "8", "KP_8", "c" };
        case SPOTLIGHT: return { "f" };
        default: return { "9", "KP_9", "n" };
        }
    }
}

public enum Gd.PenStyle {
    NORMAL,
    RAINBOW,
    NEON,
    PEPPER,
    HEARTS,
    SPARKLES,
    PARTY;

    public const PenStyle[] ALL = { NORMAL, RAINBOW, NEON, PEPPER, HEARTS, SPARKLES, PARTY };

    public PenStyle next () {
        return ALL[((int) this + 1) % ALL.length];
    }

    public string label () {
        switch (this) {
        case RAINBOW: return _("Rainbow pen");
        case NEON: return _("Neon pen");
        case PEPPER: return _("Pepper pen");
        case HEARTS: return _("Heart pen");
        case SPARKLES: return _("Sparkle pen");
        case PARTY: return _("Party pen");
        default: return _("Normal pen");
        }
    }

    public string[] emojis () {
        switch (this) {
        case HEARTS: return { "❤️", "🧡", "💛", "💚", "💙", "💜" };
        case SPARKLES: return { "✨", "⭐", "🌟", "💫" };
        case PARTY: return { "🎉", "🎈", "🥳", "🎊", "🍰" };
        default: return {};
        }
    }

    public bool follows_pressure () {
        return this < PEPPER;
    }

    public float width (float size) {
        switch (this) {
        case NORMAL:
        case RAINBOW: return size;
        case NEON: return size * 3;
        default: return size * 4;
        }
    }
}

public enum Gd.LineStyle {
    LINE,
    ARROW,
    DOUBLE_ARROW;

    public string icon_name () {
        switch (this) {
        case LINE: return "draw-line-symbolic";
        case DOUBLE_ARROW: return "double-arrow-symbolic";
        default: return "arrow1-top-right-symbolic";
        }
    }

    public bool has_end_head () {
        return this != LINE;
    }

    public bool has_start_head () {
        return this == DOUBLE_ARROW;
    }
}

public class Gd.ToolOption : Object {
    public DrawingMode mode { get; set; }
    public int size { get; set; default = 14; }
    public Gdk.RGBA primary_color { get; set; default = { 0, 0, 0, 1 }; }
    public Gdk.RGBA fill_color { get; set; default = { 1, 1, 1, 1 }; }
    public Gdk.RGBA border_color { get; set; default = { 0, 0, 0, 0 }; }
    public string font { get; set; default = "Adwaita Sans"; }
    public PenStyle pen_style { get; set; }
    public LineStyle line_style { get; set; default = LineStyle.ARROW; }
    public int corner_radius { get; set; }
    public int shadow_strength { get; set; }
    public bool auto_balance { get; set; }

    public ToolOption (DrawingMode mode) {
        Object (mode: mode);
    }

    public ToolOption copy () {
        var option = new ToolOption (mode);
        option.size = size;
        option.primary_color = primary_color;
        option.fill_color = fill_color;
        option.border_color = border_color;
        option.font = font;
        option.pen_style = pen_style;
        option.line_style = line_style;
        option.corner_radius = corner_radius;
        option.shadow_strength = shadow_strength;
        option.auto_balance = auto_balance;
        return option;
    }

    public void assign_from (ToolOption other) {
        size = other.size;
        primary_color = other.primary_color;
        fill_color = other.fill_color;
        border_color = other.border_color;
        font = other.font;
        line_style = other.line_style;
        corner_radius = other.corner_radius;
        shadow_strength = other.shadow_strength;
        auto_balance = other.auto_balance;
    }

    public string key () {
        return "%d|%s|%s|%s|%s|%d|%d|%d|%d|%d".printf (size, primary_color.to_string (), fill_color.to_string (),
                                                 border_color.to_string (), font, pen_style, line_style, corner_radius,
                                                 shadow_strength, (int) auto_balance);
    }

    private static void add_color (Json.Builder b, string name, Gdk.RGBA c) {
        b.set_member_name (name).begin_array ();
        b.add_double_value (c.red);
        b.add_double_value (c.green);
        b.add_double_value (c.blue);
        b.add_double_value (c.alpha);
        b.end_array ();
    }

    private static Gdk.RGBA read_color (Json.Object obj, string name, Gdk.RGBA fallback) {
        if (!obj.has_member (name))
            return fallback;
        var arr = obj.get_array_member (name);
        if (arr == null || arr.get_length () != 4)
            return { 0, 0, 0, 1 };
        return { (float) arr.get_double_element (0), (float) arr.get_double_element (1),
                 (float) arr.get_double_element (2), (float) arr.get_double_element (3) };
    }

    public string serialize () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("mode").add_string_value (mode.to_name ());
        b.set_member_name ("size").add_int_value (size);
        add_color (b, "primary_color", primary_color);
        add_color (b, "fill_color", fill_color);
        add_color (b, "border_color", border_color);
        b.set_member_name ("font").add_string_value (font);
        b.set_member_name ("line_style").add_int_value (line_style);
        b.end_object ();
        return Json.to_string (b.get_root (), false);
    }

    public static ToolOption? deserialize (string json) {
        var obj = Misc.parse_json_object (json);
        if (obj == null)
            return null;
        var option = new ToolOption (DrawingMode.from_name (obj.get_string_member_with_default ("mode", "PEN")));
        option.size = (int) obj.get_int_member_with_default ("size", 10);
        option.primary_color = read_color (obj, "primary_color", { 0, 0, 0, 1 });
        option.fill_color = read_color (obj, "fill_color", { 0, 0, 0, 1 });
        option.border_color = read_color (obj, "border_color", { 0, 0, 0, 1 });
        option.font = obj.get_string_member_with_default ("font", "Adwaita Sans");
        option.line_style = (LineStyle) obj.get_int_member_with_default ("line_style", LineStyle.ARROW).clamp (LineStyle.LINE, LineStyle.DOUBLE_ARROW);
        return option;
    }
}

public class Gd.ToolOptionsManager : Object {
    private ToolOption[] tools = new ToolOption[DrawingMode.ALL.length];

    construct {
        var settings = Settings.get_default ();
        foreach (var mode in DrawingMode.ALL) {
            var saved = settings.get_tool_config_item (key_for (mode));
            var option = saved != null ? ToolOption.deserialize (saved) : null;
            if (option == null)
                option = new ToolOption (mode);
            option.mode = mode;
            option.notify.connect (() => settings.set_tool_config_item (key_for (option.mode), option.serialize ()));
            tools[mode] = option;
        }
    }

    private static string key_for (DrawingMode mode) {
        return "tool_" + mode.to_name ().down ();
    }

    public ToolOption get_tool (DrawingMode mode) {
        return tools[mode];
    }
}
