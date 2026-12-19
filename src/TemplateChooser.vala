/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * "New from Template": a list of starting points, each with a title and a one-line description.
     * The app adds its entries (the first is the default) and awaits `choose`, which returns the id of
     * the entry picked or null when the dialog is cancelled.
     */
    public class TemplateChooser : Object {
        public string title { get; set; default = ""; }
        public string accept_label { get; set; default = ""; }
        /** An icon shown beside every entry. */
        public string icon_name { get; set; default = "document-new"; }

        private string[] ids = {};
        private string[] titles = {};
        private string[] descriptions = {};
        private Gtk.Widget?[] previews = {};

        /**
         * Adds an entry. `preview`, when given, is shown at the left of the row instead of the icon: any
         * widget, sized by the caller, that is non-interactive (the chooser makes it untargetable). The
         * chooser keeps it alive until it closes.
         */
        public void add (string id, string title, string? description = null, Gtk.Widget? preview = null) {
            ids += id;
            titles += title;
            descriptions += description ?? "";
            previews += preview;
        }

        public async string? choose (Gtk.Widget? parent) {
            if (ids.length == 0) {
                return null;
            }
            var list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.SINGLE,
                activate_on_single_click = false
            };
            list.add_css_class ("rich-list");
            list.add_css_class (Granite.CssClass.CARD);
            for (int i = 0; i < ids.length; i++) {
                var row_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
                if (previews[i] != null) {
                    var frame = new Gtk.Frame (null) { child = previews[i], valign = Gtk.Align.CENTER };
                    frame.can_target = false;
                    frame.can_focus = false;
                    // A picture of the document, not a control: screen readers skip it.
                    frame.update_property (Gtk.AccessibleProperty.LABEL, GLib.dgettext (null, N_ ("Preview")), -1);
                    row_box.append (frame);
                } else {
                    row_box.append (new Gtk.Image.from_icon_name (icon_name) { pixel_size = 32 });
                }
                var text = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { valign = Gtk.Align.CENTER, hexpand = true };
                text.append (new Gtk.Label (titles[i]) { halign = Gtk.Align.START, xalign = 0 });
                if (descriptions[i] != "") {
                    var detail = new Gtk.Label (descriptions[i]) { halign = Gtk.Align.START, xalign = 0, wrap = true };
                    detail.add_css_class (Granite.CssClass.DIM);
                    text.append (detail);
                }
                row_box.append (text);
                var row = new Gtk.ListBoxRow () { child = row_box };
                row.update_property (Gtk.AccessibleProperty.LABEL, titles[i], -1);
                // Rows are clickable: a pointer cursor, and the chosen one shows in the accent colour.
                row.cursor = new Gdk.Cursor.from_name ("pointer", null);
                row.add_css_class ("template-row");
                list.append (row);
            }
            list.select_row (list.get_row_at_index (0));
            Style.leave_on_tab (list);

            var scroller = new Gtk.ScrolledWindow () {
                child = list,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                min_content_height = 120,
                max_content_height = 420,
                propagate_natural_height = true
            };
            var dialog = new Panel (title, scroller, 480, accept_label != "" ? accept_label : GLib.dgettext (null, N_ ("Create")));

            string? picked = null;
            dialog.applied.connect (() => {
                var selected = list.get_selected_row ();
                if (selected != null) {
                    picked = ids[selected.get_index ()];
                }
            });
            // Double-click or Enter on a row accepts, as the Create button does.
            list.row_activated.connect ((row) => {
                list.select_row (row);
                dialog.response (Gtk.ResponseType.ACCEPT);
            });
            // Panel's own handler runs first (it closes the dialog and emits `applied`); this resumes the caller.
            var finished = false;
            dialog.response.connect (() => {
                if (!finished) {
                    finished = true;
                    Idle.add (() => {
                        choose.callback ();
                        return Source.REMOVE;
                    });
                }
            });
            dialog.show_over (parent);
            yield;
            return picked;
        }
    }
}
