public class Gd.Settings : SettingsBase {
    private static Settings? instance = null;

    public static Settings get_default () {
        if (instance == null)
            instance = new Settings ();
        return instance;
    }

    private Settings () {
        Object (gsettings: new GLib.Settings (Config.APP_ID));
    }

    public void bind (string key, Object object, string property, SettingsBindFlags flags = SettingsBindFlags.DEFAULT) {
        if (!gsettings.settings_schema.has_key (key)) {
            warning ("GSettings key '%s' not found in schema.", key);
            return;
        }
        gsettings.bind (key, object, property, flags);
    }

    public string? get_tool_config_item (string key) {
        string? value = null;
        tool_config.lookup (key, "s", out value);
        return value;
    }

    public void set_tool_config_item (string key, string value) {
        var builder = new VariantBuilder (new VariantType ("a{ss}"));
        var iter = tool_config.iterator ();
        string k, v;
        while (iter.next ("{ss}", out k, out v)) {
            if (k != key)
                builder.add ("{ss}", k, v);
        }
        builder.add ("{ss}", key, value);
        tool_config = builder.end ();
    }
}
