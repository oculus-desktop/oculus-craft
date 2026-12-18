/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft.Style {
    /**
     * Loads the app's CSS once the display exists: the rules both apps share (the round colour swatch, which
     * an app opts into with its `<app>-swatch` style class) followed by `app_css`, the app's own.
     */
    public void load (string app, string app_css = "") {
        var provider = new Gtk.CssProvider ();
        provider.load_from_string ("""
            /* The text colour is a small round swatch, like the other colour buttons. */
            colorbutton.%s-swatch button {
                min-width: 0;
                padding: 4px 6px;
            }

            colorbutton.%s-swatch colorswatch {
                min-width: 18px;
                min-height: 18px;
                border-radius: 50%;
            }

        """.printf (app, app) + app_css);

        Gtk.StyleContext.add_provider_for_display (
            Gdk.Display.get_default (),
            provider,
            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        );
    }
}
