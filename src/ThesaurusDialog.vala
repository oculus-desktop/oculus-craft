/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * Synonyms of a word; picking one emits `chosen` and closes the dialog. The application finds the word and does
     * the replacing. With several words (the text of a cell) a list above the synonyms picks which one.
     */
    public class ThesaurusDialog : Granite.Dialog {
        private Thesaurus thesaurus;
        private Gtk.Box senses_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        private Gtk.Label heading = new Gtk.Label ("") { xalign = 0 };
        private string[] words = {};

        /** The word whose synonyms are shown, null before a successful look up. */
        public string? word { get; private set; default = null; }
        /** Its position in the list given to `look_up_words`. */
        public int word_index { get; private set; default = -1; }
        /** Synonyms offered. */
        public int synonym_count { get; private set; default = 0; }
        /** The word picker, when there is more than one word. */
        public Gtk.DropDown? picker { get; private set; default = null; }

        /** A synonym was picked for `word`, the `index`th of the words looked up. */
        public signal void chosen (string word, int index, string synonym);

        public ThesaurusDialog (Thesaurus? data = null) {
            Object (title: _("Thesaurus"), modal: true, resizable: false);
            var locale = Intl.setlocale (LocaleCategory.MESSAGES, null);
            thesaurus = data ?? new Thesaurus (locale ?? "en_US");
            default_width = 360;
            heading.add_css_class ("title-2");
            var scroller = new Gtk.ScrolledWindow () {
                child = senses_box, min_content_height = 220, hscrollbar_policy = Gtk.PolicyType.NEVER
            };
            var box = get_content_area ();
            box.append (heading);
            box.append (scroller);
            add_button (_("Close"), Gtk.ResponseType.CLOSE);
            response.connect (() => destroy ());
        }

        /** Shows the synonyms of `given`; false when the thesaurus has none. */
        public bool look_up (string given) {
            return look_up_words ({ given });
        }

        /** Offers a choice of words and shows the first that has synonyms; false when none has. */
        public bool look_up_words (string[] given) {
            words = given;
            for (int i = 0; i < words.length; i++) {
                if (show_word (i)) {
                    if (words.length > 1) {
                        add_picker (i);
                    }
                    return true;
                }
            }
            return false;
        }

        private void add_picker (int selected) {
            var list = new Gtk.StringList (null);
            foreach (var entry in words) {
                list.append (entry);
            }
            picker = new Gtk.DropDown (list, null) { selected = selected };
            picker.update_property (Gtk.AccessibleProperty.LABEL, _("Word"), -1);
            picker.notify["selected"].connect (() => {
                show_word ((int) picker.selected);
            });
            get_content_area ().prepend (picker);
        }

        // Replaces what is shown with the synonyms of one word; false (and an empty list) when it has none.
        private bool show_word (int index) {
            Gtk.Widget? child;
            while ((child = senses_box.get_first_child ()) != null) {
                senses_box.remove (child);
            }
            var target = words[index].strip ();
            synonym_count = 0;
            word = null;
            word_index = -1;
            heading.label = target;
            if (target == "") {
                return false;
            }
            var senses = thesaurus.lookup (target);
            foreach (var sense in senses) {
                var flow = new Gtk.FlowBox () { selection_mode = Gtk.SelectionMode.NONE, max_children_per_line = 4 };
                foreach (var synonym in sense.synonyms) {
                    var replacement = strip_note (synonym);
                    var button = new Gtk.Button.with_label (synonym) {
                        tooltip_text = _("Replace with “%s”").printf (replacement)
                    };
                    button.add_css_class ("flat");
                    button.clicked.connect (() => use_synonym (replacement));
                    flow.append (button);
                    synonym_count++;
                }
                var title = new Gtk.Label (sense.pos) { xalign = 0 };
                title.add_css_class ("heading");
                senses_box.append (title);
                senses_box.append (flow);
            }
            if (synonym_count == 0) {
                senses_box.append (new Gtk.Label (_("No synonyms found")) { xalign = 0 });
                return false;
            }
            word = target;
            word_index = index;
            return true;
        }

        private void use_synonym (string synonym) {
            chosen (word, word_index, synonym);
            destroy ();
        }

        // "metropolis (generic term)" is a note on a related term; the word itself is what replaces.
        private static string strip_note (string synonym) {
            var open = synonym.index_of (" (");
            return open > 0 ? synonym.substring (0, open) : synonym;
        }
    }
}
