#!/usr/bin/env python3
import sys
import xml.etree.ElementTree as ET

TYPES = {
    "s": ("string", "string", True),
    "b": ("bool", "boolean", False),
    "i": ("int", "int", False),
    "u": ("uint", "uint", False),
    "x": ("int64", "int64", False),
    "t": ("uint64", "uint64", False),
    "d": ("double", "double", False),
    "as": ("string[]", "strv", True),
}

schema_path, output_path = sys.argv[1], sys.argv[2]
schema = ET.parse(schema_path).getroot().find("schema")

lines = [
    "public abstract class Gd.SettingsBase : Object {",
    "    public GLib.Settings gsettings { get; construct; }",
    "",
    "    construct {",
    "        gsettings.changed.connect ((key) => notify_property (key));",
    "    }",
]

for key in schema.iter("key"):
    name = key.get("name")
    vala_type, accessor, owned = TYPES.get(key.get("type"), ("Variant", "value", True))
    lines += [
        "",
        f"    public {vala_type} {name.replace('-', '_')} {{",
        f"        {'owned ' if owned else ''}get {{ return gsettings.get_{accessor} (\"{name}\"); }}",
        f"        set {{ gsettings.set_{accessor} (\"{name}\", value); }}",
        "    }",
    ]

lines.append("}")

with open(output_path, "w") as output:
    output.write("\n".join(lines) + "\n")
