public abstract class Gd.Background : Object {
    public signal void changed ();

    public abstract string get_name ();
    public abstract string to_json ();
    public abstract void paint (Painter painter, Graphene.Rect bounds);
    public abstract Background copy ();
    public abstract void snapshot (Gtk.Snapshot snapshot, Graphene.Rect bounds);

    protected static Gdk.RGBA parse_color (string color, double alpha = 1) {
        var rgba = Gdk.RGBA ();
        if (!rgba.parse (color))
            rgba = { 0, 0, 0, 1 };
        rgba.alpha = (float) alpha;
        return rgba;
    }
}

public class Gd.SolidBackground : Background {
    public string color { get; set; default = "#4A90E2"; }
    public double alpha { get; set; default = 1.0; }

    public SolidBackground (string color = "#4A90E2", double alpha = 1.0) {
        Object (color: color, alpha: alpha);
    }

    public static SolidBackground from_json (string json) {
        var obj = Misc.parse_json_object (json);
        if (obj == null)
            return new SolidBackground ();
        return new SolidBackground (obj.get_string_member_with_default ("color", "#4A90E2"),
                                    obj.get_double_member_with_default ("alpha", 1.0));
    }

    public override string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("type").add_string_value ("solid");
        b.set_member_name ("color").add_string_value (color);
        b.set_member_name ("alpha").add_double_value (alpha);
        b.end_object ();
        return Json.to_string (b.get_root (), false);
    }

    public override string get_name () {
        return "solid-%s-%g".printf (color, alpha);
    }

    public override void paint (Painter painter, Graphene.Rect bounds) {
        painter.fill_rect (bounds, parse_color (color, alpha));
    }

    public override void snapshot (Gtk.Snapshot snapshot, Graphene.Rect bounds) {
        snapshot.append_color (parse_color (color, alpha), bounds);
    }

    public override Background copy () {
        return new SolidBackground (color, alpha);
    }
}

public struct Gd.GradientStep {
    public double position;
    public string color;
}

public struct Gd.MeshPoint {
    public double x;
    public double y;
    public string color;
}

public class Gd.Gradient : Object {
    public const int MAX_MESH_POINTS = 8;

    public string mode { get; set; default = "linear"; }
    public double angle { get; set; default = 135.0; }
    public string? name { get; set; }
    public double grain { get; set; }
    public GradientStep[] steps;
    public MeshPoint[] points = {};

    public bool is_mesh {
        get { return GradientKind.parse (mode) == GradientKind.MESH; }
    }

    public Gradient (string mode, GradientStep[] steps, double angle, string? name = null) {
        Object (mode: mode, angle: angle, name: name);
        this.steps = steps;
    }

    public static Gradient create_default () {
        return new Gradient ("linear", { { 0.0, "rgb(87,227,137)" }, { 1.0, "rgb(53,132,228)" } }, 135.0);
    }

    public static Gradient mesh (MeshPoint[] points, string? name = null, double grain = 0) {
        GradientStep[] steps = {};
        for (var i = 0; i < points.length; i++)
            steps += GradientStep () { position = (double) i / int.max (points.length - 1, 1), color = points[i].color };
        var gradient = new Gradient ("mesh", steps, 135.0, name);
        gradient.points = points;
        gradient.grain = grain;
        return gradient;
    }

    public Gradient copy () {
        var gradient = new Gradient (mode, steps, angle, name);
        gradient.points = points;
        gradient.grain = grain;
        return gradient;
    }

    public MeshPoint[] mesh_points () {
        if (points.length > 0)
            return points;
        MeshPoint[] result = {};
        for (var i = 0; i < steps.length; i++) {
            var theta = 0.6 + 2 * Math.PI * i / steps.length;
            result += MeshPoint () { x = 0.5 + 0.32 * Math.cos (theta), y = 0.5 + 0.32 * Math.sin (theta), color = steps[i].color };
        }
        return result;
    }

