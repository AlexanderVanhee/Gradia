public class Gd.GradientView : Gtk.Widget {
    public Gradient? gradient { get; set; }

    construct {
        notify["gradient"].connect (queue_draw);
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        if (gradient == null || gradient.steps.length < 2)
            return;

        Gsk.ColorStop[] stops = {};
        var offset = 0.0f;
        foreach (var step in gradient.steps) {
            var color = Gdk.RGBA ();
            color.parse (step.color);
            offset = ((float) step.position).clamp (offset, 1);
            stops += Gsk.ColorStop () { offset = offset, color = color };
        }

        var bounds = Graphene.Rect ().init (0, 0, get_width (), get_height ());
        var center = bounds.get_center ();
        if (gradient.mode == "radial") {
            var radius = Math.hypotf (center.x, center.y);
            snapshot.append_radial_gradient (bounds, center, radius, radius, 0, 1, stops);
        } else if (gradient.mode == "conic") {
            snapshot.append_conic_gradient (bounds, center, (float) gradient.angle, stops);
        } else {
            var angle = (float) (gradient.angle * Math.PI / 180);
            var x = Math.sinf (angle);
            var y = -Math.cosf (angle);
            var reach = Math.fabsf (center.x * x) + Math.fabsf (center.y * y);
            snapshot.append_linear_gradient (bounds, { center.x - x * reach, center.y - y * reach },
                                             { center.x + x * reach, center.y + y * reach }, stops);
        }
    }
}
