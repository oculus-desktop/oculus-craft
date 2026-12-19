/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /** The toggles next to the search field. */
    public struct FindOptions {
        public bool match_case;
        public bool whole_word;
    }

    /**
     * What a find bar searches. The bar owns the widgets and the flow (search as you type, Enter for next,
     * Escape to close, a status line read out to screen readers); the provider owns the engine calls and the
     * wording of their results.
     */
    public interface FindProvider : Object {
        /** The search field's placeholder and accessible name, e.g. "Find in Document". */
        public abstract string find_label { owned get; }
        /** Whether Match Case and Whole Words are offered. */
        public virtual bool has_options { get { return false; } }
        /** Whether the previous-match button is offered. */
        public virtual bool has_previous { get { return false; } }
        /** Whether the document can be changed from the bar: Replace is offered only then. */
        public virtual bool has_replace { get { return true; } }
        /** Whether to search on every change of the text rather than on Enter. */
        public virtual bool find_as_you_type { get { return false; } }

        /** Selects the next (or previous) match. Returns a status such as "3 matches", or null for none. */
        public abstract async string? find_match (string text, FindOptions options, bool forward);
        /** Replaces the current match, or every match. Returns a status such as "2 replaced", or null. */
        public abstract async string? replace_match (string text, string with, FindOptions options, bool all);
        /** Gives the keyboard back to the document when the bar closes. */
        public abstract void focus_content ();
    }

    /**
     * Find and Replace in a bar above the content. One for every Oculus Office app: an app implements
     * `FindProvider` and puts the bar in its layout; `win.find` calls `show_bar`.
     */
    public class FindBar : Gtk.Box {
        private unowned FindProvider provider;
        private Gtk.SearchBar bar = new Gtk.SearchBar ();
        private Gtk.SearchEntry entry;
        private Gtk.Entry replacement;
        private Gtk.Label status;
        private Gtk.ToggleButton match_case;
        private Gtk.ToggleButton whole_word;
        private Gtk.ToggleButton replace_toggle;

        public string text {
            get { return entry.text; }
            set { entry.text = value; }
        }

        public FindBar (FindProvider provider) {
            this.provider = provider;
            build ();
        }

        /** Opens the bar with the focus in the search field; `replacing` also shows the replace row. */
        public void show_bar (bool replacing = false) {
            bar.search_mode_enabled = true;
            replace_toggle.active = provider.has_replace && (replacing || replace_toggle.active);
            entry.grab_focus ();
        }

        /** Closes the bar; the keyboard goes back to the document. False when it was not open. */
        public bool hide_bar () {
            if (!bar.search_mode_enabled) {
                return false;
            }
            bar.search_mode_enabled = false;
            return true;
        }

        /** Jumps to the next (or previous) match; opens the bar first when there is nothing to search for. */
        public void find_next (bool forward = true) {
            if (entry.text == "") {
                show_bar ();
                return;
            }
            search.begin (forward);
        }

        private void build () {
            var label = provider.find_label;
            entry = new Gtk.SearchEntry () { placeholder_text = label, width_chars = 32, hexpand = true };
            entry.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            // A fixed width, so the buttons do not move as the count changes.
            status = new Gtk.Label ("") { width_chars = 16, max_width_chars = 24, xalign = 0,
                                          ellipsize = Pango.EllipsizeMode.END };
            status.add_css_class ("dim-label");
            status.add_css_class ("numeric");

            var find_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            find_row.append (entry);

            var next = new Gtk.Button.from_icon_name ("go-down-symbolic") {
                tooltip_markup = Application.accel_tooltip ("win.find-next", _("Next Match"))
            };
            next.update_property (Gtk.AccessibleProperty.LABEL, _("Next Match"), -1);
            var arrows = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            arrows.add_css_class ("linked");
            if (provider.has_previous) {
                var previous = new Gtk.Button.from_icon_name ("go-up-symbolic") {
                    tooltip_markup = Application.accel_tooltip ("win.find-previous", _("Previous Match"))
                };
                previous.update_property (Gtk.AccessibleProperty.LABEL, _("Previous Match"), -1);
                previous.clicked.connect (() => search.begin (false));
                arrows.append (previous);
                entry.previous_match.connect (() => search.begin (false));
            }
            arrows.append (next);
            find_row.append (arrows);

            match_case = new Gtk.ToggleButton.with_label (_("Aa")) { tooltip_text = _("Match Case") };
            match_case.update_property (Gtk.AccessibleProperty.LABEL, _("Match Case"), -1);
            whole_word = new Gtk.ToggleButton.with_label (_("Words")) { tooltip_text = _("Whole Words Only") };
            whole_word.update_property (Gtk.AccessibleProperty.LABEL, _("Whole Words Only"), -1);
            if (provider.has_options) {
                var options = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
                options.add_css_class ("linked");
                options.append (match_case);
                options.append (whole_word);
                find_row.append (options);
                match_case.toggled.connect (() => search.begin (true));
                whole_word.toggled.connect (() => search.begin (true));
            }

            replace_toggle = new Gtk.ToggleButton () {
                icon_name = "edit-find-replace-symbolic",
                tooltip_markup = Application.accel_tooltip ("win.replace", _("Find and Replace"))
            };
            replace_toggle.update_property (Gtk.AccessibleProperty.LABEL, _("Find and Replace"), -1);
            replace_toggle.visible = provider.has_replace;
            find_row.append (replace_toggle);
            find_row.append (status);

            replacement = new Gtk.Entry () { placeholder_text = _("Replace With"), width_chars = 32, hexpand = true };
            replacement.update_property (Gtk.AccessibleProperty.LABEL, _("Replace With"), -1);
            var replace_one = new Gtk.Button.with_label (_("Replace"));
            var replace_all = new Gtk.Button.with_label (_("Replace All"));
            var replace_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            replace_row.append (replacement);
            replace_row.append (replace_one);
            replace_row.append (replace_all);
            var replace_revealer = new Gtk.Revealer () { child = replace_row, reveal_child = false };
            replace_toggle.bind_property ("active", replace_revealer, "reveal-child");

            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            box.append (find_row);
            box.append (replace_revealer);
            bar.child = box;
            bar.connect_entry (entry);
            append (bar);
            // Escape closes from any of the bar's controls, not only the search field.
            var keys = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
            keys.key_pressed.connect ((keyval, code, state) => keyval == Gdk.Key.Escape && hide_bar ());
            add_controller (keys);
            // Tab goes from what to find straight to what to replace it with.
            var tab = new Gtk.EventControllerKey () { propagation_phase = Gtk.PropagationPhase.CAPTURE };
            tab.key_pressed.connect ((keyval, code, state) => {
                if (keyval != Gdk.Key.Tab || !replace_toggle.active || (state & Gdk.ModifierType.SHIFT_MASK) != 0) {
                    return false;
                }
                return replacement.grab_focus ();
            });
            entry.add_controller (tab);

            if (provider.find_as_you_type) {
                entry.search_changed.connect (() => search.begin (true));
            }
            entry.activate.connect (() => search.begin (true));
            entry.next_match.connect (() => search.begin (true));
            next.clicked.connect (() => search.begin (true));
            replace_one.clicked.connect (() => substitute.begin (false));
            replace_all.clicked.connect (() => substitute.begin (true));
            replacement.activate.connect (() => substitute.begin (false));
            bar.notify["search-mode-enabled"].connect (() => {
                if (!bar.search_mode_enabled) {
                    status.label = "";
                    provider.focus_content ();
                }
            });
        }

        private FindOptions options () {
            return { match_case.active, whole_word.active };
        }

        private void show_status (string? message) {
            status.label = message ?? "";
            if (message != null && message != "") {
                announce (message, Gtk.AccessibleAnnouncementPriority.LOW);
            }
        }

        private async void search (bool forward) {
            if (entry.text == "") {
                status.label = "";
                return;
            }
            show_status (yield provider.find_match (entry.text, options (), forward));
        }

        private async void substitute (bool all) {
            if (entry.text == "") {
                return;
            }
            show_status (yield provider.replace_match (entry.text, replacement.text, options (), all));
        }
    }
}
