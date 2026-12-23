using GLib;

[CCode (cname = "portal_register_object", cheader_filename = "dbus_helper.h")]
extern uint portal_register_object(
    GLib.DBusConnection connection, string path,
    GLib.DBusInterfaceInfo info,
    [CCode (type = "GDBusInterfaceMethodCallFunc")] SettingsMethodCallFunc method_call,
    [CCode (type = "GDBusInterfaceGetPropertyFunc")] SettingsGetPropertyFunc get_property,
    void* user_data) throws GLib.Error;

[CCode (has_target = false)]
delegate void SettingsMethodCallFunc(
    GLib.DBusConnection connection, string sender,
    string object_path, string interface_name, string method_name,
    GLib.Variant parameters, GLib.DBusMethodInvocation invocation, void* user_data);

[CCode (has_target = false)]
delegate GLib.Variant? SettingsGetPropertyFunc(
    GLib.DBusConnection connection, string sender,
    string object_path, string interface_name, string property_name,
    void* error, void* user_data);

namespace Singularity.Portal {

    /**
     * Implements org.freedesktop.impl.portal.Settings.
     *
     * Exposes desktop settings (color scheme, accent color) over D-Bus.
     * Uses manual C registration because Vala's [DBus] codegen cannot
     * handle this interface's read-only property correctly.
     */
    public class SettingsPortal : Object {
        private GLib.Settings _desktop_settings;
        // Real org.gnome.desktop.interface settings, proxied so GTK clients that
        // read interface settings through the portal (the default path on
        // Wayland) get the full namespace, including icon-theme. Omitting
        // icon-theme made GTK fall back to hicolor and lose symbolic icons.
        private GLib.Settings? _iface_settings = null;
        // Real org.gnome.desktop.wm.preferences settings, proxied so sandboxed
        // GTK clients (flatpaks) read the window button-layout through the
        // portal. Without it they never see the minimize/maximize preference.
        private GLib.Settings? _wm_settings = null;
        private unowned DBusConnection? _conn;
        private DBusNodeInfo _node_info;

        // org.gnome.desktop.interface keys to proxy verbatim from GSettings.
        // color-scheme and accent-color are handled separately (derived).
        private const string[] IFACE_KEYS = {
            "gtk-theme", "icon-theme", "cursor-theme", "font-name",
            "monospace-font-name", "document-font-name",
            "font-antialiasing", "font-hinting", "font-rgba-order",
            "font-rendering", "text-scaling-factor", "scaling-factor",
            "gtk-im-module", "enable-animations", "cursor-size",
            "cursor-blink", "cursor-blink-time", "cursor-blink-timeout",
            "overlay-scrolling"
        };

        private const string[] EXTRA_NAMESPACES = {
            "org.gnome.desktop.a11y.interface",
            "org.gnome.desktop.peripherals.mouse",
            "dev.sinty.desktop"
        };

        private const string[] EXTRA_KEYS = {
            "org.gnome.desktop.a11y.interface/high-contrast",
            "org.gnome.desktop.a11y.interface/show-status-shapes",
            "org.gnome.desktop.peripherals.mouse/double-click",
            "dev.sinty.desktop/theme-mode",
            "dev.sinty.desktop/theme-adaptive",
            "dev.sinty.desktop/theme-adaptive-from",
            "dev.sinty.desktop/theme-adaptive-to",
            "dev.sinty.desktop/night-light-enabled",
            "dev.sinty.desktop/night-light-adaptive",
            "dev.sinty.desktop/night-light-adaptive-from",
            "dev.sinty.desktop/night-light-adaptive-to",
            "dev.sinty.desktop/night-light-dark-theme",
            "dev.sinty.desktop/night-light-schedule",
            "dev.sinty.desktop/night-light-sun-from",
            "dev.sinty.desktop/night-light-sun-to",
            "dev.sinty.desktop/accent-color",
            "dev.sinty.desktop/custom-accent-color",
            "dev.sinty.desktop/singularity-theme",
            "dev.sinty.desktop/icon-theme",
            "dev.sinty.desktop/high-contrast",
            "dev.sinty.desktop/large-text",
            "dev.sinty.desktop/window-transparency",
            "dev.sinty.desktop/glass-tint",
            "dev.sinty.desktop/card-transparency",
            "dev.sinty.desktop/shell-accent-tint",
            "dev.sinty.desktop/interface-density"
        };

