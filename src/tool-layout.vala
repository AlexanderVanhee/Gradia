public class Gd.ToolLayout : Object {
    public DrawingMode mode;
    public string icon;
    public int column;
    public int row;
    public string shown_stack = "empty";
    public bool has_scale = false;
    public bool has_primary_color = false;
    public bool match_primary_to_secondary = false;
    public NamedColor[]? primary_color_list = null;
    public NamedColor[]? secondary_color_list = null;

    private static ToolLayout[]? all = null;

    public static NamedColor[] text_colors () {
        return {
            { { 0.65f, 0.11f, 0.18f, 1 }, _("Red") },
            { { 0.15f, 0.64f, 0.41f, 1 }, _("Green") },
            { { 0.1f, 0.37f, 0.71f, 1 }, _("Blue") },
            { { 0.9f, 0.65f, 0.04f, 1 }, _("Yellow") },
            { { 0, 0, 0, 1 }, _("Black") },
            { { 1, 1, 1, 1 }, _("White") }
        };
    }

    public static NamedColor[] text_background_colors () {
        return {
            { { 0.96f, 0.38f, 0.32f, 1 }, _("Red") },
            { { 0.56f, 0.94f, 0.64f, 1 }, _("Green") },
            { { 0.6f, 0.76f, 0.95f, 1 }, _("Blue") },
            { { 0.98f, 0.94f, 0.42f, 1 }, _("Yellow") },
            { { 1, 1, 1, 1 }, _("White") },
            { { 0, 0, 0, 1 }, _("Black") },
            { { 0, 0, 0, 0 }, _("Transparent") }
        };
    }

    private static ToolLayout make (DrawingMode mode, string icon, int column, int row) {
        var layout = new ToolLayout ();
        layout.mode = mode;
        layout.icon = icon;
        layout.column = column;
        layout.row = row;
        return layout;
    }

    public static unowned ToolLayout[] get_all () {
        if (all != null)
            return all;

        var select = make (SELECT, "pointer-primary-click-symbolic", 0, 0);

        var pen = make (PEN, "edit-symbolic", 1, 0);
        pen.has_scale = pen.has_primary_color = true;

        var text = make (TEXT, "text-insert2-symbolic", 2, 0);
        text.shown_stack = "text";
        text.has_primary_color = true;
        text.primary_color_list = text_colors ();
        text.secondary_color_list = text_background_colors ();

        var arrow = make (ARROW, "arrow1-top-right-symbolic", 3, 0);
        arrow.shown_stack = "line";
        arrow.has_scale = arrow.has_primary_color = true;

        var square = make (SQUARE, "box-small-outline-symbolic", 0, 1);
        square.shown_stack = "fill";
        square.has_scale = square.has_primary_color = true;

        var circle = make (CIRCLE, "circle-outline-thick-symbolic", 1, 1);
        circle.shown_stack = "fill";
        circle.has_scale = circle.has_primary_color = true;

        var highlighter = make (HIGHLIGHTER, "highlighter-symbolic", 4, 0);
        highlighter.has_primary_color = true;
        highlighter.primary_color_list = {
            { { 0.88f, 0.11f, 0.14f, 0.4f }, _("Red") },
            { { 0.18f, 0.76f, 0.49f, 0.4f }, _("Green") },
            { { 0.21f, 0.52f, 0.89f, 0.4f }, _("Blue") },
            { { 0.96f, 0.83f, 0.18f, 0.4f }, _("Yellow") },
            { { 0.51f, 0.24f, 0.61f, 0.4f }, _("Purple") },
            { { 1.0f, 1.0f, 1.0f, 0.4f }, _("White") }
        };

        var censor = make (CENSOR, "checkerboard-big-symbolic", 2, 1);
        censor.has_scale = true;

        var number = make (NUMBER, "one-circle-symbolic", 3, 1);
        number.shown_stack = "fill";
        number.has_scale = number.has_primary_color = true;
        number.match_primary_to_secondary = true;
        number.primary_color_list = text_colors ();
        number.secondary_color_list = text_background_colors ();

        var spotlight = make (SPOTLIGHT, "display-brightness-symbolic", 4, 1);

        all = { select, pen, text, arrow, highlighter, square, circle, censor, number, spotlight };
        return all;
    }

    public void set_primary_color (ToolOption option, Gdk.RGBA color, int index) {
        if (match_primary_to_secondary) {
            if (index >= 0 && index < secondary_color_list.length)
                option.fill_color = secondary_color_list[index].color;
            option.border_color = { 0, 0, 0, 0 };
        }
        option.primary_color = color;
    }

    public static ToolLayout? for_mode (DrawingMode mode) {
        foreach (var layout in get_all ())
            if (layout.mode == mode)
                return layout;
        return null;
    }
}
