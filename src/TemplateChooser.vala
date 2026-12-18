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

        public void add (string id, string title, string? description = null) {
            ids += id;
            titles += title;
            descriptions += description ?? "";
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
                row_box.append (new Gtk.Image.from_icon_name (icon_name) { pixel_size = 32 });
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
                list.append (row);
            }
            list.select_row (list.get_row_at_index (0));

            var scroller = new Gtk.ScrolledWindow () {
                child = list,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                min_content_height = 120,
                max_content_height = 420,
                propagate_natural_height = true
            };
            var dialog = new Panel (title, scroller, 420, accept_label != "" ? accept_label : GLib.dgettext (null, "Create"));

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
