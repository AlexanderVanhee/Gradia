public class Gd.DrawingOverlay : Gtk.Widget {
    private const float STROKE_SPACING = 2;
    private const float ERASER_SPACING = 4;
    private const float MIN_STROKE_WIDTH = 0.15f;
    private const double PRESSURE_CURVE = 0.7;
    private const float SNAP_REACH = 6;
    private const float SNAP_MAX_SPEED = 0.5f;
    private const float HANDLE_RADIUS = 7;
    private const float TEXT_OUTLINE_GAP = 10;
    private const double TEXT_DRAG_THRESHOLD = 4;
    private bool selecting_text;
    private const float HANDLE_HIT = 10;
    private const float ROTATE_OFFSET = 30;
    private const float ROTATE_RADIUS = 12;
    private const float TILT_RADIUS = 16;
    private const float TILT_DOT_RADIUS = 5;
    private const float MIN_TILT_SPAN = 72;
    private const float MIN_BEND_SPAN = 48;
    private const float MIN_EDGE_HANDLE_SPAN = 36;
    private const float PASTE_OFFSET = 24;
    private const float MIN_SPOTLIGHT_SIZE = 24;
    private const int HIGHLIGHTER_SIZE = 10;
    private const string CLIPBOARD_MIME = "application/x-gradia-annotations";

    public Gee.ArrayList<DrawingAction> actions { get; default = new Gee.ArrayList<DrawingAction> (); }
    public History history { get; private set; }
    public ToolOption options { get; set; default = new ToolOption (DrawingMode.PEN); }
    public double font_size { get; set; default = 22; }
    public bool text_editing { get; private set; }
    public bool lock_screenshot { get; set; default = false; }

    public signal void selection_changed (ToolOption? options);

    public ScreenshotAction screenshot { get; default = new ScreenshotAction (); }

    public ToolOption? selected_picture {
        owned get { return (selection.single is ScreenshotAction) ? null : (selection.single as PictureAction)?.options; }
    }

    public DrawingAction? selected_action {
        owned get { return selection.single; }
        set { selection.set_single (value); }
    }

    private Gtk.Picture? picture_widget;
    private Gtk.Revealer? erase_selected_revealer;

    private Scene scene = new Scene () { fades = true };
    private uint fade_tick;
    private Gdk.Texture? frame;
    private double frame_scale;
    private Graphene.Rect frame_region;
    private float frame_u;
    private float frame_v;

    private bool is_drawing;
    private bool constrain;
    private StrokePoint[] current_stroke = {};
    private Graphene.Point start_point;
    private Graphene.Point end_point;

    private Graphene.Rect? text_line;
    private PixelBuffer? text_pixels;
    private Gdk.Texture? text_pixels_source;

    private Selection selection = new Selection ();
    private SelectionTransform? transform;
    private Graphene.Rect grabbed;
    private Graphene.Rect[] snap_targets = {};
    private Graphene.Point last_drag_point;
    private uint32 last_drag_time;
    private float drag_speed;

    private bool erasing;
    private bool eraser_held;
    private bool stylus_down;
    private Graphene.Point eraser_point;
    private Gee.HashSet<DrawingAction> under_eraser = new Gee.HashSet<DrawingAction> ();
    private bool marquee_active;
    private Graphene.Point marquee_start;
    private Graphene.Point marquee_end;
    private Gee.ArrayList<DrawingAction> marquee_base = new Gee.ArrayList<DrawingAction> ();

    private Gee.ArrayList<DrawingAction> clipboard_actions = new Gee.ArrayList<DrawingAction> ();
    private Gdk.ContentProvider? clipboard_provider;
    private int paste_count;

    private InlineTextEditor editor = new InlineTextEditor ();
    private Gtk.EmojiChooser? emoji_chooser;

    construct {
        focusable = true;
        history = new History (actions, screenshot);

        var stylus = new Gtk.EventControllerLegacy () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        stylus.event.connect (on_stylus_event);
        add_controller (stylus);

        var click = new Gtk.GestureClick () { button = Gdk.BUTTON_PRIMARY };
        click.pressed.connect (on_click);
        add_controller (click);

        var drag = new Gtk.GestureDrag () { button = Gdk.BUTTON_PRIMARY };
        drag.drag_begin.connect (on_drag_begin);
        drag.drag_update.connect (on_drag_update);
        drag.drag_end.connect (on_drag_end);
        add_controller (drag);

        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect (on_motion);
        add_controller (motion);

        var keys = new Gtk.EventControllerKey ();
        editor.attach (keys);
        add_controller (keys);
        editor.redraw.connect (queue_draw);
        editor.finished.connect (on_text_finished);
        editor.emoji_requested.connect (show_emoji_chooser);
        editor.notify["active"].connect (() => {
            text_editing = editor.active;
            if (!editor.active)
                selection.clear ();
        });

        selection.changed.connect (() => {
            if (erase_selected_revealer != null)
                erase_selected_revealer.reveal_child = selection.actions.size > (selection.contains (screenshot) ? 1 : 0);
            selection_changed (selection.single?.options);
            queue_draw ();
        });

        history.changed.connect (() => {
            renumber_stamps ();
            var existing = new Gee.ArrayList<DrawingAction> ();
            existing.add_all (actions);
            existing.add (screenshot);
            selection.retain (existing);
            queue_draw ();
        });
    }

    public override void dispose () {
        editor.finish ();
        emoji_chooser?.unparent ();
        emoji_chooser = null;
        base.dispose ();
    }

    public override void size_allocate (int width, int height, int baseline) {
        emoji_chooser?.present ();
    }

    private void show_emoji_chooser () {
        if (emoji_chooser == null) {
            emoji_chooser = new Gtk.EmojiChooser ();
            emoji_chooser.set_parent (this);
            emoji_chooser.emoji_picked.connect ((emoji) => editor.insert (emoji));
            emoji_chooser.closed.connect (() => grab_focus ());
        }
        Graphene.Point top, bottom;
        editor.text.caret (editor.caret, out top, out bottom);
        var from = units_to_widget (top);
        var to = units_to_widget (bottom);
        emoji_chooser.pointing_to = { (int) to.x, (int) from.y, 1, int.max (1, (int) (to.y - from.y)) };
        emoji_chooser.popup ();
    }

    public override void unrealize () {
        editor.detach ();
        base.unrealize ();
    }

    public void set_picture_reference (Gtk.Picture picture) {
        picture_widget = picture;
        picture.notify["paintable"].connect (() => {
            var c = composition;
            if (c != null)
                c.changed.connect (queue_draw);
            queue_draw ();
        });
    }

    public void set_erase_selected_revealer (Gtk.Revealer revealer) {
        erase_selected_revealer = revealer;
    }

    private Composition? composition {
        get { return picture_widget?.paintable as Composition; }
    }

    private ZoomController? zoom {
        get { return (ZoomController?) get_ancestor (typeof (ZoomController)); }
    }

    private Graphene.Rect image_bounds () {
        return PictureGeometry.picture_display_bounds (picture_widget, this);
    }

    private double canvas_scale () {
        var c = composition;
        if (c == null || c.output_width <= 0)
            return 1.0;
        return image_bounds ().get_width () / c.output_width;
    }

    private double units_scale () {
        var c = composition;
        return canvas_scale () * (c != null ? c.unit_scale : 1.0);
    }

    private float ui_unit () {
        var z = zoom;
        return z != null && z.zoom_level > 0 ? (float) (1 / z.zoom_level) : 1f;
    }

    private Graphene.Point widget_to_units (double x, double y) {
        var c = composition;
        if (c == null)
            return { (float) x, (float) y };
        var b = image_bounds ();
        var s = canvas_scale ();
        double ux, uy;
        c.canvas_to_units ((x - b.get_x ()) / s, (y - b.get_y ()) / s, out ux, out uy);
        return { (float) ux, (float) uy };
    }

    private Graphene.Point units_to_widget (Graphene.Point p) {
        var c = composition;
        if (c == null)
            return p;
        var b = image_bounds ();
        var s = canvas_scale ();
        double cx, cy;
        c.units_to_canvas (p.x, p.y, out cx, out cy);
        return { (float) (b.get_x () + cx * s), (float) (b.get_y () + cy * s) };
    }

    private Graphene.Point[] all_to_widget (Graphene.Point[] points) {
        Graphene.Point[] result = {};
        foreach (var p in points)
            result += units_to_widget (p);
        return result;
    }

    private Graphene.Point drag_point (Gtk.GestureDrag gesture, double dx, double dy) {
        double start_x, start_y;
        gesture.get_start_point (out start_x, out start_y);
        return widget_to_units (start_x + dx, start_y + dy);
    }

    private bool is_point_in_image (double x, double y) {
        return image_bounds ().contains_point ({ (float) x, (float) y });
    }

    private static bool has_modifier (Gtk.EventController controller, Gdk.ModifierType mask) {
        return (controller.get_current_event_state () & mask) != 0;
    }

    private static bool is_current_event (Gtk.EventController controller, Gdk.EventType first, Gdk.EventType second) {
        var type = controller.get_current_event ()?.get_event_type ();
        return type == first || type == second;
    }

    public void set_drawing_mode (DrawingMode mode) {
        var option = options.copy ();
        option.mode = mode;
        options = option;
        reset_for_mode ();
    }

    public void set_tool_option (ToolOption option) {
        var mode_changed = option.mode != options.mode;
        options = option.copy ();
        if (mode_changed)
            reset_for_mode ();
    }

    private void reset_for_mode () {
        editor.finish ();
        transform?.cancel ();
        transform = null;
        if (options.mode != DrawingMode.SELECT)
            selection.clear ();
        is_drawing = false;
        marquee_active = false;
        current_stroke = {};
        text_line = null;
        text_pixels = null;
        text_pixels_source = null;
        queue_draw ();
    }

    private Graphene.Rect? find_text_line (Graphene.Point p) {
        var texture = composition?.display_texture;
        var area = screenshot.bounds ();
        if (texture == null || screenshot.angle != 0 || screenshot.tilted || area.get_width () <= 0 || area.get_height () <= 0)
            return null;
        if (text_pixels == null || text_pixels_source != texture) {
            text_pixels = new PixelBuffer (texture);
            text_pixels_source = texture;
        }
        var sx = texture.width / area.get_width ();
        var sy = texture.height / area.get_height ();
        var x = (int) Math.floorf ((p.x - area.get_x ()) * sx);
        var y = (int) Math.floorf ((p.y - area.get_y ()) * sy);
        float top, bottom;
        if (!TextLineFinder.find (text_pixels, x, y, composition.unit_scale, out top, out bottom))
            return null;
        return Graphene.Rect ().init (area.get_x (), area.get_y () + top / sy, area.get_width (), (bottom - top) / sy);
    }

    private float screen_pixel () {
        return (float) (ui_unit () / units_scale ());
    }

    private StrokePoint stroke_point (Gtk.Gesture gesture, Graphene.Point p) {
        double pressure = 0;
        var event = gesture.get_current_event ();
        var tool = event?.get_device_tool ();
        if (options.mode != DrawingMode.PEN || tool == null || !(Gdk.AxisFlags.PRESSURE in tool.axes)
            || !event.get_axis (Gdk.AxisUse.PRESSURE, out pressure))
            return { p, 1 };
        return { p, MIN_STROKE_WIDTH + (1 - MIN_STROKE_WIDTH) * (float) Math.pow (pressure, PRESSURE_CURVE) };
    }

    private void extend_stroke (StrokePoint p) {
        var last = current_stroke.length - 1;
        if (last > 0 && current_stroke[last].distance (current_stroke[last - 1]) < STROKE_SPACING * screen_pixel ()) {
            p.width = float.max (p.width, current_stroke[last].width);
            current_stroke[last] = p;
        } else {
            current_stroke += p;
        }
    }

    private bool on_stylus_event (Gdk.Event event) {
        var tool = event.get_device_tool ();
        if (tool == null)
            return Gdk.EVENT_PROPAGATE;
        var type = event.get_event_type ();
        var button = (event as Gdk.ButtonEvent)?.get_button () ?? 0;
        var eraser = tool.tool_type == Gdk.DeviceToolType.ERASER;
        var p = event_point (event);

        if (button == Gdk.BUTTON_PRIMARY)
            stylus_down = type == Gdk.EventType.BUTTON_PRESS;
        else if (button == Gdk.BUTTON_SECONDARY)
            eraser_held = type == Gdk.EventType.BUTTON_PRESS;
        else if (type == Gdk.EventType.PROXIMITY_OUT)
            stylus_down = eraser_held = false;

        if (stylus_down && (erasing || eraser || eraser_held))
            erase_to (p);
        else if (erasing)
            end_erasing ();
        return Gdk.EVENT_PROPAGATE;
    }

    private Graphene.Point event_point (Gdk.Event event) {
        double x, y, offset_x, offset_y;
        event.get_position (out x, out y);
        var native = get_native ();
        native.get_surface_transform (out offset_x, out offset_y);
        Graphene.Point p;
        native.compute_point (this, { (float) (x - offset_x), (float) (y - offset_y) }, out p);
        return widget_to_units (p.x, p.y);
    }

    private void erase_to (Graphene.Point p) {
        if (!erasing) {
            grab_focus ();
            reset_for_mode ();
            selection.clear ();
            history.flush ();
            erasing = true;
            eraser_point = p;
            under_eraser.clear ();
        }
        var steps = float.max (1, Math.ceilf (eraser_point.distance (p, null, null) / (ERASER_SPACING * screen_pixel ())));
        for (var i = 1; i <= steps; i++)
            erase_at (eraser_point.interpolate (p, i / steps));
        eraser_point = p;
        queue_draw ();
    }

    private void erase_at (Graphene.Point p) {
        var covered = new Gee.HashSet<DrawingAction> ();
        DrawingAction? target = null;
        foreach (var action in actions) {
            if (!action.hit (p))
                continue;
            covered.add (action);
            if (!under_eraser.contains (action))
                target = action;
        }
        under_eraser = covered;
        actions.remove (target);
    }

    private void end_erasing () {
        erasing = false;
        history.flush ();
        queue_draw ();
    }

    private HighlighterAction? pending_highlight (ToolOption options) {
        if (current_stroke.length < 2)
            return null;
        if (text_line == null) {
            options.size = HIGHLIGHTER_SIZE;
            return new HighlighterAction (StrokePath.smooth (current_stroke, screen_pixel ()), options, constrain);
        }
        if (start_point.x == end_point.x)
            return null;
        var y = text_line.get_y () + text_line.get_height () / 2;
        options.size = int.max (1, (int) Math.ceilf (text_line.get_height () / 2));
        return new HighlighterAction (StrokePoint.even ({ { start_point.x, y }, { end_point.x, y } }), options);
    }

    private void add_action (DrawingAction action) {
        history.flush ();
        actions.add (action);
        history.flush ();
    }

    private void renumber_stamps () {
        var stamps = new Gee.ArrayList<NumberStampAction> ();
        foreach (var action in actions)
            if (action is NumberStampAction)
                stamps.add ((NumberStampAction) action);
        stamps.sort ((a, b) => a.creation_time < b.creation_time ? -1 : (a.creation_time > b.creation_time ? 1 : 0));
        var i = 1;
        foreach (var stamp in stamps)
            stamp.number = i++;
    }

    private int next_stamp_number () {
        var count = 0;
        foreach (var action in actions)
            if (action is NumberStampAction)
                count++;
        return count + 1;
    }

    public bool remove_selected_action () {
        var targets = new Gee.ArrayList<DrawingAction> ();
        targets.add_all (selection.actions);
        editor.finish ();
        history.flush ();
        var removed = actions.remove_all (targets);
        selection.clear ();
        history.flush ();
        return removed;
    }

    public void finish_editing () {
        editor.finish ();
    }

    public void deselect () {
        if (editor.active)
            return;
        transform?.cancel ();
        transform = null;
        selection.clear ();
    }

    public void clear_drawing () {
        editor.cancel ();
        screenshot.key = "";
        screenshot.set_image (null, null);
        actions.clear ();
        selection.clear ();
        history.clear ();
    }

    public bool can_clear {
        get { return !actions.is_empty || screenshot.transformed; }
    }

    public void clear_all () {
        editor.finish ();
        if (!can_clear)
            return;
        history.flush ();
        actions.clear ();
        selection.clear ();
        if (screenshot.transformed)
            screenshot.reset (screenshot.key, screenshot.width, screenshot.height);
        history.flush ();
    }

    public void undo () {
        editor.finish ();
        selection.clear ();
        history.undo ();
    }

    public void redo () {
        editor.finish ();
        selection.clear ();
        history.redo ();
    }

    public bool copy_selection () {
        if (selection.is_empty || editor.active)
            return false;
        clipboard_actions.clear ();
        foreach (var action in actions)
            if (selection.contains (action))
                clipboard_actions.add (action.duplicate ());
        paste_count = 0;
        clipboard_provider = new Gdk.ContentProvider.for_bytes (CLIPBOARD_MIME, new Bytes ("%d".printf (clipboard_actions.size).data));
        get_clipboard ().set_content (clipboard_provider);
        return true;
    }

    public bool has_canvas {
        get { return composition?.image != null; }
    }

    public async void paste_clipboard_image () {
        var texture = yield read_clipboard_texture ();
        if (texture != null)
            yield add_picture (texture);
    }

    public async void add_picture (Gdk.Texture source, Graphene.Point? at = null) {
        var analysis = yield ImageAnalysis.of_async (source);
        var texture = source;
        try {
            texture = yield Renderer.get_default ().to_gpu (source);
        } catch (Error e) {
            warning ("Keeping the picture in memory, GPU upload failed: %s", e.message);
        }
        var c = composition;
        if (c == null)
            return;
        editor.finish ();
        var b = image_bounds ();
        var top_left = widget_to_units (b.get_x (), b.get_y ());
        var bottom_right = widget_to_units (b.get_x () + b.get_width (), b.get_y () + b.get_height ());
        var width = texture.width / c.unit_scale;
        var height = texture.height / c.unit_scale;
        var fit = double.min (1, 0.8 * double.min ((bottom_right.x - top_left.x) / width, (bottom_right.y - top_left.y) / height));
        var half_width = (float) (width * fit / 2);
        var half_height = (float) (height * fit / 2);
        var center = at != null ? widget_to_units (at.x, at.y) : Geometry.midpoint (top_left, bottom_right);
        var picture_options = new ToolOption (DrawingMode.SELECT);
        picture_options.corner_radius = Settings.get_default ().image_corner_radius;
        picture_options.shadow_strength = Settings.get_default ().image_shadow_strength;
        picture_options.auto_balance = Settings.get_default ().image_auto_balance;
        var action = new PictureAction (texture, { center.x - half_width, center.y - half_height },
                                        { center.x + half_width, center.y + half_height }, picture_options, analysis);
        add_action (action);
        if (options.mode == DrawingMode.SELECT) {
            var pasted = new Gee.ArrayList<DrawingAction> ();
            pasted.add (action);
            selection.set_all (pasted);
        } else {
            selection.clear ();
        }
        queue_draw ();
    }

    private static async Gdk.Texture? read_clipboard_texture () {
        var clipboard = Gdk.Display.get_default ().get_clipboard ();
        try {
            var texture = yield ImageIO.read_clipboard (clipboard);
            if (texture != null)
                return texture;
            var value = yield clipboard.read_value_async (typeof (Gdk.FileList), Priority.DEFAULT, null);
            var files = ((Gdk.FileList) value.get_boxed ()).get_files ();
            if (files != null)
                return yield ImageIO.load_async (files.data);
        } catch (Error e) {
            info ("Error reading clipboard image: %s", e.message);
        }
        return null;
    }

    public bool cut_selection () {
        return copy_selection () && remove_selected_action ();
    }

    public bool paste_selection () {
        if (clipboard_actions.is_empty || clipboard_provider == null || get_clipboard ().get_content () != clipboard_provider)
            return false;
        editor.finish ();
        paste_count++;
        var offset = PASTE_OFFSET * ui_unit () / units_scale () * paste_count;
        var now = get_monotonic_time ();
        var pasted = new Gee.ArrayList<DrawingAction> ();
        history.flush ();
        foreach (var source in clipboard_actions) {
            var action = source.duplicate ();
            action.translate (offset, offset);
            if (action is NumberStampAction)
                ((NumberStampAction) action).creation_time = now + pasted.size;
            actions.add (action);
            pasted.add (action);
        }
        history.flush ();
        if (options.mode == DrawingMode.SELECT)
            selection.set_all (pasted);
        else
            selection.clear ();
        return true;
    }

    private DrawingAction? action_at (Graphene.Point p) {
        for (var i = actions.size - 1; i >= 0; i--)
            if (actions[i].hit (p))
                return actions[i];
        return options.mode == DrawingMode.SELECT && !lock_screenshot && screenshot.hit (p) ? screenshot : null;
    }

    private bool selection_hit (Graphene.Point p) {
        return !selection.is_empty && selection.box ().contains (p, (float) (HANDLE_HIT * ui_unit () / units_scale ()));
    }

    private bool grabs_selection (Graphene.Point p, DrawingAction? hit) {
        return selection_hit (p) && (hit == null || selection.contains (hit)
            || (selection.single != null && (hit == screenshot || selection.single.hit (p))));
    }

    private Graphene.Point rotate_knob (Graphene.Point[] corners) {
        var top = Geometry.midpoint (corners[0], corners[1]);
        var dx = corners[1].x - corners[0].x;
        var dy = corners[1].y - corners[0].y;
        var len = float.max (Math.hypotf (dx, dy), 1e-3f);
        var offset = ROTATE_OFFSET * ui_unit ();
        return { top.x + dy / len * offset, top.y - dx / len * offset };
    }

    private Handle[] visible_handles (SelectionBox box) {
        var scale = (float) units_scale () / ui_unit ();
        Handle[] corners = {};
        Handle[] edges = {};
        foreach (var handle in Handle.resize_handles ()) {
            if (handle.is_corner ()) {
                corners += handle;
                continue;
            }
            var span = handle.dx () != 0 ? box.height : box.width;
            var wraps = selection.single is TextAction && handle.dx () != 0;
            if (wraps || (!selection.locks_aspect && span * scale >= MIN_EDGE_HANDLE_SPAN))
                edges += handle;
        }
        foreach (var handle in edges)
            corners += handle;
        return corners;
    }

    private bool tilt_knob_visible (SelectionBox box) {
        var single = selection.single;
        if (single == null || !single.can_tilt)
            return false;
        return float.min (box.width, box.height) * (float) units_scale () / ui_unit () >= MIN_TILT_SPAN;
    }

    private Graphene.Point? bend_knob () {
        var arrow = selection.single as ArrowAction;
        if (arrow == null || arrow.length * units_scale () / ui_unit () < MIN_BEND_SPAN)
            return null;
        return units_to_widget (arrow.to_world (arrow.bend));
    }

    private SelectionBox display_box () {
        var box = selection.box ();
        if (selection.single is TextAction) {
            var pad = 2 * TEXT_OUTLINE_GAP * ui_unit () / (float) units_scale ();
            box.width += pad;
            box.height += pad;
        }
        return box;
    }

    private Handle handle_at (double x, double y) {
        if (selection.is_empty)
            return Handle.NONE;
        var box = display_box ();
        var reach = HANDLE_HIT * ui_unit ();
        var bend = bend_knob ();
        if (bend != null && Math.hypot (bend.x - x, bend.y - y) <= reach)
            return Handle.BEND;
        var knob = rotate_knob (all_to_widget (box.corners ()));
        if (Math.hypot (knob.x - x, knob.y - y) <= ROTATE_RADIUS * ui_unit ())
            return Handle.ROTATE;
        if (tilt_knob_visible (box)) {
            var center = units_to_widget (box.center);
            if (Math.hypot (center.x - x, center.y - y) <= TILT_RADIUS * ui_unit ())
                return Handle.TILT;
        }
        foreach (var handle in visible_handles (box)) {
            var p = units_to_widget (box.handle_point (handle));
            if (Math.hypot (p.x - x, p.y - y) <= reach)
                return handle;
        }
        return Handle.NONE;
    }

    private static string resize_cursor (Handle handle, double box_angle) {
        var direction = Math.atan2 (handle.dy (), handle.dx ()) + box_angle;
        var octant = ((int) Math.round (direction / (Math.PI / 4)) % 4 + 4) % 4;
        switch (octant) {
        case 0:
            return "ew-resize";
        case 1:
            return "nwse-resize";
        case 2:
            return "ns-resize";
        default:
            return "nesw-resize";
        }
    }

    private void start_transform (Handle handle, Graphene.Point p) {
        if (!editor.active)
            history.flush ();
        transform = new SelectionTransform (selection.actions, selection.box (), handle, p);
        last_drag_time = 0;
        drag_speed = 0;
        grabbed = selected_area ().offset_r (-p.x, -p.y);
        snap_targets = handle == Handle.MOVE && selection.actions.all_match ((a) => a is PictureAction) ? picture_areas () : new Graphene.Rect[0];
    }

    private void track_speed (uint32 time, Graphene.Point p) {
        var elapsed = time - last_drag_time;
        if (elapsed == 0)
            return;
        var distance = last_drag_time > 0 ? p.distance (last_drag_point, null, null) / screen_pixel () : 0;
        drag_speed = (drag_speed + distance / elapsed) / 2;
        last_drag_point = p;
        last_drag_time = time;
    }

    private Graphene.Rect selected_area () {
        return Geometry.rect_of_points (selection.box ().corners ());
    }

    private Graphene.Rect[] picture_areas () {
        double x0, y0, x1, y1;
        composition.canvas_to_units (0, 0, out x0, out y0);
        composition.canvas_to_units (composition.output_width, composition.output_height, out x1, out y1);
        Graphene.Rect[] areas = { Graphene.Rect ().init ((float) x0, (float) y0, (float) (x1 - x0), (float) (y1 - y0)) };
        if (!selection.contains (screenshot))
            areas += Geometry.rect_of_points (screenshot.corners ());
        foreach (var action in actions)
            if (action is PictureAction && !selection.contains (action))
                areas += Geometry.rect_of_points (action.corners ());
        return areas;
    }

    private void start_marquee (Graphene.Point p, bool additive) {
        if (!additive)
            selection.clear ();
        marquee_active = true;
        marquee_start = p;
        marquee_end = p;
        marquee_base.clear ();
        marquee_base.add_all (selection.actions);
    }

    private void finish_marquee () {
        marquee_active = false;
        var area = Geometry.rect_of_points ({ marquee_start, marquee_end });
        var picked = new Gee.ArrayList<DrawingAction> ();
        picked.add_all (marquee_base);
        foreach (var action in actions)
            if (!picked.contains (action) && area.intersection (Geometry.rect_of_points (action.corners ()), null))
                picked.add (action);
        selection.set_all (picked);
    }

    private void on_click (Gtk.GestureClick gesture, int n_press, double x, double y) {
        if (erasing)
            return;
        var mode = options.mode;
        var p = widget_to_units (x, y);

        if (editor.active) {
            if (transform != null || handle_at (x, y) != Handle.NONE)
                return;
            if (editor.text.hit (p)) {
                var index = text_index_at (x, y);
                if (n_press == 2)
                    editor.select_word (index);
                else if (n_press > 2)
                    editor.select_line (index);
                else
                    editor.move_caret (index, has_modifier (gesture, Gdk.ModifierType.SHIFT_MASK));
                return;
            }
            editor.finish ();
            if (mode == DrawingMode.TEXT)
                return;
        }

        if (!is_point_in_image (x, y))
            return;
        grab_focus ();

        if (mode == DrawingMode.TEXT && n_press == 1) {
            var text = action_at (p) as TextAction;
            if (text == null) {
                text = new TextAction (p, "", options.copy (), font_size);
                text.place_caret_at (p);
            }
            begin_editing (text, x, y);
        } else if (mode == DrawingMode.SELECT && n_press == 2 && handle_at (x, y) == Handle.TILT) {
            transform?.cancel ();
            transform = null;
            history.flush ();
            selection.single.tilt_to (0, 0);
            history.flush ();
            queue_draw ();
        } else if (mode == DrawingMode.SELECT && n_press == 2) {
            var text = selection.single as TextAction;
            if (text != null && text.hit (p))
                begin_editing (text, x, y);
        }
    }

    private void on_drag_begin (Gtk.GestureDrag gesture, double x, double y) {
        var mode = options.mode;
        if (!is_current_event (gesture, Gdk.EventType.BUTTON_PRESS, Gdk.EventType.TOUCH_BEGIN))
            return;
        if (editor.active) {
            var handle = handle_at (x, y);
            if (handle != Handle.NONE)
                start_transform (handle, widget_to_units (x, y));
            else
                selecting_text = editor.text.hit (widget_to_units (x, y));
            return;
        }
        if (erasing || mode == DrawingMode.TEXT)
            return;
        if (mode != DrawingMode.SELECT && !is_point_in_image (x, y))
            return;

        grab_focus ();
        var p = widget_to_units (x, y);
        constrain = has_modifier (gesture, Gdk.ModifierType.SHIFT_MASK);

        if (mode == DrawingMode.SELECT) {
            begin_select_drag (x, y, p, has_modifier (gesture, Gdk.ModifierType.SHIFT_MASK | Gdk.ModifierType.CONTROL_MASK));
            return;
        }

        text_line = mode == DrawingMode.HIGHLIGHTER ? find_text_line (p) : null;
        is_drawing = true;
        current_stroke = { stroke_point (gesture, p) };
        start_point = p;
        end_point = p;
    }

    public bool can_reselect (Gtk.Gesture gesture, double x, double y) {
        return options.mode == DrawingMode.SELECT && has_modifier (gesture, Gdk.ModifierType.CONTROL_MASK) && action_at (widget_to_units (x, y)) == null;
    }

    private void begin_select_drag (double x, double y, Graphene.Point p, bool additive) {
        var handle = handle_at (x, y);
        if (handle != Handle.NONE) {
            start_transform (handle, p);
            return;
        }

        var hit = action_at (p);
        if (additive) {
            if (hit == null) {
                start_marquee (p, true);
                return;
            }
            selection.toggle (hit);
            if (selection.contains (hit))
                start_transform (Handle.MOVE, p);
            return;
        }

        if (grabs_selection (p, hit)) {
            start_transform (Handle.MOVE, p);
        } else if (hit != null) {
            selection.set_single (hit);
            start_transform (Handle.MOVE, p);
        } else {
            start_marquee (p, false);
        }
    }

    private void on_drag_update (Gtk.GestureDrag gesture, double dx, double dy) {
        var p = drag_point (gesture, dx, dy);
        constrain = has_modifier (gesture, Gdk.ModifierType.SHIFT_MASK);

        if (selecting_text) {
            if (editor.active && Math.hypot (dx, dy) > TEXT_DRAG_THRESHOLD)
                editor.move_caret (editor.text.index_at (p), true);
        } else if (marquee_active) {
            marquee_end = p;
        } else if (transform != null) {
            track_speed (gesture.get_current_event_time (), p);
            if (drag_speed < SNAP_MAX_SPEED && !has_modifier (gesture, Gdk.ModifierType.CONTROL_MASK)) {
                var area = grabbed.offset_r (p.x, p.y);
                var reach = SNAP_REACH * screen_pixel ();
                p.x += AlignmentGuides.snap (area, snap_targets, reach, false);
                p.y += AlignmentGuides.snap (area, snap_targets, reach, true);
            }
            transform.update (p, constrain, selection.locks_aspect);
        } else if (is_drawing) {
            extend_stroke (stroke_point (gesture, p));
            end_point = p;
        } else {
            return;
        }
        queue_draw ();
    }

    private void on_drag_end (Gtk.GestureDrag gesture, double dx, double dy) {
        if (selecting_text) {
            selecting_text = false;
        } else if (marquee_active) {
            finish_marquee ();
        } else if (transform != null) {
            if (!editor.active) {
                if (transform.modified)
                    history.flush ();
                else
                    history.rebase ();
            }
            transform = null;
        } else if (is_drawing) {
            constrain = has_modifier (gesture, Gdk.ModifierType.SHIFT_MASK);
            is_drawing = false;
            var interrupted = is_current_event (gesture, Gdk.EventType.TOUCH_BEGIN, Gdk.EventType.TOUCH_CANCEL);
            var action = interrupted ? null : pending_action ();
            if (action != null)
                add_action (action);
            current_stroke = {};
        }
        queue_draw ();
    }

    private DrawingAction? pending_action () {
        var options = this.options.copy ();
        switch (options.mode) {
        case DrawingMode.PEN:
            return new StrokeAction (StrokePath.smooth (current_stroke, screen_pixel ()), options);
        case DrawingMode.HIGHLIGHTER:
            return pending_highlight (options);
        case DrawingMode.ARROW:
            return new ArrowAction (start_point, end_point, constrain, options);
        case DrawingMode.SQUARE:
            return new RectAction (start_point, end_point, constrain, options);
        case DrawingMode.CIRCLE:
            return new CircleAction (start_point, end_point, constrain, options);
        case DrawingMode.CENSOR:
            return new CensorAction (start_point, end_point, units_scale (), options);
        case DrawingMode.SPOTLIGHT:
            var spotlight = new SpotlightAction (start_point, end_point, constrain, options);
            var box = spotlight.bounds ();
            return float.min (box.get_width (), box.get_height ()) >= MIN_SPOTLIGHT_SIZE ? spotlight : null;
        case DrawingMode.NUMBER:
            var stamp = new NumberStampAction (start_point, next_stamp_number (), options);
            stamp.point_to (end_point);
            return stamp;
        default:
            return null;
        }
    }

    private void on_motion (double x, double y) {
        if (editor.active && (transform != null || handle_at (x, y) != Handle.NONE)) {
            set_cursor_from_name (select_cursor (x, y));
            return;
        }
        switch (options.mode) {
        case DrawingMode.TEXT:
            set_cursor_from_name (is_point_in_image (x, y) ? "text" : "default");
            break;
        case DrawingMode.SELECT:
            set_cursor_from_name (select_cursor (x, y));
            break;
        default:
            set_cursor_from_name (is_point_in_image (x, y) ? "crosshair" : "default");
            break;
        }
    }

    private string select_cursor (double x, double y) {
        var p = widget_to_units (x, y);
        if (editor.active && editor.text.hit (p))
            return "text";
        var handle = transform != null ? transform.handle : handle_at (x, y);
        if (handle == Handle.ROTATE || handle == Handle.TILT || handle == Handle.BEND)
            return transform != null ? "grabbing" : "grab";
        if (handle.is_resize ())
            return resize_cursor (handle, selection.box ().angle);
        var hit = action_at (p);
        if (handle == Handle.MOVE || grabs_selection (p, hit))
            return "move";
        return hit != null ? "pointer" : "default";
    }

    private int text_index_at (double x, double y) {
        return editor.text.index_at (widget_to_units (x, y));
    }

    private void begin_editing (TextAction text, double x, double y) {
        editor.finish ();
        history.flush ();
        selection.clear ();
        editor.begin (this, text, actions.contains (text), 0);
        selection.set_single (text);
        if (text.text != "")
            editor.move_caret (text_index_at (x, y));
        grab_focus ();
    }

    private void on_text_finished (TextAction text) {
        if (text.text == "")
            actions.remove (text);
        else if (!actions.contains (text))
            actions.add (text);
        history.flush ();
    }

    public Scene? export_scene (bool include_annotations = true) {
        var c = composition;
        if (c == null)
            return null;
        var export = new Scene ();
        export.update (c, include_annotations ? actions : new Gee.ArrayList<DrawingAction> (), sync_screenshot (c));
        return export.ready ? export : null;
    }

    private ScreenshotAction sync_screenshot (Composition c) {
        var source = c.get_layout ().source;
        var key = "%p|%g|%g".printf (c.display_texture, source.get_width (), source.get_height ());
        if (screenshot.key != key) {
            screenshot.reset (key, (float) (source.get_width () / c.unit_scale), (float) (source.get_height () / c.unit_scale));
            history.rebase ();
        }
        return screenshot;
    }

    private Gee.List<DrawingAction> visible_actions () {
        var list = new Gee.ArrayList<DrawingAction> ();
        list.add_all (actions);
        if (is_drawing) {
            var pending = pending_action ();
            if (pending != null)
                list.add (pending);
        }
        if (editor.active && !actions.contains (editor.text))
            list.add (editor.text);
        return list;
    }

    private Graphene.Rect? visible_canvas_region (Composition c, Graphene.Rect bounds, double s) {
        var view = Graphene.Rect ().init (0, 0, get_width (), get_height ());
        zoom?.compute_bounds (this, out view);
        var visible = Graphene.Rect ().init ((view.get_x () - bounds.get_x ()) / (float) s, (view.get_y () - bounds.get_y ()) / (float) s,
                                             view.get_width () / (float) s, view.get_height () / (float) s);
        Graphene.Rect region;
        if (!visible.intersection (Graphene.Rect ().init (0, 0, c.output_width, c.output_height), out region))
            return null;
        var left = Math.floorf (region.get_x ());
        var top = Math.floorf (region.get_y ());
        return Graphene.Rect ().init (left, top, Math.ceilf (region.get_x () + region.get_width ()) - left,
                                      Math.ceilf (region.get_y () + region.get_height ()) - top);
    }

    private void schedule_fade_frame () {
        if (!scene.animating || fade_tick != 0)
            return;
        fade_tick = add_tick_callback (() => {
            fade_tick = 0;
            queue_draw ();
            return Source.REMOVE;
        });
    }

    public override void snapshot (Gtk.Snapshot snapshot) {
        var c = composition;
        if (c == null)
            return;

        var bounds = image_bounds ();
        var s = canvas_scale ();
        var dirty = scene.update (c, visible_actions (), sync_screenshot (c));
        schedule_fade_frame ();
        if (!scene.ready || s <= 0)
            return;
        var region = visible_canvas_region (c, bounds, s);
        if (region == null)
            return;

        var z = zoom;
        var render_scale = s * (z != null ? z.zoom_level : 1.0) * get_scale_factor ();
        if (dirty || frame == null || render_scale != frame_scale || !region.equal (frame_region)) {
            try {
                frame = Renderer.get_default ().render_preview (scene.document, render_scale, region, out frame_u, out frame_v);
            } catch (Error e) {
                critical ("Rendering failed: %s", e.message);
                return;
            }
            frame_scale = render_scale;
            frame_region = region;
        }

        var dest = Graphene.Rect ().init ((float) (bounds.get_x () + region.get_x () * s), (float) (bounds.get_y () + region.get_y () * s),
                                          (float) (region.get_width () * s), (float) (region.get_height () * s));
        snapshot.push_clip (dest);
        snapshot.append_texture (frame, Graphene.Rect ().init (dest.get_x (), dest.get_y (),
                                                               dest.get_width () / frame_u, dest.get_height () / frame_v));
        snapshot.pop ();

        var accent = Adw.StyleManager.get_default ().get_accent_color_rgba ();
        if (editor.active)
            snapshot_caret (snapshot, accent);
        if (marquee_active)
            snapshot_marquee (snapshot, accent);
        else if (!selection.is_empty)
            snapshot_selection (snapshot, accent);
    }

    private void snapshot_marquee (Gtk.Snapshot snapshot, Gdk.RGBA accent) {
        var area = Geometry.rect_of_points (all_to_widget ({ marquee_start, marquee_end }));
        var fill = accent;
        fill.alpha = 0.15f;
        snapshot.append_color (fill, area);
        var box = Gsk.RoundedRect ();
        box.init_from_rect (area, 0);
        var w = ui_unit ();
        snapshot.append_border (box, { w, w, w, w }, { accent, accent, accent, accent });
    }

    private void snapshot_outline (Gtk.Snapshot snapshot, Graphene.Point[] corners, Gdk.RGBA accent) {
        var width = corners[0].distance (corners[1], null, null);
        var height = corners[1].distance (corners[2], null, null);
        var w = 2 * ui_unit ();
        var box = Gsk.RoundedRect ();
        box.init_from_rect (Graphene.Rect ().init (-width / 2 - w / 2, -height / 2 - w / 2, width + w, height + w), 0);
        snapshot.save ();
        snapshot.translate (Geometry.midpoint (corners[0], corners[2]));
        snapshot.rotate ((float) (Math.atan2 (corners[1].y - corners[0].y, corners[1].x - corners[0].x) * 180 / Math.PI));
        snapshot.append_border (box, { w, w, w, w }, { accent, accent, accent, accent });
        snapshot.restore ();
    }

    private void snapshot_segment (Gtk.Snapshot snapshot, Graphene.Point from, Graphene.Point to, Gdk.RGBA accent) {
        snapshot.save ();
        snapshot.translate (from);
        snapshot.rotate ((float) (Math.atan2 (to.y - from.y, to.x - from.x) * 180 / Math.PI));
        snapshot.append_color (accent, Graphene.Rect ().init (0, -ui_unit (), from.distance (to, null, null), 2 * ui_unit ()));
        snapshot.restore ();
    }

    private void snapshot_caret (Gtk.Snapshot snapshot, Gdk.RGBA accent) {
        var text = editor.text;
        var quads = text.selection_quads (editor.selection_start, editor.selection_end);
        var fill = accent;
        fill.alpha = 0.35f;
        for (var i = 0; i < quads.length; i += 4) {
            var path = new Gsk.PathBuilder ();
            for (var j = 0; j < 4; j++) {
                var point = units_to_widget (quads[i + j]);
                if (j == 0)
                    path.move_to (point.x, point.y);
                else
                    path.line_to (point.x, point.y);
            }
            path.close ();
            snapshot.append_fill (path.to_path (), Gsk.FillRule.WINDING, fill);
        }
        if (!editor.caret_visible)
            return;
        Graphene.Point top, bottom;
        text.caret (editor.caret, out top, out bottom);
        snapshot_segment (snapshot, units_to_widget (top), units_to_widget (bottom), accent);
    }

    private void snapshot_selection (Gtk.Snapshot snapshot, Gdk.RGBA accent) {
        var box = display_box ();
        var corners = all_to_widget (box.corners ());
        snapshot_outline (snapshot, corners, accent);

        var knob = rotate_knob (corners);
        snapshot_segment (snapshot, Geometry.midpoint (corners[0], corners[1]), knob, accent);
        foreach (var handle in visible_handles (box))
            snapshot_handle (snapshot, units_to_widget (box.handle_point (handle)), accent);
        snapshot_rotate_button (snapshot, knob, accent);
        var bend = bend_knob ();
        if (bend != null)
            snapshot_handle (snapshot, bend, accent);
        if (tilt_knob_visible (box))
            snapshot_tilt_knob (snapshot, box, selection.single, accent);
        if (transform != null && transform.modified)
            AlignmentGuides.foreach_line (selected_area (), snap_targets, (from, to) => {
                snapshot_segment (snapshot, units_to_widget (from), units_to_widget (to), accent);
            });
    }

    private void snapshot_tilt_knob (Gtk.Snapshot snapshot, SelectionBox box, DrawingAction action, Gdk.RGBA accent) {
        var u = ui_unit ();
        var center = units_to_widget (box.center);
        var r = TILT_RADIUS * u;
        var w = 2 * u;
        var circle = Gsk.RoundedRect ();
        circle.init_from_rect (Graphene.Rect ().init (center.x - r, center.y - r, 2 * r, 2 * r), r);
        snapshot.append_outset_shadow (circle, { 0, 0, 0, 0.3f }, 0, u, 0, 3 * u);
        snapshot.push_rounded_clip (circle);
        snapshot.append_color (accent, circle.bounds);
        snapshot.pop ();
        Gdk.RGBA white = { 1, 1, 1, 1 };
        snapshot.append_border (circle, { w, w, w, w }, { white, white, white, white });

        var dot_r = TILT_DOT_RADIUS * u;
        var reach = r - dot_r - 2 * w;
        var lx = (float) (action.tilt_y / DrawingAction.MAX_TILT) * reach;
        var ly = (float) (action.tilt_x / DrawingAction.MAX_TILT) * reach;
        var ca = (float) Math.cos (box.angle);
        var sa = (float) Math.sin (box.angle);
        var dot_x = center.x + lx * ca - ly * sa;
        var dot_y = center.y + lx * sa + ly * ca;
        var dot = Gsk.RoundedRect ();
        dot.init_from_rect (Graphene.Rect ().init (dot_x - dot_r, dot_y - dot_r, 2 * dot_r, 2 * dot_r), dot_r);
        snapshot.push_rounded_clip (dot);
        snapshot.append_color (white, dot.bounds);
        snapshot.pop ();
    }

    private void snapshot_rotate_button (Gtk.Snapshot snapshot, Graphene.Point center, Gdk.RGBA accent) {
        var u = ui_unit ();
        var r = ROTATE_RADIUS * u;
        var circle = Gsk.RoundedRect ();
        circle.init_from_rect (Graphene.Rect ().init (center.x - r, center.y - r, 2 * r, 2 * r), r);
        snapshot.append_outset_shadow (circle, { 0, 0, 0, 0.3f }, 0, u, 0, 3 * u);
        snapshot.push_rounded_clip (circle);
        snapshot.append_color (accent, circle.bounds);
        snapshot.pop ();

        var size = 14 * u;
        var icon = Gtk.IconTheme.get_for_display (get_display ())
            .lookup_icon ("object-rotate-right-symbolic", null, 14, (int) Math.ceil (u * scale_factor), get_direction (), 0);
        snapshot.save ();
        snapshot.translate ({ center.x - size / 2, center.y - size / 2 });
        icon.snapshot_symbolic (snapshot, size, size, { { 1, 1, 1, 1 } });
        snapshot.restore ();
    }

    private void snapshot_handle (Gtk.Snapshot snapshot, Graphene.Point center, Gdk.RGBA accent) {
        var u = ui_unit ();
        var r = HANDLE_RADIUS * u;
        var w = 2 * u;
        var circle = Gsk.RoundedRect ();
        circle.init_from_rect (Graphene.Rect ().init (center.x - r, center.y - r, 2 * r, 2 * r), r);
        snapshot.push_rounded_clip (circle);
        snapshot.append_color ({ 1, 1, 1, 1 }, circle.bounds);
        snapshot.pop ();
        snapshot.append_border (circle, { w, w, w, w }, { accent, accent, accent, accent });
    }
}
