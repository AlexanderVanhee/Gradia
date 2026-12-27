public class Gd.CaptureWindow : Gtk.ApplicationWindow {
    private const int GAP = 8;
    private const int HANDLE_GAP = CropOverlay.HANDLE_SIZE / 2 + GAP;
    private const uint MAP_DELAY = 150;
    private const uint FADE_TIME = 200;
    private const int COPY_SIZE = 60;
    private const int STYLE_WIDTH = 480;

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

    private class ToolButton : Gtk.ToggleButton {
        public ToolLayout layout { get; construct; }

        public ToolButton (ToolLayout layout) {
            Object (layout: layout, icon_name: layout.icon, tooltip_text: layout.mode.label (), focusable: false);
        }
    }

    private class StylePage : Gtk.Box {
        public ToolLayout layout { get; construct; }
        public QuickColorPicker colors = new QuickColorPicker () { can_focus = false };
        public Gtk.Scale scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 3, 25, 1) { width_request = 172, focusable = false };
        public bool loading = false;

        public StylePage (ToolLayout layout) {
            Object (layout: layout, spacing: 6);
            colors.set_color_list (layout.primary_color_list);
            colors.visible = layout.has_primary_color;
            scale.visible = layout.has_scale;
            append (colors);
            append (scale);
        }

        public void load (ToolOption option) {
            loading = true;
            colors.color = option.primary_color;
            scale.set_value (option.size);
            loading = false;
        }
    }

    private Gtk.Box bars = new BarBox () { orientation = Gtk.Orientation.VERTICAL, spacing = GAP };
    private Gdk.Rectangle bars_position = {};
    private Gtk.Box main_row = new BarBox () { spacing = GAP, halign = Gtk.Align.END };
    private Gtk.Box toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) { css_classes = { "toolbar", "osd" } };
    private Gtk.Box style_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
        halign = Gtk.Align.START, css_classes = { "toolbar", "osd", "capture-style" }
    };
    private Gtk.Stack style_pages = new Gtk.Stack () {
        transition_type = Gtk.StackTransitionType.CROSSFADE, transition_duration = 200, hhomogeneous = false, interpolate_size = true
    };
    private Gtk.Label size_label = new Gtk.Label (null) { css_classes = { "numeric", "capture-label" } };
    private Gtk.Revealer hint_revealer = new Gtk.Revealer () {
        transition_type = Gtk.RevealerTransitionType.CROSSFADE, transition_duration = 200, can_target = false,
        halign = Gtk.Align.CENTER, valign = Gtk.Align.CENTER
    };
    private Gtk.Revealer size_revealer = new Gtk.Revealer () {
        transition_type = Gtk.RevealerTransitionType.CROSSFADE, transition_duration = 200, can_target = false
    };
    private Gtk.Box tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2) { sensitive = false };
    private Gtk.Box history = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2) { css_classes = { "toolbar", "osd" } };
    private Gtk.Button clear = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
        tooltip_text = _("Clear All"), focusable = false, sensitive = false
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
        overlay.add_overlay (bars);
        overlay.get_child_position.connect (place_child);
        child = overlay;
        build_toolbar ();

        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (keys);

        ((Gtk.Widget) this).realize.connect (on_realize);
        session.ready.connect (try_reveal);
    }

    private void build_toolbar () {
        hint_revealer.child = new Gtk.Label (_("Drag to select an area")) { css_classes = { "capture-label" } };
        size_revealer.child = size_label;
        main_row.append (toolbar);
        bars.append (main_row);
        style_bar.append (style_pages);
        bars.append (style_bar);
        foreach (var bar in new Gtk.Widget[] { bars, style_bar }) {
            bar.add_css_class ("capture-fade");
            set_shown (bar, false);
        }
        build_tools ();
        toolbar.append (tools);
        main_row.append (history);
        var copy_button = new Gtk.Button.from_icon_name ("edit-copy-symbolic") {
            tooltip_text = _("Copy"), focusable = false, width_request = COPY_SIZE, height_request = COPY_SIZE,
            css_classes = { "suggested-action", "circular" }
        };
        copy_button.clicked.connect (() => finish.begin (false));
        main_row.append (copy_button);
    }

    private void build_tools () {
        foreach (var layout in ToolLayout.get_all ()) {
            var button = new ToolButton (layout);
            button.clicked.connect (on_tool_clicked);
            tool_buttons += button;
            tools.append (button);
        }

        var undo = new Gtk.Button.from_icon_name ("edit-undo-symbolic") { tooltip_text = _("Undo"), focusable = false };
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

    private void set_shown (Gtk.Widget bar, bool shown) {
        bar.can_target = shown;
        if (shown)
            bar.remove_css_class ("hidden");
        else
            bar.add_css_class ("hidden");
    }

    private void show_style (ToolLayout? layout) {
        var shown = layout != null && (layout.has_primary_color || layout.has_scale);
        if (shown) {
            var name = ((int) layout.mode).to_string ();
            var page = (StylePage?) style_pages.get_child_by_name (name);
            if (page == null) {
                page = new StylePage (layout);
                style_bar.bind_property ("halign", page, "halign", BindingFlags.SYNC_CREATE);
                page.colors.color_changed.connect (on_color_changed);
                page.scale.value_changed.connect ((scale) => {
                    if (((StylePage) scale.parent).loading)
                        return;
                    active_option ().size = (int) scale.get_value ();
                    apply_option ();
                });
                style_pages.add_named (page, name);
            }
            page.load (active_option ());
            style_pages.set_visible_child_full (name, style_bar.can_target ? Gtk.StackTransitionType.CROSSFADE : Gtk.StackTransitionType.NONE);
        }
        set_shown (style_bar, shown);
    }

    private ToolOption? active_option () {
        return selected_option ?? option;
    }

    private void on_selection_changed (ToolOption? selected) {
        selected_option = selected;
        var active = active_option ();
        show_style (active != null ? ToolLayout.for_mode (active.mode) : null);
    }

    private void on_color_changed (QuickColorPicker picker, Gdk.RGBA color) {
        var layout = ((StylePage) picker.parent).layout;
        layout.set_primary_color (active_option (), color, picker.selected_index);
        apply_option ();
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
            composition.load (yield LoadedImage.from_texture (texture, ImageOrigin.SCREENSHOT));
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
        if (mapped && session.screenshot != null && texture == null)
            reveal ();
    }

    private void reveal () {
        if (get_surface () == null)
            return;
        texture = session.picture_of (monitor);
        picture.paintable = texture;
        fullscreen_on_monitor (monitor);
    }

    private void show_content () {
        overlay.opacity = 1;
        dim_fade = new Adw.TimedAnimation (area, 0, 1, FADE_TIME, new Adw.PropertyAnimationTarget (area, "opacity")) {
            easing = Adw.Easing.EASE_OUT_QUAD
        };
        dim_fade.play ();
        update_toolbar ();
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
        set_shown (bars, area.has_crop () && !area.dragging);
        size_revealer.reveal_child = area.dragging;
        hint_revealer.reveal_child = session.selected == null;
        if (!area.has_crop ())
            return;
        int x, y, width, height;
        selected_pixels (out x, out y, out width, out height);
        size_label.label = "%d×%d".printf (width, height);
        if (!area.dragging)
            arrange_bars ();
        overlay.queue_allocate ();
    }

    private Gdk.Rectangle selection_rect () {
        double x, y, w, h;
        area.get_crop_rectangle (out x, out y, out w, out h);
        var left = (int) (x * overlay.get_width ());
        var top = (int) (y * overlay.get_height ());
        return { left, top, (int) ((x + w) * overlay.get_width ()) - left, (int) ((y + h) * overlay.get_height ()) - top };
    }

    private BarsSide bars_side (Gdk.Rectangle selection, out bool beside) {
        Gtk.Requisition bar, row;
        toolbar.get_preferred_size (null, out bar);
        main_row.get_preferred_size (null, out row);
        beside = selection.width >= row.width + GAP + STYLE_WIDTH;
        var space = HANDLE_GAP + (beside ? bar.height : 2 * bar.height + GAP) + GAP;
        if (selection.y + selection.height + space <= overlay.get_height ())
            return BarsSide.BELOW;
        return selection.y >= space ? BarsSide.ABOVE : BarsSide.INSIDE;
    }

    private void arrange_bars () {
        bool beside;
        var side = bars_side (selection_rect (), out beside);
        bars.orientation = beside ? Gtk.Orientation.HORIZONTAL : Gtk.Orientation.VERTICAL;
        style_bar.halign = beside ? Gtk.Align.END : Gtk.Align.START;
        bars.reorder_child_after (style_bar, !beside && side == BarsSide.BELOW ? main_row : null);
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

        var side = bars_side (selection, null);
        var right = selection.x + selection.width - (side == BarsSide.INSIDE ? HANDLE_GAP : 0);
        var bottom = selection.y + selection.height;
        var tx = (right - size.width).clamp (GAP, int.max (GAP, overlay.get_width () - size.width - GAP));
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
        var fade = new Adw.TimedAnimation (screen, 0, 1, FADE_TIME, new Adw.PropertyAnimationTarget (screen, "opacity")) {
            easing = Adw.Easing.EASE_OUT_QUAD
        };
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
