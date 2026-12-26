public delegate Graphene.Point Gd.PointMap (Graphene.Point p);

namespace Gd.Geometry {
    public Graphene.Rect rect_of_points (Graphene.Point[] points, float pad = 0) {
        if (points.length == 0)
            return Graphene.Rect ().init (0, 0, 0, 0);
        float x0 = float.MAX, y0 = float.MAX, x1 = -float.MAX, y1 = -float.MAX;
        foreach (var p in points) {
            x0 = float.min (x0, p.x);
            y0 = float.min (y0, p.y);
            x1 = float.max (x1, p.x);
            y1 = float.max (y1, p.y);
        }
        return Graphene.Rect ().init (x0 - pad, y0 - pad, x1 - x0 + 2 * pad, y1 - y0 + 2 * pad);
    }

    public Graphene.Point center (Graphene.Rect r) {
        return { r.get_x () + r.get_width () / 2, r.get_y () + r.get_height () / 2 };
    }

    public Graphene.Point midpoint (Graphene.Point a, Graphene.Point b) {
        return { (a.x + b.x) / 2, (a.y + b.y) / 2 };
    }

    public Graphene.Point rotate (Graphene.Point p, Graphene.Point pivot, double angle) {
        var cs = (float) Math.cos (angle);
        var sn = (float) Math.sin (angle);
        var dx = p.x - pivot.x;
        var dy = p.y - pivot.y;
        return { pivot.x + cs * dx - sn * dy, pivot.y + sn * dx + cs * dy };
    }

    public double segment_distance (Graphene.Point p, Graphene.Point a, Graphene.Point b) {
        var dx = b.x - a.x;
        var dy = b.y - a.y;
        var len_sq = dx * dx + dy * dy;
        var t = len_sq > 0 ? (((p.x - a.x) * dx + (p.y - a.y) * dy) / len_sq).clamp (0, 1) : 0;
        return Math.hypot (p.x - (a.x + t * dx), p.y - (a.y + t * dy));
    }
}
