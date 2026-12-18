/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /** What the zoom actions drive: a document view that can be zoomed. */
    public interface Zoomable : Object {
        public abstract void zoom_in ();
        public abstract void zoom_out ();
        public abstract void zoom_reset ();
        /** Zooms so the document is as wide as the view. Views without the idea may leave it empty. */
        public virtual void zoom_fit_width () {
        }
    }

    /**
     * Zoom out, the current percentage (which resets to 100%) and zoom in, as one group for a status bar. The
     * buttons run `win.zoom-out`, `win.zoom-reset` and `win.zoom-in`; `add_actions` makes those for a window.
     */
    public class ZoomControl : Gtk.Box {
        private Gtk.Button percent_button;
        private int _percent = 100;

        /** The percentage shown. */
        public int percent {
            get {
                return _percent;
            }
            set {
                _percent = value;
                percent_button.label = "%d%%".printf (value);
            }
        }

        public ZoomControl () {
            Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 0);

            var out_button = new Gtk.Button.from_icon_name ("zoom-out-symbolic") {
                action_name = "win.zoom-out",
                css_classes = { "flat" },
                tooltip_markup = Application.accel_tooltip ("win.zoom-out", GLib.dgettext (null, N_ ("Zoom Out")))
            };
            out_button.update_property (Gtk.AccessibleProperty.LABEL, GLib.dgettext (null, N_ ("Zoom Out")), -1);

            percent_button = new Gtk.Button.with_label ("100%") {
                action_name = "win.zoom-reset",
                css_classes = { "flat" },
                tooltip_markup = Application.accel_tooltip ("win.zoom-reset", GLib.dgettext (null, N_ ("Reset Zoom")))
            };
            percent_button.add_css_class (Granite.CssClass.NUMERIC);

            var in_button = new Gtk.Button.from_icon_name ("zoom-in-symbolic") {
                action_name = "win.zoom-in",
                css_classes = { "flat" },
                tooltip_markup = Application.accel_tooltip ("win.zoom-in", GLib.dgettext (null, N_ ("Zoom In")))
            };
            in_button.update_property (Gtk.AccessibleProperty.LABEL, GLib.dgettext (null, N_ ("Zoom In")), -1);

            append (out_button);
            append (percent_button);
            append (in_button);
        }

        /** Adds `zoom-in`, `zoom-out`, `zoom-reset` and `zoom-fit-width` to a window, driving `target`. */
        public static void add_actions (ActionMap window, Zoomable target) {
            var zoom_in = new SimpleAction ("zoom-in", null);
            zoom_in.activate.connect (() => target.zoom_in ());
            window.add_action (zoom_in);

            var zoom_out = new SimpleAction ("zoom-out", null);
            zoom_out.activate.connect (() => target.zoom_out ());
            window.add_action (zoom_out);

            var zoom_reset = new SimpleAction ("zoom-reset", null);
            zoom_reset.activate.connect (() => target.zoom_reset ());
            window.add_action (zoom_reset);

            var zoom_fit = new SimpleAction ("zoom-fit-width", null);
            zoom_fit.activate.connect (() => target.zoom_fit_width ());
            window.add_action (zoom_fit);
        }

        /** The accelerators every app binds to the zoom actions. */
        public static void add_accels (Gtk.Application app) {
            app.set_accels_for_action ("win.zoom-in", { "<Control>plus", "<Control>equal", "<Control>KP_Add" });
            app.set_accels_for_action ("win.zoom-out", { "<Control>minus", "<Control>KP_Subtract" });
            app.set_accels_for_action ("win.zoom-reset", { "<Control>0", "<Control>KP_0" });
        }
    }
}
