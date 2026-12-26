public class Gd.InlineTextEditor : Object {
    private const uint BLINK_INTERVAL = 530;

    public TextAction? text { get; private set; }
    public bool active { get; private set; }
    public int caret { get; private set; }
    public bool caret_visible { get; private set; }

    public signal void redraw ();
    public signal void finished (TextAction text);

    private Gtk.IMContext im = new Gtk.IMMulticontext ();
    private TextAction? before;
    private uint blink_source;

    construct {
        im.commit.connect (insert);
    }

    public void attach (Gtk.EventControllerKey keys) {
        keys.set_im_context (im);
        keys.key_pressed.connect (on_key_pressed);
    }

    public void detach () {
        im.set_client_widget (null);
    }

    public void begin (Gtk.Widget widget, TextAction text, bool existing, int caret) {
        finish ();
        this.text = text;
        before = existing ? (TextAction) text.duplicate () : null;
        this.caret = caret.clamp (0, text.text.length);
        active = true;
        im.set_client_widget (widget);
        im.focus_in ();
        restart_blink ();
    }

    public void move_caret (int index) {
        if (text == null)
            return;
        caret = index.clamp (0, text.text.length);
        restart_blink ();
    }

    public void finish () {
        if (text == null)
            return;
        var edited = text;
        stop ();
        var stripped = edited.text.strip ();
        if (stripped != edited.text)
            edited.text = stripped;
        finished (edited);
    }

    public void cancel () {
        if (text != null && before != null)
            text.restore (before);
        stop ();
    }

    private void stop () {
        text = null;
        before = null;
        active = false;
        im.focus_out ();
        im.reset ();
        if (blink_source != 0) {
            Source.remove (blink_source);
            blink_source = 0;
        }
        redraw ();
    }

    private void restart_blink () {
        caret_visible = true;
        if (blink_source != 0)
            Source.remove (blink_source);
        blink_source = Timeout.add (BLINK_INTERVAL, () => {
            caret_visible = !caret_visible;
            redraw ();
            return Source.CONTINUE;
        });
        redraw ();
    }

    private void replace (string content, int new_caret) {
        text.text = content;
        caret = new_caret;
        restart_blink ();
    }

    private void insert (string str) {
        if (text == null)
            return;
        var t = text.text;
        replace (t.substring (0, caret) + str + t.substring (caret), caret + str.length);
    }

    private int previous_index (int index) {
        if (index <= 0)
            return 0;
        unowned string t = text.text;
        var i = index - 1;
        while (i > 0 && (t[i] & 0xC0) == 0x80)
            i--;
        return i;
    }

    private int next_index (int index) {
        unowned string t = text.text;
        if (index >= t.length)
            return t.length;
        unichar c;
        t.get_next_char (ref index, out c);
        return index;
    }

    private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        if (text == null)
            return false;
        var t = text.text;
        switch (keyval) {
        case Gdk.Key.Escape:
            finish ();
            break;
        case Gdk.Key.Return:
        case Gdk.Key.KP_Enter:
            if (Gdk.ModifierType.CONTROL_MASK in state)
                finish ();
            else
                insert ("\n");
            break;
        case Gdk.Key.BackSpace:
            if (caret > 0) {
                var p = previous_index (caret);
                replace (t.substring (0, p) + t.substring (caret), p);
            }
            break;
        case Gdk.Key.Delete:
            if (caret < t.length)
                replace (t.substring (0, caret) + t.substring (next_index (caret)), caret);
            break;
        case Gdk.Key.Left:
            move_caret (previous_index (caret));
            break;
        case Gdk.Key.Right:
            move_caret (next_index (caret));
            break;
        case Gdk.Key.Home:
            move_caret (t.substring (0, caret).last_index_of ("\n") + 1);
            break;
        case Gdk.Key.End:
            var newline = t.index_of ("\n", caret);
            move_caret (newline < 0 ? t.length : newline);
            break;
        }
        return true;
    }
}
