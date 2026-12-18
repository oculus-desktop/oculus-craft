/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * The font family drop-down: the families the display offers (or a list the app sets), searchable, with
     * a way to show a family the picker does not list because it came with the document.
     */
    public class FontPicker : Object {
        public Gtk.DropDown widget { get; private set; }
        private Gtk.StringList names = new Gtk.StringList (null);
        private unowned FormatControls controls;

        internal FontPicker (FormatControls controls, string engine_command, string key = "name") {
            this.controls = controls;
            widget = new Gtk.DropDown (names, new Gtk.PropertyExpression (typeof (Gtk.StringObject), null, "string")) {
                tooltip_text = _("Font"),
                enable_search = true,
                width_request = 170
            };
            widget.update_property (Gtk.AccessibleProperty.LABEL, _("Font"), -1);
            widget.notify["selected"].connect (() => {
                var item = widget.selected_item as Gtk.StringObject;
                if (!controls.syncing && item != null) {
                    controls.command (engine_command, FormatControls.string_params (key, item.string));
                    controls.done ();
                }
            });
        }

        /** Lists the families the display has, sorted. */
        public void use_installed () {
            var families = new GenericArray<string> ();
            Pango.FontFamily[] found;
            widget.get_pango_context ().list_families (out found);
            foreach (var family in found) {
                families.add (family.get_name ());
            }
            families.sort ((a, b) => a.collate (b));
            string[] list = {};
            for (int i = 0; i < families.length; i++) {
                list += families[i];
            }
            set_families (list);
        }

        public void set_families (string[] families) {
            var before = controls.syncing;
            controls.syncing = true;
            names.splice (0, names.get_n_items (), families);
            widget.selected = Gtk.INVALID_LIST_POSITION;
            controls.syncing = before;
        }

        /** Shows `family`, adding it to the list when it is not there. Null shows nothing. Call while syncing. */
        public void show (string? family) {
            if (family == null || family == "") {
                widget.selected = Gtk.INVALID_LIST_POSITION;
                return;
            }
            for (uint i = 0; i < names.get_n_items (); i++) {
                if (names.get_string (i) == family) {
                    widget.selected = i;
                    return;
                }
            }
            names.append (family);
            widget.selected = names.get_n_items () - 1;
        }
    }

    /** A row of exclusive alignment buttons: one is always active, and the active one cannot be switched off. */
    public class AlignmentGroup : Object {
        public Gtk.Box widget { get; private set; }
        private Gtk.ToggleButton[] buttons = {};
        private string[] ids;

        internal AlignmentGroup (FormatControls controls, string[] ids, string[] icons, string[] labels,
                                 string?[] actions, string[] engine_commands) {
            this.ids = ids;
            widget = controls.group ();
            for (int i = 0; i < ids.length; i++) {
                var button = controls.toggle (icons[i], labels[i], actions[i], null);
                var engine_command = engine_commands[i];
                button.toggled.connect (() => {
                    if (controls.syncing) {
                        return;
                    }
                    if (button.active) {
                        controls.command (engine_command, null);
                        controls.done ();
                    } else {
                        // Clicking the active alignment must not leave nothing selected.
                        controls.syncing = true;
                        button.active = true;
                        controls.syncing = false;
                    }
                });
                buttons += button;
                widget.append (button);
            }
        }

        /** Shows which alignment the selection has. Call while syncing. */
        public void show (string? id) {
            for (int i = 0; i < ids.length; i++) {
                buttons[i].active = ids[i] == id;
            }
        }
    }

    /**
     * The building blocks of an app's formatting bar, so Quill, Cellmere and Lectern have the same controls
     * with the same behaviour: flat toggle and plain buttons with tooltips and accessible names, the font and
     * size pickers, colour swatches, alignment and the wrapping row they sit in. Every control sends an engine
     * command through `command` and gives the keyboard back through `done`; while `syncing` (the bar showing
     * the selection) nothing is sent.
     */
    public class FormatControls : Object {
        /** An engine command to run, e.g. ("format.size", "{\"size\":14}"). */
        public signal void command (string name, string? params_json);
        /** Hands keyboard focus back to the content after a choice. */
        public signal void done ();

        /** True while the bar is showing the selection's formatting rather than being used. */
        public bool syncing { get; set; default = false; }
        /** The style class that makes a colour button a round swatch (`<app>-swatch`). */
        public string swatch_class { get; construct; }

        public FormatControls (string app) {
            Object (swatch_class: app + "-swatch");
        }

        public static string string_params (string name, string value) {
            var b = new Json.Builder ();
            b.begin_object ().set_member_name (name).add_string_value (value).end_object ();
            return Json.to_string (b.get_root (), false);
        }

        /** `RRGGBB`, upper case. */
        public static string hex (Gdk.RGBA c) {
            return "%02X%02X%02X".printf ((int) Math.round (c.red * 255), (int) Math.round (c.green * 255),
                                          (int) Math.round (c.blue * 255));
        }

        // --- layout ---------------------------------------------------------------------------

        /** The row the groups sit in; a narrow window wraps it instead of cutting controls off. */
        public Adw.WrapBox wrap_row () {
            return new Adw.WrapBox () {
                margin_start = 6,
                margin_end = 6,
                margin_top = 4,
                margin_bottom = 4,
                child_spacing = 12,
                line_spacing = 4
            };
        }

        public Gtk.Separator separator () {
            return new Gtk.Separator (Gtk.Orientation.VERTICAL) { margin_top = 4, margin_bottom = 4 };
        }

        /** Flat buttons side by side: an active toggle is the only one with a background. */
        public Gtk.Box group () {
            return new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        }

        public Gtk.Box spaced () {
            return new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        }

        // --- buttons --------------------------------------------------------------------------

        /**
         * A flat toggle. With an `engine_command` a click sends it; with null the caller connects its own
         * handler. A click, not "toggled", so it does not fire when the bar follows the selection.
         */
        public Gtk.ToggleButton toggle (string? icon, string label, string? action, string? engine_command,
                                        string? text = null) {
            var button = new Gtk.ToggleButton () {
                css_classes = { "flat", "toggle" },
                focus_on_click = false,
                tooltip_markup = action != null ? Application.accel_tooltip (action, label) : label
            };
            if (icon != null) {
                button.icon_name = icon;
            } else if (text != null) {
                button.child = new Gtk.Label (text);
            }
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            if (engine_command != null) {
                button.clicked.connect (() => {
                    if (!syncing) {
                        command (engine_command, null);
                        done ();
                    }
                });
            }
            return button;
        }

        public Gtk.Button plain (string icon, string label, string? action, string engine_command,
                                 string? params_json = null) {
            var button = new Gtk.Button.from_icon_name (icon) {
                css_classes = { "flat", "toggle" },
                focus_on_click = false,
                tooltip_markup = action != null ? Application.accel_tooltip (action, label) : label
            };
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            button.clicked.connect (() => {
                command (engine_command, params_json);
                done ();
            });
            return button;
        }

        /** A flat button with a short text, like "%" or ".0+". */
        public Gtk.Button text_button (string text, string label, string engine_command) {
            var button = new Gtk.Button.with_label (text) {
                css_classes = { "flat", "toggle" },
                focus_on_click = false,
                tooltip_text = label
            };
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            button.clicked.connect (() => {
                command (engine_command, null);
                done ();
            });
            return button;
        }

        /** A flat menu button with a text `label` or, when `icon` is set, an icon named `label` for readers. */
        public Gtk.MenuButton menu_button (string label, string? icon, string? tooltip, MenuModel menu) {
            var button = new Gtk.MenuButton () {
                css_classes = { "flat", "toggle" },
                tooltip_text = tooltip ?? label,
                menu_model = menu
            };
            if (icon != null) {
                button.icon_name = icon;
            } else {
                button.label = label;
            }
            button.update_property (Gtk.AccessibleProperty.LABEL, tooltip ?? label, -1);
            return button;
        }

        /**
         * A colour swatch. A new colour sends `engine_command` with `{"color": "<hex>"}`, `#`-prefixed when
         * the engine wants it.
         */
        public Gtk.ColorDialogButton color_button (string label, string engine_command, Gdk.RGBA initial,
                                                   bool hash_prefix = false) {
            var button = new Gtk.ColorDialogButton (new Gtk.ColorDialog () { title = label, with_alpha = false }) {
                tooltip_text = label,
                rgba = initial
            };
            button.add_css_class (swatch_class);
            button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
            button.notify["rgba"].connect (() => {
                Gdk.RGBA? c = button.get_rgba ();
                if (!syncing && c != null) {
                    command (engine_command, string_params ("color", (hash_prefix ? "#" : "") + hex (c)));
                    done ();
                }
            });
            return button;
        }

        // --- pickers --------------------------------------------------------------------------

        public FontPicker font_picker (string engine_command, string key = "name") {
            return new FontPicker (this, engine_command, key);
        }

        /** The font size field; a new size sends `engine_command` with `{"size": n}`. */
        public Gtk.SpinButton size_spin (string engine_command) {
            var spin = new Gtk.SpinButton.with_range (6, 96, 1) {
                value = 11,
                tooltip_text = _("Font Size"),
                focus_on_click = false,
                width_chars = 3
            };
            spin.update_property (Gtk.AccessibleProperty.LABEL, _("Font Size"), -1);
            spin.value_changed.connect (() => {
                if (!syncing) {
                    command (engine_command, "{\"size\":%s}".printf (spin.value.to_string ()));
                    done ();
                }
            });
            return spin;
        }

        public AlignmentGroup alignment (string[] ids, string[] icons, string[] labels, string?[] actions,
                                         string[] engine_commands) {
            return new AlignmentGroup (this, ids, icons, labels, actions, engine_commands);
        }
    }
}
