/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * What `OculusCraft.Application` needs from an app's main window. One document per window: a window
     * still on its welcome screen is "blank" and is reused for the next New or Open.
     */
    public abstract class AppWindow : Gtk.ApplicationWindow {
        construct {
            // The header bar of the app's own windows carries the brand colour (see `Marble.Brand`).
            if (Style.current_brand != null) {
                Style.current_brand.apply (this);
            }
        }

        /** True while the window shows its welcome screen and nothing is loading. */
        public abstract bool is_blank { get; }
        /** Starts an empty untitled document in this window. */
        public abstract void start_blank ();
        /** Opens a file in this window (asking about unsaved changes first). */
        public abstract void open_file (File file);
        /** Offers back documents left by a session that did not finish. */
        public abstract void offer_recovery ();
    }
}
