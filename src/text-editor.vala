public class Gd.InlineTextEditor : Object {
    private const uint BLINK_INTERVAL = 530;

    public TextAction? text { get; private set; }
    public bool active { get; private set; }
    public int caret { get; private set; }
    public bool caret_visible { get; private set; }
    private int anchor;
    private Gtk.Widget? widget;

    public int selection_start {
        get { return int.min (anchor, caret); }
    }

    public int selection_end {
        get { return int.max (anchor, caret); }
    }

    public signal void redraw ();
    public signal void emoji_requested ();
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
        anchor = this.caret;
        this.widget = widget;
        active = true;
        im.set_client_widget (widget);
        im.focus_in ();
        restart_blink ();
    }

    public void move_caret (int index, bool extend = false) {
        if (text == null)
            return;
        caret = index.clamp (0, text.text.length);
        if (!extend)
            anchor = caret;
        restart_blink ();
    }

    public void select_range (int start, int end) {
        move_caret (start);
        move_caret (end, true);
    }

    public void select_word (int index) {
        if (text == null)
            return;
        var start = index.clamp (0, text.text.length);
        var end = start;
        while (start > 0 && is_word (previous_index (start)))
            start = previous_index (start);
        while (end < text.text.length && is_word (end))
            end = next_index (end);
        select_range (start, end);
    }

    public void select_line (int index) {
        if (text == null)
            return;
        var t = text.text;
        var newline = t.index_of ("\n", index);
        select_range (t.substring (0, index).last_index_of ("\n") + 1, newline < 0 ? t.length : newline);
    }

    private bool is_word (int index) {
        var c = text.text.get_char (index);
        return c.isalnum () || c == '_';
    }

    private void copy () {
        if (selection_start != selection_end)
            widget.get_clipboard ().set_text (text.text.slice (selection_start, selection_end));
    }

    private async void paste () {
        var edited = text;
        try {
            var content = yield widget.get_clipboard ().read_text_async (null);
            if (content != null && text == edited)
                insert (content.replace ("\r", ""));
        } catch (Error e) {
            warning ("Failed to paste text: %s", e.message);
        }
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

    public void insert (string str) {
        if (text == null || str == "" && selection_start == selection_end)
            return;
        var t = text.text;
        var start = selection_start;
        text.text = t.substring (0, start) + str + t.substring (selection_end);
        move_caret (start + str.length);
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
        var shift = Gdk.ModifierType.SHIFT_MASK in state;
        var selected = selection_start != selection_end;
        if (Gdk.ModifierType.CONTROL_MASK in state) {
            switch (Gdk.keyval_to_lower (keyval)) {
            case Gdk.Key.a:
                select_range (0, t.length);
                return true;
            case Gdk.Key.c:
                copy ();
                return true;
            case Gdk.Key.x:
                copy ();
                insert ("");
                return true;
            case Gdk.Key.v:
                paste.begin ();
                return true;
            case Gdk.Key.period:
            case Gdk.Key.semicolon:
                emoji_requested ();
                return true;
            }
        }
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
            if (!selected)
                move_caret (previous_index (caret), true);
            insert ("");
            break;
        case Gdk.Key.Delete:
            if (!selected)
                move_caret (next_index (caret), true);
            insert ("");
            break;
        case Gdk.Key.Left:
            move_caret (selected && !shift ? selection_start : previous_index (caret), shift);
            break;
        case Gdk.Key.Right:
            move_caret (selected && !shift ? selection_end : next_index (caret), shift);
            break;
        case Gdk.Key.Home:
            move_caret (t.substring (0, caret).last_index_of ("\n") + 1, shift);
            break;
        case Gdk.Key.End:
            var newline = t.index_of ("\n", caret);
            move_caret (newline < 0 ? t.length : newline, shift);
            break;
        }
        return true;
    }
}
