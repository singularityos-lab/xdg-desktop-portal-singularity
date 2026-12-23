using GLib;

namespace Singularity.Portal {

    /**
     * Implements the org.freedesktop.impl.portal.Screenshot interface.
     *
     * Delegates capture to singularity-screenshot and region selection
     * to singularity-region-picker. Color picking uses hyprpicker.
     */
    /**
     * Returns the absolute path of a sibling binary by reading
     * `/proc/self/exe` and looking next to it; falls back to the bare name
     * (which the kernel resolves via PATH) when not found.
     */
    private static string resolve_companion_bin(string name) {
        try {
            string exe = GLib.FileUtils.read_link("/proc/self/exe");
            string exe_dir = GLib.Path.get_dirname(exe);
            string candidate = GLib.Path.build_filename(exe_dir, name);
            if (GLib.FileUtils.test(candidate, GLib.FileTest.IS_EXECUTABLE))
                return candidate;
        } catch (Error e) {}
        // Hard-coded fallback to the canonical install prefix on this distro.
        string opt = GLib.Path.build_filename("/opt/local/bin", name);
        if (GLib.FileUtils.test(opt, GLib.FileTest.IS_EXECUTABLE))
            return opt;
        return name; // PATH lookup
    }

    [DBus (name = "org.freedesktop.impl.portal.Screenshot")]
    public class ScreenshotPortal : Object {

        /** Takes a screenshot, optionally with interactive region selection. */
        public async void screenshot(
            ObjectPath handle,
            string app_id,
            string parent_window,
            HashTable<string, Variant> options,
            out uint32 response,
            out HashTable<string, Variant> results
        ) throws Error {
            results = new HashTable<string, Variant>(str_hash, str_equal);
            bool interactive = options.contains("interactive") &&
                               options.get("interactive").get_boolean();
            string temp_path = GLib.Path.build_filename(
                Environment.get_tmp_dir(),
                "singularity-screenshot-%d.png".printf((int)Posix.getpid()));
            message("ScreenshotPortal: interactive=%s path=%s", interactive.to_string(), temp_path);
            try {
                // Resolve binaries relative to our own executable so we find
                // them regardless of install prefix (/opt/local/bin,
                // ~/.local/singularity/bin, ...). Falls back to PATH.
                string screenshot_bin = resolve_companion_bin("singularity-screenshot");
                string picker_bin = resolve_companion_bin("singularity-region-picker");
                string[] argv;
                if (interactive) {
                    var picker = new Subprocess.newv({picker_bin},
                        SubprocessFlags.STDIN_INHERIT |
                        SubprocessFlags.STDOUT_PIPE |
                        SubprocessFlags.STDERR_SILENCE);
                    string? region = null;
                    yield picker.communicate_utf8_async(null, null, out region, null);
                    if (!picker.get_if_exited() || picker.get_exit_status() != 0 ||
                            region == null || region.strip() == "") {
                        response = 1;
                        return;
                    }
                    argv = {screenshot_bin, "-g", region.strip(), temp_path};
                } else {
                    argv = {screenshot_bin, temp_path};
                }
                var subprocess = new Subprocess.newv(argv,
                    SubprocessFlags.STDIN_INHERIT |
                    SubprocessFlags.STDOUT_SILENCE |
                    SubprocessFlags.STDERR_SILENCE);
                bool ok = yield subprocess.wait_check_async(null);
                if (ok && FileUtils.test(temp_path, FileTest.EXISTS)) {
                    message("ScreenshotPortal: saved %s", temp_path);
                    results.insert("uri", new Variant.string(Filename.to_uri(temp_path)));
                    response = 0;
                } else {
                    message("ScreenshotPortal: failed, status=%s", ok.to_string());
                    response = 2;
                }
            } catch (Error e) {
                warning("ScreenshotPortal: %s", e.message);
                response = 2;
            }
        }

        /** Picks a color from the screen using hyprpicker. */
        public async void pick_color(
            ObjectPath handle,
            string app_id,
            string parent_window,
            HashTable<string, Variant> options,
            out uint32 response,
            out HashTable<string, Variant> results
        ) throws Error {
            results = new HashTable<string, Variant>(str_hash, str_equal);
            try {
                // spawn_command_line_sync would block the Wayland main loop
                // causing a compositor deadlock with hyprpicker
                string[] argv = {"hyprpicker"};
                var proc = new Subprocess.newv(argv,
                    SubprocessFlags.STDIN_INHERIT |
                    SubprocessFlags.STDOUT_PIPE  |
                    SubprocessFlags.STDERR_SILENCE);
                string? stdout_buf = null;
                yield proc.communicate_utf8_async(null, null, out stdout_buf, null);
                if (proc.get_exit_status() == 0 && stdout_buf != null && stdout_buf.length > 0) {
                    string hex = stdout_buf.strip();
                    double r = 0, g = 0, b = 0;
                    if (hex.has_prefix("#") && hex.length >= 7) {
                        uint64 rval = 0, gval = 0, bval = 0;
                        hex.substring(1, 2).scanf("%llx", out rval);
                        hex.substring(3, 2).scanf("%llx", out gval);
                        hex.substring(5, 2).scanf("%llx", out bval);
                        r = (double)rval / 255.0;
                        g = (double)gval / 255.0;
                        b = (double)bval / 255.0;
                    }
                    results.insert("color", new Variant("(ddd)", r, g, b));
                    response = 0;
                } else {
                    response = 1;
                }
            } catch (Error e) {
                warning("ScreenshotPortal: pick_color failed: %s", e.message);
                response = 2;
            }
        }
    }
}