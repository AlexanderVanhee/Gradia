public enum Gd.Handle {
    NONE,
    MOVE,
    ROTATE,
    TILT,
    BEND,
    NORTH,
    NORTH_EAST,
    EAST,
    SOUTH_EAST,
    SOUTH,
    SOUTH_WEST,
    WEST,
    NORTH_WEST;

    public static Handle[] resize_handles () {
        return { NORTH_WEST, NORTH, NORTH_EAST, EAST, SOUTH_EAST, SOUTH, SOUTH_WEST, WEST };
    }

    public int dx () {
        switch (this) {
        case NORTH_EAST:
        case EAST:
        case SOUTH_EAST:
            return 1;
        case NORTH_WEST:
        case WEST:
        case SOUTH_WEST:
            return -1;
        default:
            return 0;
        }
    }

    public int dy () {
        switch (this) {
        case SOUTH_WEST:
        case SOUTH:
        case SOUTH_EAST:
            return 1;
        case NORTH_WEST:
        case NORTH:
        case NORTH_EAST:
            return -1;
        default:
            return 0;
        }
    }

    public bool is_resize () {
        return dx () != 0 || dy () != 0;
    }

    public bool is_corner () {
        return dx () != 0 && dy () != 0;
    }
}

public struct Gd.SelectionBox {
    public Graphene.Point center;
    public float width;
    public float height;
    public double angle;

    public static SelectionBox around (Gee.List<DrawingAction> actions) {
        if (actions.size == 1) {
            var action = actions[0];
            var r = action.bounds ();
            return { action.pivot (), r.get_width (), r.get_height (), action.angle };
        }
        Graphene.Point[] points = {};
        foreach (var action in actions)
            foreach (var p in action.corners ())
                points += p;
        var r = Geometry.rect_of_points (points);
        return { Geometry.center (r), r.get_width (), r.get_height (), 0 };
    }

    public Graphene.Point to_world (Graphene.Point local) {
        return Geometry.rotate ({ center.x + local.x, center.y + local.y }, center, angle);
    }

    public Graphene.Point to_box (Graphene.Point p) {
        var q = Geometry.rotate (p, center, -angle);
        return { q.x - center.x, q.y - center.y };
    }

    public Graphene.Point handle_point (Handle handle) {
        return to_world ({ handle.dx () * width / 2, handle.dy () * height / 2 });
    }

    public Graphene.Point[] corners () {
        return { handle_point (Handle.NORTH_WEST), handle_point (Handle.NORTH_EAST),
                 handle_point (Handle.SOUTH_EAST), handle_point (Handle.SOUTH_WEST) };
    }

    public bool contains (Graphene.Point p, float pad) {
        var q = to_box (p);
        return q.x.abs () <= width / 2 + pad && q.y.abs () <= height / 2 + pad;
    }
}

public class Gd.Selection : Object {
    private Gee.ArrayList<DrawingAction> items = new Gee.ArrayList<DrawingAction> ();

    public signal void changed ();

    public Gee.List<DrawingAction> actions {
        owned get { return items.read_only_view; }
    }

    public bool is_empty {
        get { return items.is_empty; }
    }

    public DrawingAction? single {
        owned get { return items.size == 1 ? items[0] : null; }
    }

    public bool locks_aspect {
        get { return items.size == 1 && items[0].keeps_aspect; }
    }

    public bool contains (DrawingAction action) {
        return items.contains (action);
    }

    public SelectionBox box () {
        return SelectionBox.around (items);
    }

    public void set_single (DrawingAction? action) {
        items.clear ();
        if (action != null)
            items.add (action);
        changed ();
    }

    public void set_all (Gee.Collection<DrawingAction> actions) {
        items.clear ();
        items.add_all (actions);
        changed ();
    }

    public void toggle (DrawingAction action) {
        if (!items.remove (action))
            items.add (action);
        changed ();
    }

    public void clear () {
        if (items.is_empty)
            return;
        items.clear ();
        changed ();
    }

    public void retain (Gee.Collection<DrawingAction> existing) {
        if (items.retain_all (existing))
            changed ();
    }
}

public class Gd.SelectionTransform : Object {
    private const float MIN_EXTENT = 1;
    private const double MIN_SCALE = 0.01;
    private const double ROTATION_SNAP = Math.PI / 12;

    public Handle handle { get; construct; }

    private DrawingAction[] targets = {};
    private DrawingAction[] originals = {};
    private SelectionBox box;
    private Graphene.Point start;
    private Graphene.Point grab_offset;

    public bool modified { get; private set; }

    public SelectionTransform (Gee.List<DrawingAction> actions, SelectionBox box, Handle handle, Graphene.Point start) {
        Object (handle: handle);
        foreach (var action in actions) {
            targets += action;
            originals += action.duplicate ();
        }
        this.box = box;
        this.start = start;
        var anchor = handle.is_resize () ? box.handle_point (handle) : start;
        grab_offset = { anchor.x - start.x, anchor.y - start.y };
    }