        private HashTable<string, GLib.Settings> _extra_settings =
            new HashTable<string, GLib.Settings>(str_hash, str_equal);

        private const string IFACE_XML =
            "<node>" +
            "  <interface name='org.freedesktop.impl.portal.Settings'>" +
            "    <method name='ReadAll'>" +
            "      <arg name='namespaces' type='as' direction='in'/>" +
            "      <arg name='value' type='a{sa{sv}}' direction='out'/>" +
            "    </method>" +
            "    <method name='Read'>" +
            "      <arg name='namespace' type='s' direction='in'/>" +
            "      <arg name='key' type='s' direction='in'/>" +
            "      <arg name='value' type='v' direction='out'/>" +
            "    </method>" +
            "    <signal name='SettingChanged'>" +
            "      <arg name='namespace' type='s'/>" +
            "      <arg name='key' type='s'/>" +
            "      <arg name='value' type='v'/>" +
            "    </signal>" +
            "    <property name='version' type='u' access='read'/>" +
            "  </interface>" +
            "</node>";

        public SettingsPortal() {
            _desktop_settings = new GLib.Settings("dev.sinty.desktop");
            _desktop_settings.changed.connect(_on_setting_changed);
            // The color-scheme follows the resolved app tone (theme-mode plus the
            // adaptive schedule), so re-emit whenever the resolver reports a change.
            Singularity.Style.ThemeMode.get_default().changed.connect(_emit_color_scheme_changed);
            // Bind the real interface settings only if the schema is installed,
            // so the portal degrades gracefully where it is absent.
            var src = GLib.SettingsSchemaSource.get_default();
            if (src != null && src.lookup("org.gnome.desktop.interface", true) != null) {
                _iface_settings = new GLib.Settings("org.gnome.desktop.interface");
                _iface_settings.changed.connect(_on_iface_changed);
            }
            if (src != null && src.lookup("org.gnome.desktop.wm.preferences", true) != null) {
                _wm_settings = new GLib.Settings("org.gnome.desktop.wm.preferences");
                _wm_settings.changed["button-layout"].connect(_on_wm_button_layout_changed);
            }
            foreach (unowned string ns in EXTRA_NAMESPACES) {
                if (src == null || src.lookup(ns, true) == null) continue;
                var extra = new GLib.Settings(ns);
                string captured = ns;
                extra.changed.connect((key) => _on_extra_changed(captured, key));
                _extra_settings.insert(ns, extra);
            }
            _node_info = new DBusNodeInfo.for_xml(IFACE_XML);
        }

        // Propagate live changes of proxied interface keys to clients.
        private void _on_iface_changed(string key) {
            if (_conn == null || _iface_settings == null) return;
            if (!(key in IFACE_KEYS)) return;
            try {
                _conn.emit_signal(null,
                    "/org/freedesktop/portal/desktop",
                    "org.freedesktop.impl.portal.Settings",
                    "SettingChanged",
                    new Variant("(ssv)",
                        "org.gnome.desktop.interface", key,
                        _iface_settings.get_value(key)));
            } catch (Error e) {
                warning("SettingsPortal: failed to emit SettingChanged for %s: %s", key, e.message);
            }
        }

        private bool _extra_has(string ns, string key) {
            if (!(("%s/%s".printf(ns, key)) in EXTRA_KEYS)) return false;
            var extra = _extra_settings.get(ns);
            return extra != null && extra.settings_schema.has_key(key);
        }

        private uint32 _get_contrast() {
            return _extra_has("org.gnome.desktop.a11y.interface", "high-contrast")
                && _extra_settings.get("org.gnome.desktop.a11y.interface").get_boolean("high-contrast") ? 1 : 0;
        }

