/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Shared by the display tests: private folders, finding and answering dialogs, and reading what a widget paints.

delegate bool Condition ();

void wait_until (Condition condition) {
    var timer = new Timer ();
    while (!condition ()) {
        assert_cmpint ((int) timer.elapsed (), CompareOperator.LT, 20);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
    }
}

void set_up_nothing (void* fixture) {
}

// A case that stopped half way must not leave its windows to the next one
void close_windows (void* fixture) {
    foreach (unowned var widget in Gtk.Window.list_toplevels ()) {
        ((Gtk.Window) widget).destroy ();
    }
    settle (0);
}

/* A bus of the test's own, up before GTK first connects to one (which unsets DISPLAY, so keep it). Null when there
   is no dbus-daemon to run it. */
TestDBus? private_bus () {
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return null;
    }
    var bus = new TestDBus (TestDBusFlags.NONE);
    var display = Environment.get_variable ("DISPLAY");
    bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }
    return bus;
}

// Lets queued idles and redraws run.
void settle (uint ms = 100) {
    var timer = new Timer ();
    wait_until (() => timer.elapsed () * 1000 >= ms);
}

/* Call first in main: every file the toolkit writes goes under a folder of the test's own, and GTK draws its own
   file, colour and print dialogs rather than asking the desktop's portal. */
string private_folders () {
    try {
        var root = DirUtils.make_tmp ("craft-test-XXXXXX");
        string[] names = { "HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "Documents" };
        foreach (var name in names) {
            DirUtils.create_with_parents (Path.build_filename (root, name), 0700);
            if (name != "Documents") {
                Environment.set_variable (name, Path.build_filename (root, name), true);
            }
        }
        FileUtils.set_contents (Path.build_filename (root, "XDG_CONFIG_HOME", "user-dirs.dirs"),
                                "XDG_DOCUMENTS_DIR=\"%s\"\n".printf (Path.build_filename (root, "Documents")));
        Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
        Environment.set_variable ("GDK_DEBUG", "no-portals", true);
        Environment.set_variable ("NO_AT_BRIDGE", "1", true);
        Environment.set_variable ("GTK_A11Y", "none", true);
        Environment.set_variable ("GSK_RENDERER", "cairo", true);
        return root;
    } catch (Error e) {
        error ("%s", e.message);
    }
}

void collect (Gtk.Widget root, Type type, GenericArray<Gtk.Widget> into) {
    if (root.get_type ().is_a (type)) {
        into.add (root);
    }
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        collect (child, type, into);
    }
}

GenericArray<Gtk.Widget> all (Gtk.Widget root, Type type) {
    var found = new GenericArray<Gtk.Widget> ();
    collect (root, type, found);
    return found;
}

Gtk.Widget first (Gtk.Widget root, Type type) {
    var found = all (root, type);
    assert_cmpint ((int) found.length, CompareOperator.GT, 0);
    return found[0];
}

bool says (Gtk.Widget root, string text) {
    var labels = all (root, typeof (Gtk.Label));
    for (int i = 0; i < labels.length; i++) {
        if (((Gtk.Label) labels[i]).label == text) {
            return true;
        }
    }
    return false;
}

Gtk.Button button (Gtk.Widget root, string label) {
    var buttons = all (root, typeof (Gtk.Button));
    for (int i = 0; i < buttons.length; i++) {
        var candidate = (Gtk.Button) buttons[i];
        if (candidate.label == label || candidate.tooltip_text == label) {
            return candidate;
        }
    }
    error ("no button %s", label);
}

// The visible top-level window of `type`, if there is one.
Gtk.Window? shown (Type type) {
    var windows = Gtk.Window.list_toplevels ();
    foreach (unowned var widget in windows) {
        if (widget.get_type ().is_a (type) && widget.visible) {
            return (Gtk.Window) widget;
        }
    }
    return null;
}

Gtk.Window await_window (Type type) {
    wait_until (() => shown (type) != null);
    return shown (type);
}

// Waits for the next dialog of `type`, answers it and waits for it to go.
void answer (Type type, int response) {
    var dialog = (Gtk.Dialog) await_window (type);
    dialog.response (response);
    wait_until (() => !dialog.visible);
}

bool press (Gtk.Widget widget, uint keyval, Gdk.ModifierType state = 0) {
    var controllers = widget.observe_controllers ();
    var handled = false;
    for (uint i = 0; i < controllers.get_n_items (); i++) {
        var keys = controllers.get_item (i) as Gtk.EventControllerKey;
        if (keys != null) {
            handled = keys.key_pressed (keyval, 0, state) || handled;
        }
    }
    return handled;
}

// What the widget paints, as premultiplied BGRA rows.
uint8[] paint (Gtk.Widget widget, out int width, out int height) {
    wait_until (() => widget.get_width () > 0 && widget.get_height () > 0);
    settle ();
    width = widget.get_width ();
    height = widget.get_height ();
    var snapshot = new Gtk.Snapshot ();
    new Gtk.WidgetPaintable (widget).snapshot (snapshot, width, height);
    var node = snapshot.free_to_node ();
    var pixels = new uint8[width * height * 4];
    if (node != null) {
        var texture = widget.get_native ().get_renderer ().render_texture (node, { { 0, 0 }, { width, height } });
        texture.download (pixels, width * 4);
    }
    return pixels;
}

// How many painted pixels are within a little of `colour` ("#rrggbb").
int painted (Gtk.Widget widget, string colour) {
    var want = Gdk.RGBA ();
    assert_true (want.parse (colour));
    int width, height;
    var pixels = paint (widget, out width, out height);
    var count = 0;
    for (int i = 0; i < width * height * 4; i += 4) {
        if (pixels[i + 3] > 250
            && ((int) pixels[i + 2] - (int) (want.red * 255)).abs () < 12
            && ((int) pixels[i + 1] - (int) (want.green * 255)).abs () < 12
            && ((int) pixels[i] - (int) (want.blue * 255)).abs () < 12) {
            count++;
        }
    }
    return count;
}
