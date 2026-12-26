public class Gd.FontDropdown : Adw.Bin {
    private Gtk.StringList families = new Gtk.StringList (null);
    private Gtk.DropDown? dropdown;
    private string pending_font = "";

    [CCode (notify = false)]
    public string font {
        owned get { return dropdown != null ? ((Gtk.StringObject?) dropdown.selected_item)?.string ?? "" : pending_font; }
        set {
            if (dropdown == null) {
                pending_font = value;
                return;
            }
            for (uint i = 0; i < families.get_n_items (); i++) {
                if (families.get_string (i) == value) {
                    dropdown.selected = i;
                    return;
                }
            }
        }
    }

    construct {
        map.connect (build);
    }

    private void build () {
        if (dropdown != null)
            return;
        Pango.FontFamily[] list;
        get_pango_context ().get_font_map ().list_families (out list);
        string[] names = {};
        foreach (var family in list)
            names += family.get_name ();
        qsort_with_data<string> (names, sizeof (string), (a, b) => strcmp (a, b));
        families.splice (0, 0, names);

        var dropdown = new Gtk.DropDown (families, new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string")) {
            vexpand = true,
            enable_search = true,
            search_match_mode = Gtk.StringFilterMatchMode.SUBSTRING,
            factory = label_factory (true),
            list_factory = label_factory (false),
        };
        this.dropdown = dropdown;
        font = pending_font;
        dropdown.notify["selected"].connect (() => notify_property ("font"));
        child = dropdown;
    }

    private static Gtk.ListItemFactory label_factory (bool compact) {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            ((Gtk.ListItem) obj).child = new Gtk.Inscription (null) {
                nat_chars = compact ? 16 : 24,
                text_overflow = Gtk.InscriptionOverflow.ELLIPSIZE_END,
            };
        });
        factory.bind.connect ((obj) => {
            var item = (Gtk.ListItem) obj;
            var label = (Gtk.Inscription) item.child;
            label.text = ((Gtk.StringObject) item.item).string;
            var attrs = new Pango.AttrList ();
            attrs.insert (Pango.attr_family_new (label.text));
            label.attributes = attrs;
        });
        return factory;
    }
}
