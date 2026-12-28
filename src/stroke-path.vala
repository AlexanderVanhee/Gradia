public struct Gd.StrokePoint {
    public Graphene.Point at;
    public float width;

    public static StrokePoint[] even (Graphene.Point[] points) {
        StrokePoint[] result = {};
        foreach (var p in points)
            result += StrokePoint () { at = p, width = 1 };
        return result;
    }

    public float distance (StrokePoint other) {
        return at.distance (other.at, null, null);
    }

    public StrokePoint mix (StrokePoint other, float t) {
        return { { at.x + (other.at.x - at.x) * t, at.y + (other.at.y - at.y) * t }, width + (other.width - width) * t };
    }
}

namespace Gd.StrokePath {
    private const float TOLERANCE = 0.05f;
    private const int MAX_STEPS = 32;
    private const float JITTER_RANGE = 10;
    private const int JITTER_PASSES = 4;

    public StrokePoint[] smooth (StrokePoint[] input, float pixel) {
        var points = input;
        for (var pass = 0; pass < JITTER_PASSES; pass++) {
            var source = points;
            for (var i = 1; i + 1 < source.length; i++) {
                var reach = float.max (source[i].distance (source[i - 1]), source[i].distance (source[i + 1]));
                var amount = 0.5f * (1 - reach / (JITTER_RANGE * pixel)).clamp (0, 1);
                points[i] = source[i].mix (source[i - 1].mix (source[i + 1], 0.5f), amount);
            }
        }

        StrokePoint[] result = { points[0] };
        for (var i = 0; i + 1 < points.length; i++) {
            var a = points[i];
            var b = points[i + 1];
            var c1 = control (points[int.max (i - 1, 0)], a, b);
            var c2 = control (points[int.min (i + 2, points.length - 1)], b, a);
            var bend = float.max (a.mix (c2, 0.5f).distance (c1), c1.mix (b, 0.5f).distance (c2));
            var steps = ((int) Math.ceilf (Math.sqrtf (1.5f * bend / TOLERANCE))).clamp (1, MAX_STEPS);
            for (var step = 1; step <= steps; step++) {
                var t = (float) step / steps;
                var middle = c1.mix (c2, t);
                result += a.mix (c1, t).mix (middle, t).mix (middle.mix (c2.mix (b, t), t), t);
            }
        }
        return result;
    }

    private StrokePoint control (StrokePoint before, StrokePoint from, StrokePoint to) {
        var d1 = before.distance (from);
        var d2 = from.distance (to);
        if (d1 * d2 == 0)
            return from;
        float x1 = from.at.x - before.at.x, y1 = from.at.y - before.at.y;
        float x2 = to.at.x - from.at.x, y2 = to.at.y - from.at.y;
        var straightness = (2 * (x1 * x2 + y1 * y2) / (d1 * d2)).clamp (0, 1);
        var scale = straightness / (3 * (d1 + Math.sqrtf (d1 * d2)));
        return { { from.at.x + (d1 * x2 + d2 * x1) * scale, from.at.y + (d1 * y2 + d2 * y1) * scale }, from.width };
    }
}
