public enum Gd.ShapeKind {
    RECTANGLE,
    ELLIPSE
}

public enum Gd.GradientKind {
    LINEAR,
    RADIAL,
    CONIC,
    MESH;

    public static GradientKind parse (string mode) {
        switch (mode) {
        case "radial": return RADIAL;
        case "conic": return CONIC;
        case "mesh": return MESH;
        default: return LINEAR;
        }
    }
}

public struct Gd.ColorStop {
    public double position;
    public Gdk.RGBA color;
}

public struct Gd.Affine {
    public float a;
    public float b;
    public float c;
    public float d;
    public float tx;
    public float ty;

    public static Affine identity () {
        return { 1, 0, 0, 1, 0, 0 };
    }

    public static Affine rotate_scale (Graphene.Point center, double angle, double scale) {
        var cs = (float) (Math.cos (angle) * scale);
        var sn = (float) (Math.sin (angle) * scale);
        return { cs, sn, -sn, cs, center.x - (cs * center.x - sn * center.y), center.y - (sn * center.x + cs * center.y) };
    }

    public Graphene.Point apply (Graphene.Point p) {
        return { a * p.x + c * p.y + tx, b * p.x + d * p.y + ty };
    }

    public Affine invert () {
        var det = a * d - b * c;
        if (det.abs () < 1e-8f)
            return identity ();
        var ia = d / det;
        var ib = -b / det;
        var ic = -c / det;
        var id = a / det;
        return { ia, ib, ic, id, -(ia * tx + ic * ty), -(ib * tx + id * ty) };
    }
}

public struct Gd.Projection {
    public float x;
    public float y;
    public float w;

    public static Projection none () {
        return { 0, 0, 1 };
    }
}

public interface Gd.Painter : Object {
    public abstract void set_transform (Affine transform, Projection? projection = null);
    public abstract void shape (ShapeKind kind, Graphene.Rect rect, Gdk.RGBA fill, Gdk.RGBA stroke, float stroke_width, float radius = 0);
    public abstract void polyline (Graphene.Point[] points, Gdk.RGBA color, float width, bool butt_caps = false, bool rainbow = false);
    public abstract void gradient (Graphene.Rect rect, GradientKind kind, double angle, ColorStop[] stops);
    public abstract void mesh_gradient (Graphene.Rect rect, MeshPoint[] points, double grain);
    public abstract void texture (Gdk.Texture texture, Graphene.Rect dest, bool cover);
    public abstract void surface (Cairo.ImageSurface surface, Graphene.Rect dest, string cache_key);
    public abstract void pixelate (Graphene.Rect rect, double block_size, uint seed);
    public abstract void image (Gdk.Texture texture, Graphene.Rect dest, Graphene.Rect crop, Graphene.Rect frame,
                                Gdk.RGBA matte, float radius);
    public abstract void shadow (Graphene.Rect box, float radius, float sigma, float alpha);
    public abstract void spotlight (Graphene.Rect hole, float radius, Gdk.RGBA dim);
    public abstract void begin_highlight ();
    public abstract void end_highlight ();

    public void fill_rect (Graphene.Rect rect, Gdk.RGBA color, float radius = 0) {
        shape (ShapeKind.RECTANGLE, rect, color, { 0, 0, 0, 0 }, 0, radius);
    }
}