        private void _emit(string ns, string key, Variant value) {
            if (_conn == null) return;
            try {
                _conn.emit_signal(null,
                    "/org/freedesktop/portal/desktop",
                    "org.freedesktop.impl.portal.Settings",
                    "SettingChanged",
                    new Variant("(ssv)", ns, key, value));
            } catch (Error e) {
                warning("SettingsPortal: failed to emit SettingChanged for %s: %s", key, e.message);
            }
        }

        private void _on_extra_changed(string ns, string key) {
            if (!_extra_has(ns, key)) return;
            _emit(ns, key, _extra_settings.get(ns).get_value(key));
            if (ns == "org.gnome.desktop.a11y.interface" && key == "high-contrast") {
                _emit("org.freedesktop.appearance", "contrast", new Variant.uint32(_get_contrast()));
            }
        }

        // Propagate live changes of the window button-layout to clients.
        private void _on_wm_button_layout_changed(string key) {
            if (_conn == null || _wm_settings == null) return;
            try {
                _conn.emit_signal(null,
                    "/org/freedesktop/portal/desktop",
                    "org.freedesktop.impl.portal.Settings",
                    "SettingChanged",
                    new Variant("(ssv)",
                        "org.gnome.desktop.wm.preferences", "button-layout",
                        new Variant.string(_wm_settings.get_string("button-layout"))));
            } catch (Error e) {
                warning("SettingsPortal: failed to emit SettingChanged for button-layout: %s", e.message);
            }
        }

        // Adds the proxied org.gnome.desktop.interface keys to a builder,
        // skipping any the schema lacks.
        private void _add_iface_keys(VariantBuilder inner) {
            if (_iface_settings == null) return;
            var schema = _iface_settings.settings_schema;
            foreach (var key in IFACE_KEYS) {
                if (!schema.has_key(key)) continue;
                inner.add("{sv}", key, _iface_settings.get_value(key));
            }
        }

        public uint register_on(DBusConnection connection) throws GLib.Error {
            _conn = connection;
            var iface = _node_info.lookup_interface("org.freedesktop.impl.portal.Settings");
            return portal_register_object(connection,
                "/org/freedesktop/portal/desktop", iface,
                _on_method_call_cb, _on_get_property_cb, this);
        }

        private static void _on_method_call_cb(DBusConnection connection, string sender,
                string object_path, string interface_name, string method_name,
                Variant parameters, DBusMethodInvocation invocation, void* user_data) {
            var self = (SettingsPortal) user_data;
            if (method_name == "ReadAll") {
                self._handle_read_all(parameters, invocation);
            } else if (method_name == "Read") {
                self._handle_read(parameters, invocation);
            } else {
                invocation.return_error_literal(
                    DBusError.quark(), DBusError.UNKNOWN_METHOD,
                    "Unknown method: %s".printf(method_name));
            }
        }

        private static Variant? _on_get_property_cb(DBusConnection connection, string sender,
                string object_path, string interface_name, string property_name,
                void* error, void* user_data) {
            if (property_name == "version") return new Variant.uint32(2);
            return null;
        }

        // The Settings portal treats a requested namespace ending in '*' as a
        // prefix glob: GTK4 queries ReadAll with "org.gnome.*", expecting every
        // org.gnome.* namespace back. Exact string matching alone dropped
        // button-layout, gtk-theme and icon-theme from the cold-start reply, so
        // fresh GTK apps fell back to GTK defaults (close-only titlebar).
        private static bool ns_matches(string pattern, string target) {
            if (pattern == target) return true;
            if (pattern.has_suffix("*")) {
                return target.has_prefix(pattern.substring(0, pattern.length - 1));
            }
            return false;
        }

