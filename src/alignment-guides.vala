namespace Gd.AlignmentGuides {
    private const float EPSILON = 0.05f;

    public delegate void LineFunc (Graphene.Point from, Graphene.Point to);

    private float edge (Graphene.Rect r, int index, bool vertical) {
        return vertical ? r.get_y () + r.get_height () * index / 2 : r.get_x () + r.get_width () * index / 2;
    }

    public float snap (Graphene.Rect moving, Graphene.Rect[] targets, float reach, bool vertical) {
        var best = 2 * reach;
        foreach (var target in targets) {
            for (var i = 0; i < 3; i++) {
                for (var j = i % 2; j < 3; j += 2) {
                    var gap = edge (target, j, vertical) - edge (moving, i, vertical);
                    if (gap.abs () < best.abs ())
                        best = gap;
                }
            }
        }
        return Math.copysignf (float.min (best.abs (), 2 * reach - best.abs ()), best);
    }

    public void foreach_line (Graphene.Rect moving, Graphene.Rect[] targets, LineFunc func) {
        foreach (var target in targets) {
            var span = target.union (moving);
            for (var i = 0; i < 3; i++) {
                var x = edge (moving, i, false);
                var y = edge (moving, i, true);
                for (var j = i % 2; j < 3; j += 2) {
                    if ((edge (target, j, false) - x).abs () < EPSILON)
                        func ({ x, edge (span, 0, true) }, { x, edge (span, 2, true) });
                    if ((edge (target, j, true) - y).abs () < EPSILON)
                        func ({ edge (span, 0, false), y }, { edge (span, 2, false), y });
                }
            }
        }
    }
}
