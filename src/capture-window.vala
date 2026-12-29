public class Gd.CaptureWindow : Gtk.ApplicationWindow {
    private const int GAP = 8;
    private const int HANDLE_GAP = CropOverlay.HANDLE_SIZE / 2 + GAP;
    private const uint MAP_DELAY = 150;
    private const uint FADE_TIME = 200;
    private const int COPY_SIZE = 48;
    private const double UNIT_SIZE = 0.5;
    private const int MIN_SIZE = 3;
    private const int MAX_SIZE = 50;
    private const int SCALE_WIDTH = 172;
    private const int MIN_SCALE_WIDTH = 80;
    private const int CHAR_WIDTH = 9;

    private CaptureSession session;
    private Gdk.Monitor monitor;
    private Gdk.Texture? texture;
    private Composition composition = new Composition () { frame_enabled = false, frame_progress = 0 };

    private Gtk.Overlay overlay = new Gtk.Overlay () { opacity = 0 };
    private Adw.TimedAnimation? dim_fade;
    private bool mapped = false;
    private Gtk.Picture picture = new Gtk.Picture () { content_fit = Gtk.ContentFit.FILL };
    private DrawingOverlay drawing = new DrawingOverlay () { can_target = false, lock_screenshot = true };
    private CropOverlay area = new CropOverlay () { freehand = true, interactive = true };
    private enum BarsSide {
        BELOW,
        ABOVE,
        INSIDE
    }

    private class BarBox : Gtk.Box {
        public override bool contains (double x, double y) {
            return false;
        }
    }

    private class BarStack : Gtk.Widget {
        public Gtk.Widget row { get; construct; }
        public Gtk.Widget main { get; construct; }
        public Gtk.Widget first { get; construct; }
        public bool style_above { get; set; default = false; }
        public double progress { get; set; default = 1; }

        private Gtk.Widget? page;
        private Gtk.Widget? previous;
        private Adw.TimedAnimation fade;

        public BarStack (Gtk.Widget row, Gtk.Widget main, Gtk.Widget first) {
            Object (row: row, main: main, first: first);
            row.set_parent (this);
            fade = new Adw.TimedAnimation (this, 0, 1, FADE_TIME, new Adw.PropertyAnimationTarget (this, "progress"));
            fade.done.connect (drop_previous);
            notify["style-above"].connect (queue_allocate);
            notify["progress"].connect (queue_draw);
        }

        public override void dispose () {
            Gtk.Widget? child;
            while ((child = get_first_child ()) != null)
                child.unparent ();
            base.dispose ();
        }

        public void add_page (Gtk.Widget page) {
            page.set_parent (this);
            keep_focus_on_click (page);
            page.set_child_visible (false);
        }

        public void show_page (Gtk.Widget? next) {
            if (next == page)
                return;
            drop_previous ();
            previous = page;
            page = next;
            if (previous != null)
                previous.can_target = previous.can_focus = false;
            if (page != null) {
                page.can_target = page.can_focus = true;
                page.set_child_visible (true);
            }
            queue_resize ();
            progress = 0;
            fade.play ();
        }

        public static void keep_focus_on_click (Gtk.Widget widget) {
            widget.focus_on_click = false;
            for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ())
                if (!(child is Gtk.Popover))
                    keep_focus_on_click (child);
        }

        private void drop_previous () {
            previous?.set_child_visible (false);
            previous = null;
        }

        public override bool contains (double x, double y) {
            return false;
        }

        public override Gtk.SizeRequestMode get_request_mode () {
            return Gtk.SizeRequestMode.CONSTANT_SIZE;
        }

        public override void measure (Gtk.Orientation orientation, int for_size, out int minimum, out int natural,
                                      out int minimum_baseline, out int natural_baseline) {
            row.measure (orientation, -1, null, out natural, null, null);
            if (orientation == Gtk.Orientation.VERTICAL)
                natural = 2 * natural + GAP;
            minimum = natural;
            minimum_baseline = natural_baseline = -1;
        }

        public override void size_allocate (int width, int height, int baseline) {
            Gtk.Requisition main_size, first_size;
            main.get_preferred_size (null, out main_size);
            first.get_preferred_size (null, out first_size);

            var bar_height = (height - GAP) / 2;
            var row_y = style_above ? bar_height + GAP : 0;
            row.allocate_size ({ 0, row_y, width, bar_height }, -1);

            foreach (var style in new Gtk.Widget?[] { previous, page }) {
                if (style == null)
                    continue;
                Gtk.Requisition size;
                style.get_preferred_size (null, out size);
                var space = size.width <= first_size.width ? first_size.width : main_size.width;
                style.allocate_size ({ (space - size.width) / 2, bar_height + GAP - row_y, size.width, bar_height }, -1);
            }
        }

        public override void snapshot (Gtk.Snapshot snapshot) {
            snapshot_child (row, snapshot);
            snapshot.push_cross_fade (progress);
            if (previous != null)
                snapshot_child (previous, snapshot);
            snapshot.pop ();
            if (page != null)
                snapshot_child (page, snapshot);
            snapshot.pop ();
        }
    }

    private class ToolButton : Gtk.ToggleButton {
        public ToolLayout layout { get; construct; }

        public ToolButton (ToolLayout layout) {
            Object (layout: layout, icon_name: layout.icon, tooltip_text: layout.mode.label ());
        }
    }

    private class StylePage : Gtk.Box {
        private QuickColorPicker colors = new QuickColorPicker ();
        private Gtk.Scale scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, MIN_SIZE, MAX_SIZE, 1) { width_request = SCALE_WIDTH };
        private CaptureFontButton? font;
        private Gtk.Widget[] controls = {};
        private string[] properties = {};
        private string[] fields = {};
        private Binding[] bindings = {};
        private ToolOption? option;
        private ulong notify_handler;

        public signal void changed ();

        public StylePage (ToolLayout layout) {
            Object (spacing: 6, css_classes: new string[] { "toolbar", "capture-bar", "capture-style" });
            colors.set_color_list (layout.primary_color_list);
            colors.visible = layout.has_primary_color;
            scale.visible = layout.has_scale;
            append (colors);
            append (scale);
            colors.color_changed.connect ((color) => layout.set_primary_color (option, color, colors.selected_index));

            switch (layout.shown_stack) {
            case "fill":
                add_control (new CaptureColorButton ("fill-symbolic", _("Fill Color"), layout.secondary_color_list), "color", "fill-color");
                break;
            case "text":
                add_control (new CaptureColorButton ("fill-symbolic", _("Background Color"), layout.secondary_color_list), "color", "fill-color");
                add_control (new CaptureColorButton ("outline-color-symbolic", _("Outline Color"), layout.secondary_color_list), "color", "border-color");
                font = new CaptureFontButton ();
                add_control (font, "font", "font");
                break;
            case "line":
                add_control (new CaptureLineStyle (), "line-style", "line-style");
                break;
            }
        }

        private void add_control (Gtk.Widget control, string property, string field) {
            if (controls.length == 0)
                append (new Gtk.Separator (Gtk.Orientation.VERTICAL) { css_classes = { "capture-divider" } });
            controls += control;
            properties += property;
            fields += field;
            append (control);
        }

        public void fit (int excess) {
            if (scale.visible) {
                scale.width_request = (SCALE_WIDTH - excess).clamp (MIN_SCALE_WIDTH, SCALE_WIDTH);
                excess -= SCALE_WIDTH - scale.width_request;
            }
            if (font != null)
                font.max_chars = int.max (4, CaptureFontButton.MAX_CHARS - (excess + CHAR_WIDTH - 1) / CHAR_WIDTH);
        }

        public void load (ToolOption option) {
            if (this.option != null)
                this.option.disconnect (notify_handler);
            foreach (var binding in bindings)
                binding.unbind ();
            bindings = { option.bind_property ("size", scale.adjustment, "value", BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL) };
            for (var i = 0; i < controls.length; i++)
                bindings += option.bind_property (fields[i], controls[i], properties[i], BindingFlags.SYNC_CREATE | BindingFlags.BIDIRECTIONAL);
            colors.color = option.primary_color;
            this.option = option;
            notify_handler = option.notify.connect (() => changed ());
        }
    }

    private BarStack bars;
    private Gdk.Rectangle bars_position = {};
    private Gtk.Box row = new BarBox () { spacing = GAP };
    private Gtk.Box main_row = new BarBox () { spacing = GAP };
    private Gtk.Box toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { css_classes = { "toolbar", "capture-bar" } };
    private HashTable<ToolLayout, StylePage> style_pages = new HashTable<ToolLayout, StylePage> (null, null);
    private Gtk.Label size_label = new Gtk.Label (null) { css_classes = { "numeric", "capture-label" } };
    private Gtk.Revealer hint_revealer = new Gtk.Revealer () {
        transition_type = Gtk.RevealerTransitionType.CROSSFADE, transition_duration = 200, can_target = false,
        halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER
    };
    private Gtk.Revealer size_revealer = new Gtk.Revealer () {
        transition_type = Gtk.RevealerTransitionType.CROSSFADE, transition_duration = 200, can_target = false
    };
    private Gtk.Box tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2) { sensitive = false };
    private Gtk.Box history = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2) { css_classes = { "toolbar", "capture-bar" } };
    private Gtk.Button clear = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
        tooltip_text = _("Clear All"), sensitive = false
    };
    private ToolButton[] tool_buttons = {};
    private ToolOption? option;
    private ToolOption? selected_option;

    private bool canvas_requested = false;

    public CaptureWindow (App app, CaptureSession session, Gdk.Monitor monitor) {
        Object (application: app, decorated: false, title: _("Take a Screenshot"), transient_for: session.anchor,
                default_width: 1, default_height: 1);
        this.session = session;
        this.monitor = monitor;
        add_css_class ("capture");

        area.set_picture_reference (picture);
        drawing.set_picture_reference (picture);
        area.changed.connect (update_toolbar);
        drawing.selection_changed.connect (on_selection_changed);
        overlay.child = picture;
        overlay.add_overlay (drawing);
        overlay.add_overlay (area);
        overlay.add_overlay (hint_revealer);
        overlay.add_overlay (size_revealer);
        bars = new BarStack (row, main_row, toolbar);
        overlay.add_overlay (bars);
        overlay.get_child_position.connect (place_child);
        child = overlay;
        build_toolbar ();

        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (keys);

        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.DISCRETE);
        scroll.scroll.connect (on_scroll);
        drawing.add_controller (scroll);

        var reselect = new Gtk.GestureDrag () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        reselect.drag_begin.connect ((x, y) => {
            if (drawing.can_reselect (reselect, x, y))
                area.begin_drawing (reselect, x, y);
        });
        reselect.drag_update.connect (area.on_drag_update);
        reselect.drag_end.connect (area.on_drag_end);
        drawing.add_controller (reselect);

        ((Gtk.Widget) this).realize.connect (on_realize);
        session.ready.connect (try_reveal);
    }

    private void build_toolbar () {
        hint_revealer.child = new Gtk.Label (_("Drag to select an area")) { css_classes = { "capture-label" } };
        size_revealer.child = size_label;
        main_row.append (toolbar);
        bars.add_css_class ("capture-fade");
        show_bars (false);
        build_tools ();
        toolbar.append (tools);
        main_row.append (history);
        var copy_button = new Gtk.Button.from_icon_name ("edit-copy-symbolic") {
            tooltip_text = _("Copy"), width_request = COPY_SIZE, height_request = COPY_SIZE,
            css_classes = { "suggested-action", "circular" }
        };
        copy_button.clicked.connect (() => finish.begin (false));
        main_row.append (copy_button);
        var close_button = new Gtk.Button.from_icon_name ("window-close-symbolic") {
            focusable = false, valign = Gtk.Align.CENTER, css_classes = { "capture-bar", "circular", "capture-close" }
        };
        close_button.update_property (Gtk.AccessibleProperty.LABEL, _("Close"), -1);
        close_button.clicked.connect (() => session.cancel ());
        row.append (main_row);
        row.append (close_button);
        BarStack.keep_focus_on_click (row);
    }

    private void build_tools () {
        foreach (var layout in ToolLayout.get_all ()) {
            var button = new ToolButton (layout);
            button.clicked.connect (on_tool_clicked);
            tool_buttons += button;
            tools.append (button);
        }
        update_arrow_icon ();

        var undo = new Gtk.Button.from_icon_name ("edit-undo-symbolic") { tooltip_text = _("Undo") };
        undo.clicked.connect (() => drawing.undo ());
        drawing.history.bind_property ("can-undo", undo, "sensitive", BindingFlags.SYNC_CREATE);
        history.append (undo);
        clear.clicked.connect (() => drawing.clear_all ());
        drawing.history.changed.connect (() => clear.sensitive = drawing.can_clear);
        history.append (clear);
    }

    private void on_tool_clicked (Gtk.Button button) {
        var tool = (ToolButton) button;
        select_tool (tool.active ? tool.layout : null);
    }

    private void select_tool (ToolLayout? layout) {
        foreach (var button in tool_buttons)
            button.active = button.layout == layout;
        area.handles_only = layout != null;
        drawing.can_target = layout != null;
        option = layout != null ? session.tool_manager.get_tool (layout.mode) : null;
        drawing.finish_editing ();
        drawing.deselect ();
        show_style (layout);
        if (layout != null)
            apply_option ();
    }

    private void show_bars (bool shown) {
        bars.can_target = bars.can_focus = shown;
        if (shown)
            bars.remove_css_class ("hidden");
        else
            bars.add_css_class ("hidden");
    }

    private void show_style (ToolLayout? layout) {
        StylePage? page = null;
        if (layout != null && (layout.has_primary_color || layout.has_scale)) {
            page = style_pages[layout];
            if (page == null) {
                page = new StylePage (layout);
                page.changed.connect (() => {
                    update_arrow_icon ();
                    apply_option ();
                });
                bars.add_page (page);
                style_pages[layout] = page;
            }
            page.load (active_option ());
            fit_style (page);
        }
        bars.show_page (page);
        place_bars ();
    }

    private void place_bars () {
        if (area.has_crop () && !area.dragging)
            bars.style_above = bars_side (selection_rect ()) != BarsSide.BELOW;
        overlay.queue_allocate ();
    }

    private void fit_style (StylePage page) {
        page.fit (0);
        Gtk.Requisition available, natural;
        main_row.get_preferred_size (null, out available);
        page.get_preferred_size (null, out natural);
        page.fit (natural.width - available.width);
    }

    private void update_arrow_icon () {
        var arrow = session.tool_manager.get_tool (DrawingMode.ARROW);
        foreach (var button in tool_buttons)
            if (button.layout.mode == DrawingMode.ARROW)
                button.icon_name = arrow.line_style.icon_name ();
    }

    private ToolOption? active_option () {
        return selected_option ?? option;
    }

    private void on_selection_changed (ToolOption? selected) {
        selected_option = selected;
        var active = active_option ();
        show_style (active != null ? ToolLayout.for_mode (active.mode) : null);
    }

    private bool on_scroll (double dx, double dy) {
        var option = active_option ();
        if (option == null || !ToolLayout.for_mode (option.mode).has_scale)
            return Gdk.EVENT_PROPAGATE;
        option.size = (option.size - (int) dy).clamp (MIN_SIZE, MAX_SIZE);
        return Gdk.EVENT_STOP;
    }

    private void apply_option () {
        if (selected_option != null)
            drawing.queue_draw ();
        else
            drawing.set_tool_option (option);
    }

    public async void load_canvas () {
        if (canvas_requested)
            return;
        canvas_requested = true;
        try {
            var unit_scale = (double) texture.width / monitor.geometry.width * UNIT_SIZE;
            composition.load (yield LoadedImage.from_texture (texture, ImageOrigin.SCREENSHOT, "", unit_scale));
            picture.paintable = composition;
            tools.sensitive = true;
        } catch (Error e) {
            warning ("Failed to prepare the drawing tools: %s", e.message);
        }
    }

    private void on_realize () {
        get_surface ().layout.connect ((width, height) => {
            if (width > 1 && texture != null && overlay.opacity == 0)
                show_content ();
        });
        ulong handler = 0;
        var clock = get_surface ().get_frame_clock ();
        handler = clock.after_paint.connect (() => {
            clock.disconnect (handler);
            prewarm_renderer ();
            Timeout.add (get_settings ().gtk_enable_animations ? MAP_DELAY : 0, () => {
                mapped = true;
                try_reveal ();
                return Source.REMOVE;
            });
        });
    }

    private void prewarm_renderer () {
        Gsk.RoundedRect shape = {};
        shape.init_from_rect (Graphene.Rect ().init (0, 0, 64, 32), 16);
        Gdk.RGBA edge = { 1, 1, 1, 0.1f };
        var snapshot = new Gtk.Snapshot ();
        snapshot.push_rounded_clip (shape);
        snapshot.append_color ({ 0, 0, 0, 0.9f }, shape.bounds);
        snapshot.pop ();
        snapshot.append_border (shape, { 1, 1, 1, 1 }, { edge, edge, edge, edge });
        get_renderer ().render_texture (snapshot.free_to_node (), null);
    }

    private void try_reveal () {
        if (!mapped || session.screenshot == null || texture != null || get_surface () == null)
            return;
        texture = session.picture_of (monitor);
        picture.paintable = texture;
        fullscreen_on_monitor (monitor);
    }

    private void show_content () {
        overlay.opacity = 1;
        dim_fade = fade_in (area);
        dim_fade.play ();
        update_toolbar ();
    }

    private static Adw.TimedAnimation fade_in (Gtk.Widget widget) {
        return new Adw.TimedAnimation (widget, 0, 1, FADE_TIME, new Adw.PropertyAnimationTarget (widget, "opacity")) {
            easing = Adw.Easing.EASE_OUT_QUAD
        };
    }

    private void selected_pixels (out int x, out int y, out int width, out int height) {
        double rx, ry, rw, rh;
        area.get_crop_rectangle (out rx, out ry, out rw, out rh);
        x = (int) Math.round (rx * texture.width);
        y = (int) Math.round (ry * texture.height);
        width = ((int) Math.round (rw * texture.width)).clamp (1, texture.width - x);
        height = ((int) Math.round (rh * texture.height)).clamp (1, texture.height - y);
    }

    private async Gdk.Texture result () throws Error {
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        if (composition.image == null)
            return ImageIO.crop (texture, x, y, width, height);
        drawing.finish_editing ();
        var scene = drawing.export_scene ();
        if (scene == null)
            throw new IOError.FAILED ("Nothing to export");
        return yield Renderer.get_default ().render_pixels (scene.document, 1, Graphene.Rect ().init (x, y, width, height));
    }

    private void update_toolbar () {
        if (texture == null)
            return;
        if (area.has_crop ())
            session.select (this);
        show_bars (area.has_crop () && !area.dragging);
        size_revealer.reveal_child = area.dragging;
        hint_revealer.reveal_child = session.selected == null;
        if (!area.has_crop ())
            return;
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        size_label.label = "%d×%d".printf (width, height);
        place_bars ();
    }

    private Gdk.Rectangle selection_rect () {
        double x, y, w, h;
        area.get_crop_rectangle (out x, out y, out w, out h);
        var left = (int) (x * overlay.get_width ());
        var top = (int) (y * overlay.get_height ());
        return { left, top, (int) ((x + w) * overlay.get_width ()) - left, (int) ((y + h) * overlay.get_height ()) - top };
    }

    private BarsSide bars_side (Gdk.Rectangle selection) {
        Gtk.Requisition bar;
        toolbar.get_preferred_size (null, out bar);
        var space = HANDLE_GAP + 2 * bar.height + GAP + GAP;
        if (selection.y + selection.height + space <= overlay.get_height ())
            return BarsSide.BELOW;
        return selection.y >= space ? BarsSide.ABOVE : BarsSide.INSIDE;
    }

    private bool place_child (Gtk.Widget widget, out Gdk.Rectangle allocation) {
        allocation = {};
        if (widget != bars && widget != size_revealer)
            return false;
        Gtk.Requisition size;
        widget.get_preferred_size (null, out size);
        var selection = selection_rect ();
        if (widget == size_revealer) {
            allocation = { selection.x + (selection.width - size.width) / 2, selection.y + (selection.height - size.height) / 2,
                           size.width, size.height };
            return true;
        }

        if ((area.dragging || !area.has_crop ()) && bars_position.width > 0) {
            allocation = bars_position;
            return true;
        }

        var side = bars_side (selection);
        var bottom = selection.y + selection.height;
        Gtk.Requisition main_size;
        main_row.get_preferred_size (null, out main_size);
        var tx = (selection.x + (selection.width - main_size.width) / 2).clamp (GAP, int.max (GAP, overlay.get_width () - size.width - GAP));
        var ty = side == BarsSide.BELOW ? bottom + HANDLE_GAP
                                        : (side == BarsSide.INSIDE ? bottom : selection.y) - HANDLE_GAP - size.height;
        allocation = bars_position = { tx, ty, size.width, size.height };
        return true;
    }

    public bool on_key (uint key, uint code, Gdk.ModifierType state) {
        if (session.selected != null && session.selected != this)
            return session.selected.on_key (key, code, state);
        var lower = Gdk.keyval_to_lower (key);
        if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
            if (lower == Gdk.Key.c)
                finish.begin (false);
            else if (lower == Gdk.Key.z && (state & Gdk.ModifierType.SHIFT_MASK) != 0)
                drawing.redo ();
            else if (lower == Gdk.Key.z)
                drawing.undo ();
            else if (lower == Gdk.Key.a && !drawing.text_editing)
                area.set_crop_rectangle (0, 0, 1, 1);
            else
                return false;
            return true;
        }
        if (drawing.text_editing)
            return key == Gdk.Key.Tab || key == Gdk.Key.ISO_Left_Tab;
        if ((key == Gdk.Key.Return || key == Gdk.Key.KP_Enter) && focus_widget?.is_ancestor (bars) == true)
            return false;
        if (key == Gdk.Key.Escape && option != null)
            select_tool (null);
        else if (key == Gdk.Key.Escape)
            session.cancel ();
        else if (key == Gdk.Key.Return || key == Gdk.Key.KP_Enter)
            finish.begin (true);
        else if (key == Gdk.Key.Delete)
            drawing.remove_selected_action ();
        else
            return select_tool_for (Gdk.keyval_name (lower));
        return true;
    }

    private bool select_tool_for (string? name) {
        if (!tools.sensitive || !area.has_crop ())
            return false;
        foreach (var mode in DrawingMode.ALL) {
            if (name in mode.shortcuts ()) {
                select_tool (ToolLayout.for_mode (mode));
                return true;
            }
        }
        return false;
    }

    public async void fade_out () {
        if (overlay.opacity == 0)
            return;
        var screen = new Gtk.Picture.for_paintable (texture) { content_fit = Gtk.ContentFit.FILL, opacity = 0 };
        overlay.add_overlay (screen);
        var fade = fade_in (screen);
        Idle.add (fade_out.callback);
        yield;
        fade.done.connect (() => fade_out.callback ());
        fade.play ();
        yield;
    }

    public void clear_selection () {
        if (option != null)
            select_tool (null);
        area.clear ();
    }

    private async void finish (bool edit) {
        if (texture == null || session.busy || !area.has_crop ())
            return;
        session.busy = true;
        try {
            var selection = yield result ();
            if (edit) {
                yield ExportManager.write (selection, session.file);
                ((App) application).open_window (null, session.file.get_path ());
            } else {
                Misc.copy_texture_to_clipboard (selection);
                ExportManager.keep_clipboard_alive ();
                CaptureSession.delete_file (session.file);
            }
            session.dismiss ();
        } catch (Error e) {
            warning ("Failed to export the selection: %s", e.message);
            session.busy = false;
        }
    }

    public override bool close_request () {
        session.cancel ();
        return true;
    }
}