    public void update (Graphene.Point pointer, bool constrain, bool lock_aspect) {
        if (pointer.equal (start)) {
            cancel ();
            return;
        }
        if (handle == Handle.MOVE)
            move (pointer, constrain);
        else if (handle == Handle.ROTATE)
            rotate (pointer, constrain);
        else if (handle == Handle.TILT)
            tilt (pointer, constrain);
        else if (handle == Handle.BEND)
            bend (pointer);
        else
            resize (pointer, constrain || lock_aspect);
    }

    public void cancel () {
        for (var i = 0; i < targets.length; i++)
            targets[i].restore (originals[i]);
        modified = false;
    }

    private void move (Graphene.Point pointer, bool constrain) {
        var dx = pointer.x - start.x;
        var dy = pointer.y - start.y;
        if (constrain) {
            if (dx.abs () > dy.abs ())
                dy = 0;
            else
                dx = 0;
        }
        apply ((p) => Graphene.Point () { x = p.x + dx, y = p.y + dy }, 1, 1, 0);
    }

    private void rotate (Graphene.Point pointer, bool snap) {
        var c = box.center;
        var turn = Math.atan2 (pointer.y - c.y, pointer.x - c.x) - Math.atan2 (start.y - c.y, start.x - c.x);
        if (snap) {
            var base_angle = targets.length == 1 ? originals[0].angle : 0;
            turn = Math.round ((base_angle + turn) / ROTATION_SNAP) * ROTATION_SNAP - base_angle;
        }
        apply ((p) => Geometry.rotate (p, c, turn), 1, 1, turn);
    }

    private void tilt (Graphene.Point pointer, bool constrain) {
        if (targets.length != 1)
            return;
        var from = box.to_box (start);
        var to = box.to_box (pointer);
        var dx = to.x - from.x;
        var dy = to.y - from.y;
        if (constrain) {
            if (dx.abs () > dy.abs ())
                dy = 0;
            else
                dx = 0;
        }
        var reach = float.max (float.min (box.width, box.height) / 2, 1);
        var original = originals[0];
        targets[0].restore (original);
        targets[0].tilt_to (original.tilt_x + dy / reach * DrawingAction.MAX_TILT,
                            original.tilt_y + dx / reach * DrawingAction.MAX_TILT);
        modified = true;
    }

    private void bend (Graphene.Point pointer) {
        var arrow = (ArrowAction) targets[0];
        arrow.restore (originals[0]);
        var from = arrow.to_world (arrow.bend);
        arrow.bend_to ({ from.x + pointer.x - start.x, from.y + pointer.y - start.y });
        modified = true;
    }

    private void resize (Graphene.Point pointer, bool keep_ratio) {
        var q = box.to_box ({ pointer.x + grab_offset.x, pointer.y + grab_offset.y });
        var dx = handle.dx ();
        var dy = handle.dy ();
        var w = box.width;
        var h = box.height;
        Graphene.Point anchor = { -dx * w / 2, -dy * h / 2 };

        var text = targets.length == 1 ? targets[0] as TextAction : null;
        if (text != null && dy == 0) {
            text.restore (originals[0]);
            text.set_box_width ((q.x - anchor.x) * dx);
            var r = text.bounds ();
            text.move_pivot_to (box.to_world ({ anchor.x + dx * r.get_width () / 2, -h / 2 + r.get_height () / 2 }));
            modified = true;
            return;
        }

        double sx = 1, sy = 1;
        if (keep_ratio && handle.is_corner ()) {
            var s = ((q.x - anchor.x) * dx * w + (q.y - anchor.y) * dy * h) / double.max (w * w + h * h, 1e-6);
            sx = sy = double.max (s, MIN_SCALE);
        } else {
            if (dx != 0 && w > MIN_EXTENT)
                sx = double.max ((q.x - anchor.x) * dx, MIN_EXTENT) / w;
            if (dy != 0 && h > MIN_EXTENT)
                sy = double.max ((q.y - anchor.y) * dy, MIN_EXTENT) / h;
        }

        var frame = box;
        apply ((p) => {
            var u = frame.to_box (p);
            return frame.to_world ({ (float) (anchor.x + (u.x - anchor.x) * sx), (float) (anchor.y + (u.y - anchor.y) * sy) });
        }, sx, sy, 0);
    }

    private void apply (PointMap map, double sx, double sy, double turn) {
        for (var i = 0; i < targets.length; i++) {
            var target = targets[i];
            var original = originals[i];
            target.restore (original);
            var destination = map (original.pivot ());
            if (sx != 1 || sy != 1) {
                double lx, ly;
                local_scale (sx, sy, original.angle - box.angle, out lx, out ly);
                target.resize (lx, ly);
            }
            target.rotate_to (original.angle + turn);
            target.move_pivot_to (destination);
        }
        modified = true;
    }

    private static void local_scale (double sx, double sy, double relative, out double lx, out double ly) {
        var c = Math.cos (relative).abs ();
        var s = Math.sin (relative).abs ();
        if (s < 1e-3) {
            lx = sx;
            ly = sy;
        } else if (c < 1e-3) {
            lx = sy;
            ly = sx;
        } else {
            lx = ly = Math.sqrt (sx * sy);
        }
    }
}
