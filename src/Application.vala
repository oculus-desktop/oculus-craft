/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * The skeleton both apps share: `--new-document`, the quit and new-document actions, choosing a window
     * for a request from outside, offering recovery once the first window is placed, and opening several
     * files (the first in the front window, each other in a window of its own).
     *
     * An app subclasses it, makes its windows in `create_window`, and does its own start-up (CSS, accelerators,
     * settings, text domain) in `configure`.
     */
    public abstract class Application : Gtk.Application {
        private bool new_document_requested = false;
        private bool recovery_offered = false;

        /** `new_document_help` is the `--new-document` entry in `--help` ("Start a new document"). */
        protected Application (string application_id, string new_document_help) {
            Object (application_id: application_id, flags: ApplicationFlags.HANDLES_OPEN);
            add_main_option ("new-document", 'n', OptionFlags.NONE, OptionArg.NONE, new_document_help, null);
        }

        /** A new main window; the base class shows it. */
        protected abstract AppWindow create_window ();

        /** App-specific start-up, once the display exists: styles, accelerators, settings. */
        protected virtual void configure () {
        }

        /** Tooltip markup with the accelerators bound to `action`, e.g. "Save  Ctrl+S". */
        public static string accel_tooltip (string action, string label) {
            var app = GLib.Application.get_default () as Gtk.Application;
            var accels = app != null ? app.get_accels_for_action (action) : new string[0];
            return Granite.markup_accel_tooltip (accels, label);
        }

        protected override int handle_local_options (VariantDict options) {
            if (!options.contains ("new-document")) {
                return -1;
            }
            try {
                register (null);
            } catch (Error e) {
                warning ("register: %s", e.message);
                return -1;
            }
            if (is_remote) {
                // Already running: ask that instance to make the document, then leave.
                activate_action ("new-document", null);
                return 0;
            }
            // First instance: carry on starting up, and make the document when activated.
            new_document_requested = true;
            return -1;
        }

        protected override void startup () {
            base.startup ();
            Granite.init ();
            Adw.init ();

            var quit_action = new SimpleAction ("quit", null);
            // Close the windows rather than quitting outright, so each can ask about unsaved changes.
            quit_action.activate.connect (() => {
                foreach (var window in get_windows ()) {
                    window.close ();
                }
            });
            add_action (quit_action);

            var new_document = new SimpleAction ("new-document", null);
            new_document.activate.connect (() => {
                var win = find_window ();
                if (win == null) {
                    win = create_window ();
                    win.start_blank ();
                } else {
                    win.activate_action ("new", null);
                }
                win.present ();
            });
            add_action (new_document);

            configure ();
        }

        /**
         * The window a request from outside (a launcher, a second instance) should use. A window that is not
         * focused is not `active_window`, so look through all of them: prefer the active one, then one still on
         * its welcome screen, then any. Without this a launch from the dock opened a second window next to the
         * welcome screen.
         */
        protected AppWindow? find_window () {
            var active = active_window as AppWindow;
            if (active != null) {
                return active;
            }
            AppWindow? any = null;
            foreach (var window in get_windows ()) {
                var candidate = window as AppWindow;
                if (candidate == null) {
                    continue;
                }
                if (candidate.is_blank) {
                    return candidate;
                }
                any = any ?? candidate;
            }
            return any;
        }

        protected override void activate () {
            var win = find_window ();
            if (win == null) {
                win = create_window ();
                if (new_document_requested) {
                    win.start_blank ();
                }
            } else if (new_document_requested) {
                win.activate_action ("new", null);
            }
            new_document_requested = false;
            win.present ();
            if (!recovery_offered) {
                recovery_offered = true;
                offer_recovery_once_placed (win);
            }
        }

        // A dialog shown before the compositor has placed its window lands in the corner of the screen,
        // partly off it, so wait until the window has focus.
        private void offer_recovery_once_placed (AppWindow win) {
            if (win.is_active) {
                win.offer_recovery ();
                return;
            }
            ulong handler = 0;
            handler = win.notify["is-active"].connect (() => {
                if (win.is_active) {
                    win.disconnect (handler);
                    win.offer_recovery ();
                }
            });
        }

        protected override void open (File[] files, string hint) {
            activate ();
            var win = find_window ();
            for (int i = 0; i < files.length; i++) {
                // The first uses the window in front; the rest get windows of their own.
                if (i > 0) {
                    win = create_window ();
                    win.present ();
                }
                win.open_file (files[i]);
            }
        }
    }
}
