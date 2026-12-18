/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft.Style {
    /**
     * Loads the app's CSS once the display exists: the rules both apps share (the round colour swatch, which
     * an app opts into with its `<app>-swatch` style class) followed by `app_css`, the app's own. With a `brand`
     * the header bar is coloured in it, in the shade for the light or dark style, following the desktop's choice.
     */
    public void load (string app, string app_css = "", Brand? brand = null) {
        var provider = new Gtk.CssProvider ();
        var brand_provider = new Gtk.CssProvider ();
        provider.load_from_string ("""
            /* The text colour is a small round swatch, like the other colour buttons. */
            colorbutton.%s-swatch button {
                min-width: 0;
                padding: 4px 6px;
            }

            /* The template chosen in "New from Template". */
            row.template-row:selected {
                background-color: alpha(@accent_color, 0.22);
                box-shadow: inset 4px 0 0 @accent_color;
            }

            row.template-row:hover:not(:selected) {
                background-color: alpha(currentColor, 0.07);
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

        if (brand != null) {
            // The shade follows the desktop's light or dark choice, also while the app is running.
            var style_manager = Adw.StyleManager.get_default ();
            brand_provider.load_from_string (brand.css (style_manager.dark));
            style_manager.notify["dark"].connect (() => {
                brand_provider.load_from_string (brand.css (style_manager.dark));
            });
            Gtk.StyleContext.add_provider_for_display (
                Gdk.Display.get_default (),
                brand_provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            );
        }
    }
}