    public ColorStop[] resolved_stops () {
        var conic = GradientKind.parse (mode) == GradientKind.CONIC;
        var offset = (angle % 360.0 + 360.0) % 360.0 / 360.0;
        ColorStop[] result = {};
        foreach (var step in steps) {
            var color = Gdk.RGBA ();
            color.parse (step.color);
            var position = conic ? (step.position * 0.9 + 0.05 + offset) % 1.0 : step.position;
            var i = result.length;
            result += ColorStop () { position = position, color = color };
            for (; i > 0 && result[i - 1].position > position; i--)
                result[i] = result[i - 1];
            result[i] = ColorStop () { position = position, color = color };
        }
        if (conic && result.length > 0)
            result += ColorStop () { position = 1.0, color = result[0].color };
        return result;
    }

    public static Gradient from_json (string json) {
        var obj = Misc.parse_json_object (json);
        if (obj == null)
            return create_default ();

        var gradient = create_default ();
        gradient.mode = obj.get_string_member_with_default ("mode", "linear");
        gradient.angle = obj.get_double_member_with_default ("angle", 135.0);
        gradient.grain = obj.get_double_member_with_default ("grain", 0.0);
        if (obj.has_member ("points")) {
            MeshPoint[] points = {};
            obj.get_array_member ("points").foreach_element ((arr, i, node) => {
                var point = node.get_array ();
                if (point != null && point.get_length () == 3)
                    points += MeshPoint () { x = point.get_double_element (0), y = point.get_double_element (1), color = point.get_string_element (2) };
            });
            gradient.points = points;
        }

        if (obj.has_member ("steps")) {
            GradientStep[] steps = {};
            obj.get_array_member ("steps").foreach_element ((arr, i, node) => {
                var step = node.get_array ();
                if (step != null && step.get_length () == 2)
                    steps += GradientStep () { position = step.get_double_element (0), color = step.get_string_element (1) };
            });
            if (steps.length > 0)
                gradient.steps = steps;
        }
        return gradient;
    }

    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("mode").add_string_value (mode);
        b.set_member_name ("steps").begin_array ();
        foreach (var step in steps) {
            b.begin_array ();
            b.add_double_value (step.position);
            b.add_string_value (step.color);
            b.end_array ();
        }
        b.end_array ();
        b.set_member_name ("angle").add_double_value (angle);
        if (points.length > 0) {
            b.set_member_name ("points").begin_array ();
            foreach (var point in points) {
                b.begin_array ();
                b.add_double_value (point.x);
                b.add_double_value (point.y);
                b.add_string_value (point.color);
                b.end_array ();
            }
            b.end_array ();
        }
        if (grain > 0)
            b.set_member_name ("grain").add_double_value (grain);
        b.end_object ();
        return Json.to_string (b.get_root (), false);
    }

    public string to_css () {
        var parts = new string[0];
        foreach (var step in steps)
            parts += "%s %s%%".printf (step.color, Misc.ascii_format (step.position * 100, "%.2f"));
        var steps_str = string.joinv (", ", parts);

        switch (mode) {
        case "linear":
            return "linear-gradient(%sdeg, %s)".printf (Misc.ascii_format (angle, "%.2f"), steps_str);
        case "conic":
            return "conic-gradient(from %sdeg, %s)".printf (Misc.ascii_format (angle, "%.2f"), steps_str);
        case "radial":
            return "radial-gradient(circle, %s)".printf (steps_str);
        default:
            return "";
        }
    }
}

public class Gd.GradientBackground : Background {
    public Gradient gradient { get; set; }

    public GradientBackground (Gradient? gradient = null) {
        Object (gradient: gradient ?? Gradient.create_default ());
    }

    public static GradientBackground from_json (string json) {
        return new GradientBackground (Gradient.from_json (json));
    }

    public override string to_json () {
        return gradient.to_json ();
    }

    public override string get_name () {
        return "Gradient";
    }

    public override void paint (Painter painter, Graphene.Rect bounds) {
        if (gradient.is_mesh)
            painter.mesh_gradient (bounds, gradient.mesh_points (), gradient.grain);
        else
            painter.gradient (bounds, GradientKind.parse (gradient.mode), gradient.angle, gradient.resolved_stops ());
    }

