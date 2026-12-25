/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * The document lifecycle every Oculus Office window shares: title with an unsaved bullet, the
     * logout inhibitor, recent files, autosave and recovery, the unsaved-changes question on open and
     * close, Save / Save As (with a warning when a format loses something), PDF export, print and the
     * error dialogs. An app subclasses it and supplies the engine-specific hooks below; everything
     * else (view, toolbars, menus) stays in the app.
     *
     * Files only ever arrive from a chooser, a drop or the system, so the sandbox needs no file
     * permission.
     */
    public abstract class DocumentWindow : AppWindow {
        /** Where untitled work is kept between autosaves. */
        public Recovery recovery { get; construct; }

        /** Put the window's content in this overlay (`toast_overlay.child = …`). */
        public Adw.ToastOverlay toast_overlay { get; private set; default = new Adw.ToastOverlay (); }

        /** Display name of the document; an empty string means none is open yet. */
        public string document_name { get; protected set; default = ""; }

        /** A load is in progress. */
        public bool opening { get; protected set; default = false; }

        /** The document came from a recovery copy, so Save must ask where to keep it. */
        public bool recovered { get; protected set; default = false; }

        public uint autosave_seconds { get; set; default = 30; }

        private bool close_confirmed = false;
        private bool busy_saving = false;
        private uint autosave_source = 0;
        private int64 autosaved_generation = -1;
        private string? lossy_confirmed_path = null;
        private uint inhibit_cookie = 0;
        private string recovery_id;
        private bool closing = false;

        // --- hooks the app supplies -------------------------------------------------------------

        /** The product name, for dialogs ("Quill"). */
        public abstract string app_name { get; }
        /** Lower-case noun for what the window holds ("document"), used in sentences. */
        public abstract string document_noun { get; }
        /** The document is open in the engine. */
        public abstract bool has_document { get; }
        /** The engine reports changes since the last save. */
        public abstract bool is_dirty { get; }
        /** Changes whenever the document does; autosave skips a generation it already wrote. */
        public abstract int64 generation { get; }
        /** The document's own file, if it has one. */
        public abstract string? document_path { get; }
        public virtual bool read_only { get { return false; } }
        /** Extensions Save can write, first is the default, lower case without the dot. */
        public abstract string[] writable_extensions { owned get; }
        /** Names for the Save As filter, parallel to `writable_extensions`. */
        public abstract string[] writable_names { owned get; }
        /** Formats offered in the Save As chooser (default: every writable format). */
        public virtual string[] format_extensions { owned get { return writable_extensions; } }
        public virtual string[] format_names { owned get { return writable_names; } }
        /** Text for the logout inhibitor. */
        public abstract string unsaved_reason { get; }

        /** Commits an edit in progress and stops anything running. False cancels the action. */
        public virtual async bool prepare () { return true; }
        /** Stops long-running work (a macro) before the document is replaced or closed. */
        protected virtual async void stop_running () {}
        /** Loads a file into the window; `recovered_from` is set when it is a recovery copy. */
        protected abstract async void load_document (File file);
        /**
         * Writes to `path`; `in_place` is true when that is the document's own file (plain Save), false
         * for Save As. Null on success, otherwise the engine's error text.
         */
        protected abstract async string? engine_save (string path, bool in_place);
        /** Explains a failed save to the user; `detail` is the engine's text. */
        protected virtual string save_error_body (string detail) {
            return _("Your changes are still in the %s. Try saving under another name or in another folder.").printf (document_noun);
        }
        /** Writes a recovery copy to `path`; true when it was written. */
        protected abstract async bool engine_snapshot (string path);
        /** Writes a PDF to `path`. Null on success, otherwise the error text. */
        protected abstract async string? engine_export_pdf (string path);
        /** Prints the document (usually through `Printing`). */
        protected abstract async void engine_print () throws Error;
        /** Called when a save has put the changes on disk, to refresh the view. */
        protected virtual void saved (string path) {}
        /** The window is closing for good; store size and the like. */
        protected virtual void save_window_state () {}
        /** Shown when a format would lose something; null when it loses nothing. */
        protected virtual bool lossy_warning (string path, out string heading, out string body) {
            heading = "";
            body = "";
            return false;
        }
        /** Called after a failed open, so an app can go back to its welcome screen. */
        protected virtual void open_failed () {}
        /** Format to suggest in Save As. */
        protected virtual string preferred_extension () { return writable_extensions[0]; }
        /** Folder the choosers start in: the document's own, else Documents. */
        protected virtual File? initial_folder () {
            if (document_path != null) {
                return File.new_for_path (document_path).get_parent ();
            }
            unowned string? documents = Environment.get_user_special_dir (UserDirectory.DOCUMENTS);
            return documents != null ? File.new_for_path (documents) : null;
        }
        /** Extensions Open accepts; only these are offered under Open Recent. */
        public virtual string[] openable_extensions { owned get { return format_extensions; } }
        /** Gives the keyboard back to the document, after a dialog or a menu has had it. */
        public virtual void focus_document () {}

        // --- construction ----------------------------------------------------------------------

        private Menu? recent_section = null;
        private string recent_empty_label = "";
        private int recent_limit = 6;

        construct {
            var open_recent = new SimpleAction ("open-recent", VariantType.STRING);
            open_recent.activate.connect ((parameter) => open_file (File.new_for_uri (parameter.get_string ())));
            add_action (open_recent);
            Gtk.RecentManager.get_default ().changed.connect (fill_recent);
            map.connect (() => watch_menus (this));
            recovery_id = recovery != null ? recovery.new_id () : "";
            arm_autosave ();
            notify["autosave-seconds"].connect (arm_autosave);
        }

        // Also run when `autosave_seconds` changes, so a subclass's own value takes effect.
        private void arm_autosave () {
            if (autosave_source != 0) {
                Source.remove (autosave_source);
                autosave_source = 0;
            }
            if (autosave_seconds > 0) {
                autosave_source = Timeout.add_seconds (autosave_seconds, () => {
                    autosave.begin ();
                    return Source.CONTINUE;
                });
            }
        }

        // --- title and inhibit -----------------------------------------------------------------

        public bool has_unsaved_changes () {
            return has_document && (recovered || is_dirty);
        }

        /** The unsaved bullet; the label for assistive technology comes from `describe_unsaved`. */
        public string window_title_text () {
            return has_unsaved_changes () ? "• " + document_name : document_name;
        }

        /** Updates the window title, the inhibitor and returns whether changes are unsaved. */
        public virtual bool update_title () {
            if (document_name != "") {
                title = window_title_text ();
            }
            update_inhibit ();
            return has_unsaved_changes ();
        }

        // Asks the session, through the portal, not to end while changes are unsaved.
        private void update_inhibit () {
            var app = application;
            if (app == null) {
                return;
            }
            var unsaved = has_unsaved_changes ();
            if (unsaved && inhibit_cookie == 0) {
                inhibit_cookie = app.inhibit (this, Gtk.ApplicationInhibitFlags.LOGOUT, unsaved_reason);
            } else if (!unsaved && inhibit_cookie != 0) {
                app.uninhibit (inhibit_cookie);
                inhibit_cookie = 0;
            }
        }

        public void toast (string message) {
            toast_overlay.add_toast (new Adw.Toast (message) { use_markup = false });
        }

        // --- recent files ----------------------------------------------------------------------

        /**
         * Fills `section` with the app's recent files as `win.open-recent` items, or a disabled
         * `empty_label` item, and keeps it current.
         */
        public void refresh_recent (Menu section, string empty_label, int limit = 6) {
            recent_section = section;
            recent_empty_label = empty_label;
            recent_limit = limit;
            fill_recent ();
        }

        private void fill_recent () {
            if (recent_section == null) {
                return;
            }
            recent_section.remove_all ();
            var items = Gtk.RecentManager.get_default ().get_items ();
            items.sort ((a, b) => b.get_modified ().compare (a.get_modified ()));
            var shown = 0;
            foreach (var item in items) {
                // Choosers also record pictures and exported PDFs; only documents belong here.
                if (!item.has_application (Environment.get_application_name () ?? app_name) || !item.exists ()
                    || !(extension_of (item.get_uri ()) in openable_extensions)) {
                    continue;
                }
                var menu_item = new MenuItem (item.get_display_name (), null);
                menu_item.set_action_and_target_value ("win.open-recent", new Variant.string (item.get_uri ()));
                recent_section.append_item (menu_item);
                if (++shown >= recent_limit) {
                    break;
                }
            }
            if (shown == 0) {
                recent_section.append_item (new MenuItem (recent_empty_label, "win.none"));
            }
        }

        // When a header menu closes, the keyboard goes back to the document rather than staying on its button.
        private GenericSet<Gtk.MenuButton> watched = new GenericSet<Gtk.MenuButton> (direct_hash, direct_equal);

        private void watch_menus (Gtk.Widget widget) {
            var button = widget as Gtk.MenuButton;
            if (button != null && !watched.contains (button)) {
                watched.add (button);
                button.notify["active"].connect (() => {
                    if (!button.active) {
                        Idle.add (() => {
                            var focus = get_focus ();
                            if (is_active && (focus == null || focus == button || focus.is_ancestor (button))) {
                                focus_document ();
                            }
                            return Source.REMOVE;
                        });
                    }
                });
            }
            for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
                watch_menus (child);
            }
        }

        protected void remember (string path) {
            Gtk.RecentManager.get_default ().add_item (File.new_for_path (path).get_uri ());
        }

        // --- opening ---------------------------------------------------------------------------

        public override void open_file (File file) {
            open_checked.begin (file);
        }

        /** Opens `file`, first offering to save changes to the document being replaced. */
        protected async void open_checked (File file) {
            if (show_if_open (file) || opening || !(yield prepare ())) {
                return;
            }
            yield stop_running ();
            if (has_unsaved_changes ()) {
                var choice = yield ask_unsaved (
                    _("Save changes to “%s” before opening another %s?").printf (document_name, document_noun),
                    _("Discard"));
                if (choice == UnsavedChoice.CANCEL || (choice == UnsavedChoice.SAVE && !(yield save ()))) {
                    return;
                }
            }
            yield load_document (file);
        }

        // A second copy of an open file would overwrite the first one's changes on save: show that window instead.
        private bool show_if_open (File file) {
            foreach (var window in application.get_windows ()) {
                var other = window as DocumentWindow;
                if (other != null && other.document_path != null && file.equal (File.new_for_path (other.document_path))) {
                    other.present ();
                    return true;
                }
            }
            return false;
        }

        /** Remembers a successful load so the next autosave and Save behave. */
        protected void loaded (string name, bool from_recovery = false) {
            document_name = name;
            recovered = from_recovery;
            autosaved_generation = -1;
            lossy_confirmed_path = null;
            if (!from_recovery && recovery != null) {
                recovery.discard (recovery_id);
            }
            update_title ();
        }

        // --- recovery --------------------------------------------------------------------------

        private async void autosave () {
            if (recovery == null || !has_unsaved_changes () || busy_saving || opening
                || generation == autosaved_generation) {
                return;
            }
            var current = generation;
            if (yield engine_snapshot (recovery.document_path (recovery_id, snapshot_kind))) {
                autosaved_generation = current;
                recovery.write_info (recovery_id, document_name);
            } else {
                debug ("Autosave failed");
            }
        }

        /** Passed to `Recovery.document_path`; apps with several snapshot formats override it. */
        protected virtual int snapshot_kind { get { return 0; } }

        /** Opens a copy left behind by a session that did not finish; Save asks where to keep it. */
        public virtual void recover (Recovery.Entry entry) {
            recovery_id = entry.id;
            recover_entry.begin (entry);
        }

        private async void recover_entry (Recovery.Entry entry) {
            yield load_document (File.new_for_path (entry.path));
            recovered = has_document;
            update_title ();
        }

        /** A window that could take a recovered document without losing anything. */
        public virtual bool can_take_recovery () {
            return is_blank;
        }

        /** Creates another window of the same kind to hold a further recovered document. */
        protected abstract DocumentWindow new_window ();

        public override void offer_recovery () {
            if (recovery == null) {
                return;
            }
            var entries = recovery.pending ();
            if (entries.length == 0) {
                return;
            }
            var names = new StringBuilder ();
            foreach (var entry in entries) {
                names.append ("• ").append (entry.name).append ("\n");
            }
            var dialog = new AlertDialog (_("Recover Unsaved Documents?"),
                _("%s closed before these documents were saved:\n\n%s").printf (app_name, names.str.strip ()));
            dialog.add_response ("discard", _("Discard"));
            dialog.add_response ("later", _("Ask Later"));
            dialog.add_response ("recover", _("Recover"));
            dialog.set_response_appearance ("discard", Appearance.DESTRUCTIVE);
            dialog.set_response_appearance ("recover", Appearance.SUGGESTED);
            dialog.default_response = "recover";
            dialog.close_response = "later";
            dialog.response.connect ((response) => {
                var first = true;
                foreach (var entry in entries) {
                    if (response == "discard") {
                        recovery.discard (entry.id);
                    } else if (response == "recover") {
                        if (first && can_take_recovery ()) {
                            recover (entry);
                        } else {
                            var window = new_window ();
                            window.recover (entry);
                            window.present ();
                        }
                        first = false;
                    }
                }
            });
            dialog.present (this);
        }

        // --- closing ---------------------------------------------------------------------------

        public enum UnsavedChoice {
            CANCEL,
            DISCARD,
            SAVE
        }

        /** Closes without asking about unsaved changes (tests, and after the user chose to). */
        public void force_close () {
            close_confirmed = true;
            close ();
        }

        public override bool close_request () {
            if (!close_confirmed) {
                if (!closing) {
                    closing = true;
                    prepare_and_close.begin ((obj, res) => {
                        prepare_and_close.end (res);
                        closing = false;
                    });
                }
                return true;
            }
            if (autosave_source != 0) {
                Source.remove (autosave_source);
                autosave_source = 0;
            }
            if (inhibit_cookie != 0) {
                application.uninhibit (inhibit_cookie);
                inhibit_cookie = 0;
            }
            if (recovery != null) {
                recovery.discard (recovery_id);
            }
            save_window_state ();
            return base.close_request ();
        }

        // Finishes any edit, then asks about unsaved changes, then closes for real.
        private async void prepare_and_close () {
            yield stop_running ();
            if (!(yield prepare ())) {
                return;
            }
            if (has_unsaved_changes ()) {
                var choice = yield ask_unsaved (
                    _("Save changes to “%s” before closing?").printf (document_name), _("Close Without Saving"));
                if (choice == UnsavedChoice.CANCEL || (choice == UnsavedChoice.SAVE && !(yield save ()))) {
                    return;
                }
            }
            close_confirmed = true;
            // Closing from inside the close-request signal would re-enter it.
            Idle.add (() => {
                close ();
                return Source.REMOVE;
            });
        }

        public async UnsavedChoice ask_unsaved (string primary, string discard) {
            var dialog = new AlertDialog (primary, _("If you don’t save, your changes will be permanently lost."));
            dialog.add_response ("cancel", _("Cancel"));
            dialog.add_response ("discard", discard);
            dialog.add_response ("save", _("Save"));
            dialog.set_response_appearance ("discard", Appearance.DESTRUCTIVE);
            dialog.set_response_appearance ("save", Appearance.SUGGESTED);
            dialog.default_response = "save";
            dialog.close_response = "cancel";
            var answer = yield dialog.choose (this);
            return answer == "save" ? UnsavedChoice.SAVE : answer == "discard" ? UnsavedChoice.DISCARD : UnsavedChoice.CANCEL;
        }

        // --- saving ----------------------------------------------------------------------------

        public static string extension_of (string path) {
            var dot = path.last_index_of_char ('.');
            return dot >= 0 ? path.substring (dot + 1).down () : "";
        }

        public bool is_writable_path (string path) {
            return extension_of (path) in writable_extensions;
        }

        /** Saves the document. Returns true if its changes are now on disk. */
        public async bool save () {
            if (!has_document || busy_saving || !(yield prepare ())) {
                return false;
            }
            var path = document_path;
            if (recovered || read_only || path == null || !is_writable_path (path)) {
                return yield save_as ();
            }
            return yield save_to (path, true);
        }

        public async bool save_as () {
            if (!has_document || busy_saving || !(yield prepare ())) {
                return false;
            }
            var path = yield choose_save_path (_("Save As"), suggested_name (preferred_extension ()));
            return path != null && yield save_to (path);
        }

        // Some formats cannot hold everything; make sure that is what was meant.
        public async bool confirm_lossy (string path) {
            string heading, body;
            if (!lossy_warning (path, out heading, out body) || lossy_confirmed_path == path) {
                return true;
            }
            var dialog = new AlertDialog (heading, body) { icon_name = "dialog-warning" };
            dialog.add_response ("cancel", _("Cancel"));
            dialog.add_response ("save", _("Save Anyway"));
            dialog.default_response = "cancel";
            dialog.close_response = "cancel";
            if ((yield dialog.choose (this)) != "save") {
                return false;
            }
            lossy_confirmed_path = path;
            return true;
        }

        public async bool save_to (string path, bool in_place = false) {
            if (!(yield confirm_lossy (path))) {
                return false;
            }
            busy_saving = true;
            var error = yield engine_save (path, in_place);
            busy_saving = false;
            if (error != null) {
                show_save_error (Path.get_basename (path), error);
                return false;
            }
            document_name = Path.get_basename (path);
            recovered = false;
            autosaved_generation = -1;
            if (recovery != null) {
                recovery.discard (recovery_id);
            }
            remember (path);
            saved (path);
            update_title ();
            return true;
        }

        /** The engine wrote the document to its own file without going through `save_to`. */
        public virtual void note_saved () {
            autosaved_generation = -1;
            if (recovery != null) {
                recovery.discard (recovery_id);
            }
            if (document_path != null) {
                remember (document_path);
            }
            update_title ();
        }

        // --- printing and export ---------------------------------------------------------------

        public async void print_document () {
            if (!(yield prepare ())) {
                return;
            }
            try {
                yield engine_print ();
            } catch (Error e) {
                toast (_("Couldn’t print “%s”").printf (document_name));
                message ("Print failed: %s", e.message);
            }
        }

        public async void export_pdf () {
            if (!(yield prepare ())) {
                return;
            }
            var path = yield choose_pdf_path ();
            if (path != null) {
                yield export_pdf_to (path);
            }
        }

        public async bool export_pdf_to (string path) {
            var error = yield engine_export_pdf (path);
            if (error != null) {
                toast (_("Couldn’t export “%s”").printf (Path.get_basename (path)));
                message ("Export failed: %s", error);
                return false;
            }
            var exported = new Adw.Toast (_("Exported “%s”").printf (Path.get_basename (path))) {
                use_markup = false,
                button_label = _("Show in Files")
            };
            exported.button_clicked.connect (() => show_in_files.begin (path));
            toast_overlay.add_toast (exported);
            return true;
        }

        private async void show_in_files (string path) {
            try {
                yield new Gtk.FileLauncher (File.new_for_path (path)).open_containing_folder (this, null);
            } catch (Error e) {
                toast (_("Couldn’t show “%s” in Files").printf (Path.get_basename (path)));
                message ("Show in Files failed: %s", e.message);
            }
        }

        // --- file choosers ---------------------------------------------------------------------

        public string suggested_name (string extension) {
            var name = document_name != "" ? document_name : _("Untitled");
            var dot = name.last_index_of_char ('.');
            return "%s.%s".printf (dot > 0 ? name.substring (0, dot) : name, extension);
        }

        /**
         * A Save As chooser. Choosing another format changes the extension; with no usable extension typed
         * the chosen format's is added.
         */
        protected async string? choose_save_path (string title, string initial_name) {
            var chooser = new Gtk.FileChooserNative (title, this, Gtk.FileChooserAction.SAVE, null, null) {
                modal = true
            };
            var names = format_names;
            var extensions = format_extensions;
            var filters = new Gtk.FileFilter[extensions.length];
            var initial = extension_of (initial_name);
            var chosen = 0;
            for (int i = 0; i < extensions.length; i++) {
                filters[i] = new Gtk.FileFilter () { name = names[i] };
                filters[i].add_suffix (extensions[i]);
                chooser.add_filter (filters[i]);
                if (extensions[i] == initial) {
                    chosen = i;
                }
            }
            if (extensions.length > 0) {
                chooser.filter = filters[chosen];
            }
            chooser.set_current_name (initial_name);
            try {
                var folder = initial_folder ();
                if (folder != null) {
                    chooser.set_current_folder (folder);
                }
            } catch (Error e) {
                debug ("Save folder: %s", e.message);
            }
            string? path = null;
            chooser.response.connect ((response) => {
                if (response == Gtk.ResponseType.ACCEPT) {
                    path = chooser.get_file ().get_path ();
                    var selected = chosen;
                    for (int i = 0; i < filters.length; i++) {
                        if (chooser.filter == filters[i]) {
                            selected = i;
                        }
                    }
                    if (path != null) {
                        path = save_path_for (path, extensions, selected, selected != chosen);
                    }
                }
                choose_save_path.callback ();
            });
            chooser.show ();
            yield;
            chooser.destroy ();
            focus_document ();
            return path;
        }

        private string save_path_for (string chosen_path, string[] extensions, int selected, bool format_changed) {
            var path = chosen_path;
            var typed = extension_of (path);
            // "name.docx.docx" is the name typed in front of the suggested extension.
            while (typed != "" && path.down ().has_suffix (".%s.%s".printf (typed, typed))) {
                path = path.substring (0, path.length - typed.length - 1);
            }
            if (selected < extensions.length && (format_changed || !(typed in writable_extensions))) {
                if (typed in extensions) {
                    path = path.substring (0, path.length - typed.length - 1);
                }
                path += "." + extensions[selected];
            }
            if (path != chosen_path) {
                toast (_("Saving as “%s”").printf (Path.get_basename (path)));
            }
            return path;
        }

        protected async string? choose_pdf_path () {
            var dialog = new Gtk.FileDialog () {
                title = _("Export as PDF"),
                initial_name = suggested_name ("pdf")
            };
            var filter = new Gtk.FileFilter () { name = _("PDF Document (.pdf)") };
            filter.add_suffix ("pdf");
            var filters = new ListStore (typeof (Gtk.FileFilter));
            filters.append (filter);
            dialog.filters = filters;
            dialog.initial_folder = initial_folder ();
            return yield run_save_dialog (dialog, { "pdf" }, "pdf");
        }

        private async string? run_save_dialog (Gtk.FileDialog dialog, string[] accepted, string fallback) {
            try {
                var file = yield dialog.save (this, null);
                var path = file.get_path ();
                if (path == null) {
                    return null;
                }
                if (!(extension_of (path) in accepted)) {
                    path += "." + fallback;
                    toast (_("Saving as “%s”").printf (Path.get_basename (path)));
                }
                return path;
            } catch (Error e) {
                if (!(e is Gtk.DialogError.DISMISSED)) {
                    warning ("File dialog: %s", e.message);
                }
                return null;
            }
        }

        /** An Open chooser with a first filter for `names` and an "All Files" one. */
        protected async File? choose_open_file (string title, string filter_name, string[] extensions) {
            var filter = new Gtk.FileFilter () { name = filter_name };
            foreach (var extension in extensions) {
                filter.add_suffix (extension);
            }
            var all = new Gtk.FileFilter () { name = _("All Files") };
            all.add_pattern ("*");
            var filters = new ListStore (typeof (Gtk.FileFilter));
            filters.append (filter);
            filters.append (all);
            var dialog = new Gtk.FileDialog () { title = title, filters = filters, default_filter = filter };
            try {
                return yield dialog.open (this, null);
            } catch (Error e) {
                if (!(e is Gtk.DialogError.DISMISSED)) {
                    warning ("Open failed: %s", e.message);
                }
                return null;
            }
        }

        // --- error dialogs ---------------------------------------------------------------------

        public void show_save_error (string name, string detail) {
            var dialog = new Granite.MessageDialog.with_image_from_icon_name (
                _("Couldn’t save “%s”").printf (name),
                save_error_body (detail),
                "dialog-error", Gtk.ButtonsType.NONE
            ) {
                transient_for = this,
                modal = true
            };
            dialog.show_error_details (detail);
            dialog.add_button (_("Close"), Gtk.ResponseType.CLOSE);
            dialog.add_button (_("Save As…"), Gtk.ResponseType.ACCEPT).add_css_class (Granite.CssClass.SUGGESTED);
            dialog.response.connect ((response) => {
                dialog.destroy ();
                if (response == Gtk.ResponseType.ACCEPT) {
                    save_as.begin ();
                }
            });
            dialog.present ();
            message ("Save failed: %s", detail);
        }

        public void show_open_error (string name, string detail) {
            open_failed ();
            var dialog = new Granite.MessageDialog.with_image_from_icon_name (
                _("Couldn’t open “%s”").printf (name),
                _("The file may be damaged, or in a format %s can’t read.").printf (app_name),
                "dialog-error", Gtk.ButtonsType.CLOSE
            ) {
                transient_for = this,
                modal = true
            };
            dialog.show_error_details (detail);
            dialog.response.connect (() => dialog.destroy ());
            dialog.present ();
            message ("Open failed: %s", detail);
        }

        public void show_unreachable_error (string name) {
            var dialog = new Granite.MessageDialog.with_image_from_icon_name (
                _("Couldn’t open “%s”").printf (name),
                _("Dropping this file didn’t give %s permission to read it. Use Open instead.").printf (app_name),
                "dialog-error", Gtk.ButtonsType.CLOSE
            ) {
                transient_for = this,
                modal = true
            };
            dialog.response.connect (() => dialog.destroy ());
            dialog.present ();
        }

        // --- shared dialog shells ---------------------------------------------------------------

        /** Shows `form` (built with `Form.section` and `Form.shortcut`) as the Keyboard Shortcuts panel. */
        protected void show_shortcuts_panel (Form form) {
            var scroll = new Gtk.ScrolledWindow () {
                child = form,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                propagate_natural_height = true,
                max_content_height = 520,
                min_content_width = 420
            };
            new Panel (GLib.dgettext (null, N_ ("Keyboard Shortcuts")), scroll).show_over (this);
        }

        /**
         * Shows the About dialog. `credits` pairs a section title with entries like "GridCraft https://…", so each
         * app names the engine it builds on.
         */
        protected void show_about_dialog (string icon_name, string version, string comments,
                                          string? credit_title = null, string[]? credits = null) {
            var dialog = new Gtk.AboutDialog () {
                transient_for = this,
                modal = true,
                program_name = app_name,
                logo_icon_name = icon_name,
                version = version,
                comments = comments,
                website = "https://oculusdesktop.com/",
                copyright = "© 2026 Oculus Desktop Project",
                license_type = Gtk.License.GPL_3_0,
                authors = { "Oculus Desktop Project" },
                translator_credits = GLib.dgettext (null, N_ ("translator-credits"))
            };
            if (credit_title != null && credits != null) {
                dialog.add_credit_section (credit_title, credits);
            }
            dialog.present ();
        }
    }
}
