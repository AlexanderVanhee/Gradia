public class Gd.Document : Object {
    public float width { get; private set; }
    public float height { get; private set; }
    public Background? background { get; set; }
    public Gee.List<DrawingAction> actions = new Gee.ArrayList<DrawingAction> ();
    public Graphene.Point origin;
    public double unit_scale = 1;
    public double spotlight_mix;
    public uint background_serial { get; private set; }
    public Background? previous_background { get; private set; }
    public double background_mix { get; private set; default = 1; }

    construct {
        notify["background"].connect (() => background_serial++);
    }

    public void set_size (float width, float height) {
        this.width = float.max (1, Math.roundf (width));
        this.height = float.max (1, Math.roundf (height));
        background_serial++;
    }

    public void fade_background (Background? previous, double mix) {
        background_mix = mix.clamp (0, 1);
        previous_background = background_mix < 1 ? previous : null;
        background_serial++;
    }
}