    public override void snapshot (Gtk.Snapshot snapshot, Graphene.Rect bounds) {
        Gsk.ColorStop[] stops = {};
        foreach (var stop in gradient.resolved_stops ())
            stops += Gsk.ColorStop () { offset = (float) stop.position, color = stop.color };
        var center = bounds.get_center ();
        var w = bounds.get_width () / 2;
        var h = bounds.get_height () / 2;
        var radius = Math.hypotf (w, h);
        if (gradient.mode == "radial") {
            snapshot.append_radial_gradient (bounds, center, radius, radius, 0, 1, stops);
        } else if (gradient.mode == "conic") {
            snapshot.append_conic_gradient (bounds, center, 270, stops);
        } else {
            var dx = (float) Math.cos (gradient.angle * Math.PI / 180);
            var dy = (float) Math.sin (gradient.angle * Math.PI / 180);
            var t = (w * dx).abs () + (h * dy).abs ();
            snapshot.append_linear_gradient (bounds, { center.x - dx * t, center.y - dy * t }, { center.x + dx * t, center.y + dy * t }, stops);
        }
    }

    public override Background copy () {
        return new GradientBackground (gradient.copy ());
    }
}

public class Gd.ImageBackground : Background {
    public string? file_path { get; private set; }
    public Gdk.Texture? texture { get; private set; }
    public bool loading { get; private set; }

    public static string saved_image_path () {
        return Path.build_filename (Environment.get_user_cache_dir (), "gradia", "last_image.png");
    }

    public ImageBackground (string? file_path = null) {
        DirUtils.create_with_parents (Path.get_dirname (saved_image_path ()), 0755);

        var path = file_path;
        if (path == null && FileUtils.test (saved_image_path (), FileTest.EXISTS))
            path = saved_image_path ();
        else if (path == null && AppConstants.PRESET_IMAGES.length > 0)
            path = AppConstants.PRESET_IMAGES[0];
        if (path != null)
            load_initial.begin (path);
    }

    private async void load_initial (string path) {
        loading = true;
        var loaded = new ImageBackground.empty ();
        new Thread<void> ("load-background", () => {
            try {
                loaded.load_image (path);
            } catch (Error e) {
                warning ("Failed to load background image: %s", e.message);
            }
            Idle.add (load_initial.callback);
        });
        yield;
        loading = false;
        if (texture != null || loaded.texture == null)
            return;
        file_path = loaded.file_path;
        texture = loaded.texture;
        changed ();
    }

    private ImageBackground.empty () {
    }

    public void load_image (string path) throws Error {
        file_path = path;
        texture = path.has_prefix (Config.ROOT_PATH) ? ImageIO.load_resource (path) : ImageIO.load (File.new_for_path (path));
    }

    public void save_image_copy_async () {
        var tex = texture;
        if (tex == null)
            return;
        new Thread<void> ("save-background", () => {
            try {
                ImageIO.save_png (tex, saved_image_path ());
            } catch (Error e) {
                warning ("Failed to save background image: %s", e.message);
            }
        });
    }

    public override string to_json () {
        return file_path ?? "";
    }

    public override string get_name () {
        return "image-%s".printf (file_path ?? "none");
    }

    public override void paint (Painter painter, Graphene.Rect bounds) {
        if (texture != null)
            painter.texture (texture, bounds, true);
    }

    public override void snapshot (Gtk.Snapshot snapshot, Graphene.Rect bounds) {
        if (texture == null)
            return;
        var k = float.max (bounds.get_width () / texture.width, bounds.get_height () / texture.height);
        var w = texture.width * k;
        var h = texture.height * k;
        snapshot.append_scaled_texture (texture, Gsk.ScalingFilter.TRILINEAR,
                                        Graphene.Rect ().init ((bounds.get_width () - w) / 2, (bounds.get_height () - h) / 2, w, h));
    }

    public override Background copy () {
        var image = (ImageBackground) Object.new (typeof (ImageBackground));
        image.file_path = file_path;
        image.texture = texture;
        return image;
    }
}
