public class Gd.History : Object {
    private class Entry {
        public string key;
        public DrawingAction state;
    }

    private class Snapshot {
        public DrawingAction[] items = {};
        public HashTable<DrawingAction, Entry> entries = new HashTable<DrawingAction, Entry> (direct_hash, direct_equal);
        public string signature;
    }

    private Gee.List<DrawingAction> actions;
    private DrawingAction pinned;
    private Gee.ArrayList<Snapshot> undo_stack = new Gee.ArrayList<Snapshot> ();
    private Gee.ArrayList<Snapshot> redo_stack = new Gee.ArrayList<Snapshot> ();
    private Snapshot current;

    public bool can_undo { get; private set; }
    public bool can_redo { get; private set; }

    public signal void changed ();

    public History (Gee.List<DrawingAction> actions, DrawingAction pinned) {
        this.actions = actions;
        this.pinned = pinned;
        current = capture ();
    }

    private string signature () {
        var key = new StringBuilder ("%u|%s".printf (pinned.serial, pinned.options.key ()));
        foreach (var action in actions)
            key.append_printf (";%p|%u|%s", action, action.serial, action.options.key ());
        return key.str;
    }

    private static string key_of (DrawingAction action) {
        return "%u|%s".printf (action.serial, action.options.key ());
    }

    private void add (Snapshot snapshot, DrawingAction item) {
        var key = key_of (item);
        var entry = current != null ? current.entries[item] : null;
        if (entry == null || entry.key != key)
            entry = new Entry () { key = key, state = item.duplicate () };
        snapshot.items += item;
        snapshot.entries[item] = entry;
    }

    private Snapshot capture () {
        var snapshot = new Snapshot ();
        add (snapshot, pinned);
        foreach (var action in actions)
            add (snapshot, action);
        snapshot.signature = signature ();
        return snapshot;
    }

    private void restore (Snapshot snapshot) {
        actions.clear ();
        foreach (var item in snapshot.items) {
            var entry = snapshot.entries[item];
            item.restore (entry.state);
            entry.key = key_of (item);
            if (item != pinned)
                actions.add (item);
        }
        current = snapshot;
        update ();
    }

    private void update () {
        can_undo = !undo_stack.is_empty;
        can_redo = !redo_stack.is_empty;
        changed ();
        current.signature = signature ();
    }

    public void flush () {
        if (signature () == current.signature)
            return;
        undo_stack.add (current);
        redo_stack.clear ();
        current = capture ();
        update ();
    }

    public void rebase () {
        current = capture ();
    }

    public void undo () {
        flush ();
        if (undo_stack.is_empty)
            return;
        redo_stack.add (current);
        restore (undo_stack.remove_at (undo_stack.size - 1));
    }

    public void redo () {
        flush ();
        if (redo_stack.is_empty)
            return;
        undo_stack.add (current);
        restore (redo_stack.remove_at (redo_stack.size - 1));
    }

    public void clear () {
        undo_stack.clear ();
        redo_stack.clear ();
        current = capture ();
        update ();
    }
}
