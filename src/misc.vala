[Compact]
public class Gd.Misc {
    public static Json.Object? parse_json_object (string json) {
        if (json.strip () == "")
            return null;
        try {
            var node = Json.from_string (json);
            return node != null && node.get_node_type () == Json.NodeType.OBJECT ? node.get_object () : null;
        } catch (Error e) {
            return null;
        }
    }

    public static string ascii_format (double value, string format) {
        var buffer = new char[double.DTOSTR_BUF_SIZE];
        return value.format (buffer, format);
    }

    public static string timestamped_name (string pattern) {
        return new DateTime.now_local ().format (pattern);
    }

    public static void copy_text_to_clipboard (string text) {
        var display = Gdk.Display.get_default ();
        if (display == null) {
            warning ("Failed to retrieve Gdk.Display object.");
            return;
        }
        display.get_clipboard ().set_text (text);
    }

    public static void copy_texture_to_clipboard (Gdk.Texture texture) {
        var display = Gdk.Display.get_default ();
        if (display == null) {
            warning ("Failed to retrieve Gdk.Display object.");
            return;
        }
        display.get_clipboard ().set_texture (texture);
    }
}
