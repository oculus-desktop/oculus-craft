/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * The strip under a document: an expanding start widget (a message, the sheet tabs), any extra widgets, then
     * the zoom control. Apps keep the content, this keeps the layout and the zoom group.
     */
    public class StatusBar : Gtk.Box {
        /** The zoom group at the end; set its `percent` to follow the view. */
        public ZoomControl zoom { get; private set; default = new ZoomControl (); }

        private Gtk.Widget? start_widget = null;

        /** A status bar with `start` expanding to fill the space before the zoom. */
        public StatusBar (Gtk.Widget? start = null) {
            Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 12);
            if (start != null) {
                set_start (start);
            }
            append (zoom);
        }

        /** A start label that shows a message, left-aligned and expanding. */
        public static Gtk.Label message_label () {
            return new Gtk.Label ("") { halign = Gtk.Align.START, hexpand = true, ellipsize = Pango.EllipsizeMode.END };
        }

        public void set_start (Gtk.Widget widget) {
            if (start_widget != null) {
                remove (start_widget);
            }
            widget.hexpand = true;
            start_widget = widget;
            prepend (widget);
        }

        /** Adds `widget` between the start widget and the zoom. */
        public void add_extra (Gtk.Widget widget) {
            insert_child_after (widget, start_widget);
        }
    }
}