        private void _handle_read_all(Variant parameters, DBusMethodInvocation invocation) {
            string[] namespaces = {};
            var ns_variant = parameters.get_child_value(0);
            for (size_t i = 0; i < ns_variant.n_children(); i++) {
                namespaces += ns_variant.get_child_value(i).get_string();
            }

            bool want_all = namespaces.length == 0;
            if (!want_all) {
                foreach (var ns in namespaces) {
                    if (ns == "" || ns == "*") { want_all = true; break; }
                }
            }
            bool include_appearance = want_all;
            bool include_gnome_desktop = want_all;
            bool include_wm = want_all;
            if (!include_appearance || !include_gnome_desktop || !include_wm) {
                foreach (var ns in namespaces) {
                    if (ns_matches(ns, "org.freedesktop.appearance")) include_appearance = true;
                    if (ns_matches(ns, "org.gnome.desktop.interface")) include_gnome_desktop = true;
                    if (ns_matches(ns, "org.gnome.desktop.wm.preferences")) include_wm = true;
                }
            }

            var builder = new VariantBuilder(new VariantType("a{sa{sv}}"));
            if (include_appearance) {
                var inner = new VariantBuilder(new VariantType("a{sv}"));
                inner.add("{sv}", "color-scheme", new Variant.uint32(_get_color_scheme()));
                inner.add("{sv}", "accent-color", _get_accent_color_variant());
                inner.add("{sv}", "contrast", new Variant.uint32(_get_contrast()));
                builder.add("{s@a{sv}}", "org.freedesktop.appearance", inner.end());
            }
            if (include_gnome_desktop) {
                var inner = new VariantBuilder(new VariantType("a{sv}"));
                inner.add("{sv}", "color-scheme", new Variant.string(_get_gnome_color_scheme()));
                inner.add("{sv}", "accent-color", new Variant.string(_get_accent_color()));
                // Proxy the real interface keys so GTK clients reading this
                // namespace through the portal (the default on Wayland) get a
                // complete dict, including icon-theme. Omitting icon-theme made
                // GTK fall back to hicolor and lose symbolic icons.
                _add_iface_keys(inner);
                builder.add("{s@a{sv}}", "org.gnome.desktop.interface", inner.end());
            }
            if (include_wm && _wm_settings != null
                    && _wm_settings.settings_schema.has_key("button-layout")) {
                var inner = new VariantBuilder(new VariantType("a{sv}"));
                inner.add("{sv}", "button-layout",
                    new Variant.string(_wm_settings.get_string("button-layout")));
                builder.add("{s@a{sv}}", "org.gnome.desktop.wm.preferences", inner.end());
            }
            foreach (unowned string ns in EXTRA_NAMESPACES) {
                bool wanted = want_all;
                foreach (var requested in namespaces) {
                    if (ns_matches(requested, ns)) wanted = true;
                }
                var extra = _extra_settings.get(ns);
                if (!wanted || extra == null) continue;
                var inner = new VariantBuilder(new VariantType("a{sv}"));
                foreach (unowned string entry in EXTRA_KEYS) {
                    if (!entry.has_prefix(ns + "/")) continue;
                    string key = entry.substring(ns.length + 1);
                    if (extra.settings_schema.has_key(key)) inner.add("{sv}", key, extra.get_value(key));
                }
                builder.add("{s@a{sv}}", ns, inner.end());
            }
            invocation.return_value(new Variant.tuple({ builder.end() }));
        }

