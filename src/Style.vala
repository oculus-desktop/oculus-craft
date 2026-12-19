/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft.Style {
    /**
     * Calls `show` when the keyboard asks for `widget`'s context menu (the Menu key or Shift+F10), so what a right
     * click reaches is reachable without a mouse.
     */
    public void add_context_menu_keys (Gtk.Widget widget, owned ContextMenu show) {
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((keyval, code, state) => {
            if (keyval == Gdk.Key.Menu || (keyval == Gdk.Key.F10 && (state & Gdk.ModifierType.SHIFT_MASK) != 0)) {
                show ();
                return true;
            }
            return false;
        });
        widget.add_controller (keys);
    }

    public delegate void ContextMenu ();

    /**
     * Makes Tab and Shift+Tab leave a list or grid of choices at once (the arrow keys move within it). Without
     * this, focus stays on the first item of a ListBox or FlowBox and the buttons cannot be reached.
     */
    public void leave_on_tab (Gtk.Widget choices) {
        var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
        keys.key_pressed.connect ((keyval, code, state) => {
            if ((keyval != Gdk.Key.Tab && keyval != Gdk.Key.ISO_Left_Tab) || (state & Gdk.ModifierType.CONTROL_MASK) != 0) {
                return false;
            }
            var window = choices.get_root () as Gtk.Window;
            if (window == null) {
                return false;
            }
            var back = keyval == Gdk.Key.ISO_Left_Tab || (state & Gdk.ModifierType.SHIFT_MASK) != 0;
            var direction = back ? Gtk.DirectionType.TAB_BACKWARD : Gtk.DirectionType.TAB_FORWARD;
            var chooser = keys.get_widget ();
            chooser.can_focus = false;
            if (!window.child_focus (direction)) {
                window.set_focus (null);
                window.child_focus (direction);
            }
            chooser.can_focus = true;
            return true;
        });
        choices.add_controller (keys);
    }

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

            /* Header bar buttons are flat (elementary HIG): no box or border until hovered, pressed or checked. */
            headerbar > windowhandle > box > box > menubutton > button,
            headerbar > windowhandle > box > box > .linked > button,
            headerbar > windowhandle > box > box > .linked > menubutton > button {
                background: none;
                border-color: transparent;
                box-shadow: none;
            }

            headerbar > windowhandle > box > box > menubutton > button:hover,
            headerbar > windowhandle > box > box > .linked > button:hover {
                background: alpha(currentColor, 0.14);
            }

            headerbar > windowhandle > box > box > button:checked,
            headerbar > windowhandle > box > box > menubutton > button:checked {
                background: alpha(currentColor, 0.22);
            }

            /* Window controls are plain icons: no circle behind them. */
            headerbar windowcontrols button > image {
                background: none;
                border: none;
                box-shadow: none;
            }

            /* A toggle that is on (bold, alignment...) shows it in the accent colour. */
            box:not(.titlebar) > button.toggle:checked,
            .linked > button.toggle:checked {
                background-image: none;
                background-color: alpha(@accent_color, 0.28);
                box-shadow: inset 0 -2px 0 @accent_color;
            }

            toast {
                background-color: rgba(30, 30, 30, 0.94);
                color: white;
                border-radius: 9px;
                padding: 6px 9px;
            }

            toast button {
                background: rgba(255, 255, 255, 0.16);
                color: white;
                border: none;
                box-shadow: none;
                text-shadow: none;
            }

            /* A colour split button takes little more room than the swatch alone. */
            .color-split > button,
            .color-split > menubutton > button {
                min-width: 0;
                padding-left: 4px;
                padding-right: 4px;
            }

            .color-split > menubutton arrow {
                min-width: 10px;
                -gtk-icon-size: 10px;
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
