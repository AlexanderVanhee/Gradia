public class Gd.Scene : Object {
    private class BackgroundFade {
        private const int64 DURATION = 350000;
        private const int64 EDIT_WINDOW = 250000;
        private const int SETTLE_FRAMES = 2;

        public Background? from;
        private int64 started;
        private int64 last_change;
        private int settle;

        public bool running {
            get { return from != null; }
        }

        public void change (Background? previous, bool animate) {
            var now = get_monotonic_time ();
            from = animate && now - last_change >= EDIT_WINDOW ? previous : null;
            last_change = now;
            settle = SETTLE_FRAMES;
        }

        public double progress () {
            if (from == null)
                return 1;
            var now = get_monotonic_time ();
            if (settle > 0) {
                settle--;
                started = now;
            }
            var t = (double) (now - started) / DURATION;
            if (t >= 1) {
                from = null;
                return 1;
            }
            return t < 0.5 ? 4 * t * t * t : 1 - Math.pow (-2 * t + 2, 3) / 2;
        }
    }

    public Document document { get; default = new Document (); }
    public bool ready { get; private set; }
    public bool fades { get; set; }

    public bool animating {
        get { return fade.running || spotlight_started > 0; }
    }

    private const int64 SPOTLIGHT_FADE = 300000;
    private int64 spotlight_started;
    private double spotlight_from;
    private double spotlight_to;
    private Gee.List<DrawingAction> spotlights = new Gee.ArrayList<DrawingAction> ();

    private string screenshot_key = "";
    private string background_key = "";
    private string actions_key = "";
    private BackgroundFade fade = new BackgroundFade ();

    public bool update (Composition composition, Gee.List<DrawingAction> actions, ScreenshotAction screenshot) {
        var texture = composition.display_texture;
        ready = texture != null;
        if (texture == null)
            return false;

        var layout = composition.get_layout ();
        var dirty = update_size (layout);
        dirty = update_background (composition) || dirty;
        dirty = update_screenshot (composition, texture, layout, screenshot) || dirty;
        dirty = update_actions (composition, layout, screenshot, actions) || dirty;
        dirty = update_spotlight (actions) || dirty;
        return dirty;
    }

    private bool update_spotlight (Gee.List<DrawingAction> actions) {
        var lit = new Gee.ArrayList<DrawingAction> ();
        foreach (var action in actions)
            if (action is SpotlightAction)
                lit.add (action);
        if (!lit.is_empty)
            spotlights = lit;

        var target = lit.is_empty ? 0.0 : 1.0;
        var now = get_monotonic_time ();
        if (target != spotlight_to) {
            spotlight_from = document.spotlight_mix;
            spotlight_to = target;
            spotlight_started = now;
        }
        var mix = target;
        if (spotlight_started > 0) {
            var t = fades ? (double) (now - spotlight_started) / SPOTLIGHT_FADE : 1;
            if (t < 1)
                mix = spotlight_from + (target - spotlight_from) * (1 - Math.pow (1 - t, 3));
            else
                spotlight_started = 0;
        }
        var dirty = document.spotlight_mix != mix;
        document.spotlight_mix = mix;

        if (lit.is_empty) {
            foreach (var ghost in spotlights)
                if (document.actions.contains (ghost) != (mix > 0)) {
                    if (mix > 0)
                        document.actions.add (ghost);
                    else
                        document.actions.remove (ghost);
                    dirty = true;
                }
            if (mix == 0)
                spotlights = new Gee.ArrayList<DrawingAction> ();
        }
        return dirty;
    }

    private bool update_size (Composition.Layout layout) {
        var width = (float) Math.round (double.max (1, layout.width));
        var height = (float) Math.round (double.max (1, layout.height));
        if (document.width == width && document.height == height)
            return false;
        document.set_size (width, height);
        return true;
    }

    private bool update_background (Composition composition) {
        var progress = composition.frame_progress.clamp (0, 1);
        var source = progress > 0 ? composition.background : null;
        var key = source != null ? source.get_name () + source.to_json () : "";
        var closing = !composition.frame_enabled && progress > 0;
        var dirty = false;
        if (key != background_key && !closing) {
            fade.change (document.background, fades && background_key != "" && key != "");
            background_key = key;
            document.background = source != null ? source.copy () : null;
            dirty = true;
        }

        var mix = fade.running ? fade.progress () : (fades ? progress : 1.0);
        if (dirty || document.previous_background != fade.from || document.background_mix != mix) {
            document.fade_background (fade.from, mix);
            dirty = true;
        }
        return dirty;
    }

    private bool update_screenshot (Composition composition, Gdk.Texture texture, Composition.Layout layout,
                                    ScreenshotAction screenshot) {
        if (screenshot.texture != texture)
            screenshot.set_image (texture, composition.image.analysis);
        var source = layout.source;
        var content = layout.content;
        var style = PictureStyle () {
            left = source.get_x () - content.get_x (),
            top = source.get_y () - content.get_y (),
            right = content.get_x () + content.get_width () - source.get_x () - source.get_width (),
            bottom = content.get_y () + content.get_height () - source.get_y () - source.get_height (),
            matte = composition.auto_balance ? composition.balanced_padding.color : Gdk.RGBA () { alpha = 0 },
            radius = layout.radius,
            shadow = (float) composition.shadow_strength_factor
        };
        var key = "%p|%s".printf (texture, style.key ());
        screenshot.frame_style = style;
        if (key == screenshot_key)
            return false;
        screenshot_key = key;
        return true;
    }

    private bool update_actions (Composition composition, Composition.Layout layout, ScreenshotAction screenshot,
                                 Gee.List<DrawingAction> actions) {
        var k = composition.unit_scale;
        var key = new StringBuilder ("%g|%g|%g".printf (k, layout.source.get_x (), layout.source.get_y ()));
        key.append_printf (";%u|%g", screenshot.serial, screenshot.angle);
        foreach (var action in actions)
            key.append_printf (";%p|%u|%g|%s", action, action.serial, action.angle, action.options.key ());
        if (key.str == actions_key)
            return false;
        actions_key = key.str;
        document.origin = { layout.source.get_x (), layout.source.get_y () };
        document.unit_scale = k;
        document.actions = new Gee.ArrayList<DrawingAction> ();
        document.actions.add (screenshot);
        document.actions.add_all (actions);
        return true;
    }
}