        private void _handle_read(Variant parameters, DBusMethodInvocation invocation) {
            string ns, key;
            parameters.get("(ss)", out ns, out key);

            if (ns == "org.freedesktop.appearance" && key == "color-scheme") {
                invocation.return_value(new Variant.tuple({
                    new Variant.variant(new Variant.uint32(_get_color_scheme()))
                }));
                return;
            }
            if (ns == "org.freedesktop.appearance" && key == "contrast") {
                invocation.return_value(new Variant.tuple({
                    new Variant.variant(new Variant.uint32(_get_contrast()))
                }));
                return;
            }
            if (_extra_has(ns, key)) {
                invocation.return_value(new Variant.tuple({
                    new Variant.variant(_extra_settings.get(ns).get_value(key))
                }));
                return;
            }
            if (ns == "org.freedesktop.appearance" && key == "accent-color") {
                invocation.return_value(new Variant.tuple({
                    new Variant.variant(_get_accent_color_variant())
                }));
                return;
            }
            if (ns == "org.gnome.desktop.interface") {
                if (key == "color-scheme") {
                    invocation.return_value(new Variant.tuple({
                        new Variant.variant(new Variant.string(_get_gnome_color_scheme()))
                    }));
                    return;
                }
                if (key == "accent-color") {
                    invocation.return_value(new Variant.tuple({
                        new Variant.variant(new Variant.string(_get_accent_color()))
                    }));
                    return;
                }
                // Proxy the real interface keys so clients reading them through
                // the portal get the actual value instead of a NotFound error.
                if (_iface_settings != null && key in IFACE_KEYS
                        && _iface_settings.settings_schema.has_key(key)) {
                    invocation.return_value(new Variant.tuple({
                        new Variant.variant(_iface_settings.get_value(key))
                    }));
                    return;
                }
            }
            if (ns == "org.gnome.desktop.wm.preferences" && key == "button-layout"
                    && _wm_settings != null
                    && _wm_settings.settings_schema.has_key("button-layout")) {
                invocation.return_value(new Variant.tuple({
                    new Variant.variant(new Variant.string(_wm_settings.get_string("button-layout")))
                }));
                return;
            }
            invocation.return_error_literal(
                Quark.from_string("XDGDesktopPortal"), 2, "Setting not found");
        }

        // Emits the appearance and gnome-interface color-scheme SettingChanged
        // signals. Driven by ThemeMode.changed (covering both GSettings edits
        // and the adaptive schedule timer flips), not by a single key change.
        private void _emit_color_scheme_changed() {
            if (_conn == null) return;
            try {
                _conn.emit_signal(null,
                    "/org/freedesktop/portal/desktop",
                    "org.freedesktop.impl.portal.Settings",
                    "SettingChanged",
                    new Variant("(ssv)",
                        "org.freedesktop.appearance",
                        "color-scheme",
                        new Variant.uint32(_get_color_scheme())));
            } catch (Error e) {
                warning("SettingsPortal: failed to emit SettingChanged for color-scheme: %s", e.message);
            }
            try {
                _conn.emit_signal(null,
                    "/org/freedesktop/portal/desktop",
                    "org.freedesktop.impl.portal.Settings",
                    "SettingChanged",
                    new Variant("(ssv)",
                        "org.gnome.desktop.interface",
                        "color-scheme",
                        new Variant.string(_get_gnome_color_scheme())));
            } catch (Error e) {
                warning("SettingsPortal: failed to emit SettingChanged for gnome color-scheme: %s", e.message);
            }
        }

        private void _on_setting_changed(string key) {
            if (_conn == null) return;
            if (key == "accent-color" || key == "custom-accent-color") {
                try {
                    _conn.emit_signal(null,
                        "/org/freedesktop/portal/desktop",
                        "org.freedesktop.impl.portal.Settings",
                        "SettingChanged",
                        new Variant("(ssv)",
                            "org.freedesktop.appearance",
                            "accent-color",
                            _get_accent_color_variant()));
                } catch (Error e) {
                    warning("SettingsPortal: failed to emit SettingChanged for appearance accent-color: %s", e.message);
                }
                try {
                    _conn.emit_signal(null,
                        "/org/freedesktop/portal/desktop",
                        "org.freedesktop.impl.portal.Settings",
                        "SettingChanged",
                        new Variant("(ssv)",
                            "org.gnome.desktop.interface",
                            "accent-color",
                            new Variant.string(_get_accent_color())));
                } catch (Error e) {
                    warning("SettingsPortal: failed to emit SettingChanged for accent-color: %s", e.message);
                }
            }
        }

        private uint32 _get_color_scheme() {
            bool dark = Singularity.Style.ThemeMode.get_default().app_dark();
            return dark ? 1 : 2;
        }

        // org.gnome.desktop.interface uses "prefer-dark"/"default" strings
        private string _get_gnome_color_scheme() {
            bool dark = Singularity.Style.ThemeMode.get_default().app_dark();
            return dark ? "prefer-dark" : "default";
        }

        private string _get_accent_color() {
            string color = _desktop_settings.get_string("accent-color");
            if (color == "wallpaper" || color == "custom" || color.has_prefix("#"))
                return _nearest_named_accent(_resolve_accent_hex());
            return color;
        }

        private string _nearest_named_accent(string hex) {
            if (!(hex.has_prefix("#") && hex.length >= 7)) return "blue";
            int r = _hex_nibble(hex[1]) * 16 + _hex_nibble(hex[2]);
            int g = _hex_nibble(hex[3]) * 16 + _hex_nibble(hex[4]);
            int b = _hex_nibble(hex[5]) * 16 + _hex_nibble(hex[6]);
            string[] names = { "blue", "teal", "green", "yellow", "orange", "red", "pink", "purple", "slate" };
            string[] hexes = { "#3584e4", "#2190a4", "#3a944a", "#e5a50a", "#e66100", "#e01b24", "#d56199", "#9141ac", "#787878" };
            string best = "blue";
            long best_d = long.MAX;
            for (int i = 0; i < names.length; i++) {
                int rr = _hex_nibble(hexes[i][1]) * 16 + _hex_nibble(hexes[i][2]);
                int gg = _hex_nibble(hexes[i][3]) * 16 + _hex_nibble(hexes[i][4]);
                int bb = _hex_nibble(hexes[i][5]) * 16 + _hex_nibble(hexes[i][6]);
                long d = (long)(r - rr) * (r - rr) + (long)(g - gg) * (g - gg) + (long)(b - bb) * (b - bb);
                if (d < best_d) { best_d = d; best = names[i]; }
            }
            return best;
        }

        // Resolve the configured accent to a "#rrggbb" hex string. Named
        // swatches map to their fixed hex; "wallpaper" reads the resolved hex
        // the shell stores in custom-accent-color; an explicit hex passes
        // through. Mirrors the table in libsingularity's StyleManager.
        private string _resolve_accent_hex() {
            string c = _desktop_settings.get_string("accent-color");
            if (c.has_prefix("#") && c.length >= 7) return c;
            // Both "custom" and "wallpaper" store their resolved hex in
            // custom-accent-color (the shell writes the sampled wallpaper colour
            // there too).
            if (c == "custom" || c == "wallpaper") {
                string custom = _desktop_settings.get_string("custom-accent-color");
                return (custom.has_prefix("#") && custom.length >= 7) ? custom : "#3584e4";
            }
            switch (c) {
                case "teal":   return "#2190a4";
                case "green":  return "#3a944a";
                case "yellow": return "#e5a50a";
                case "orange": return "#e66100";
                case "red":    return "#e01b24";
                case "pink":   return "#d56199";
                case "purple": return "#9141ac";
                case "slate":  return "#787878";
                default:       return "#3584e4";
            }
        }

        private static int _hex_nibble(char c) {
            if (c >= '0' && c <= '9') return c - '0';
            if (c >= 'a' && c <= 'f') return c - 'a' + 10;
            if (c >= 'A' && c <= 'F') return c - 'A' + 10;
            return 0;
        }

        // The org.freedesktop.appearance accent-color value: a (ddd) tuple of
        // red, green, blue as doubles in [0, 1]. This is what GTK4/libadwaita
        // apps read to follow the system accent.
        private Variant _get_accent_color_variant() {
            string hex = _resolve_accent_hex();
            double r = (_hex_nibble(hex[1]) * 16 + _hex_nibble(hex[2])) / 255.0;
            double g = (_hex_nibble(hex[3]) * 16 + _hex_nibble(hex[4])) / 255.0;
            double b = (_hex_nibble(hex[5]) * 16 + _hex_nibble(hex[6])) / 255.0;
            return new Variant("(ddd)", r, g, b);
        }
    }
}
