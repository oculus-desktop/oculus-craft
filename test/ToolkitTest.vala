/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Crash recovery files, the engine's worker thread, and the find bar and zoom group driven as an app drives them.
using OculusCraft;

delegate bool Condition ();

void wait_until (Condition condition) {
    var timer = new Timer ();
    while (!condition ()) {
        assert_cmpint ((int) timer.elapsed (), CompareOperator.LT, 10);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (2000);
        }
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

void test_recovery () {
    var recovery = new Recovery ("craft-test", "Untitled", { "xlsx", "xlsm" });
    assert_true (recovery.folder ().has_prefix (Environment.get_user_data_dir ()));
    var id = recovery.new_id ();
    assert_cmpstr (id, CompareOperator.NE, recovery.new_id ());
    assert_cmpint ((int) recovery.pending ().length, CompareOperator.EQ, 0);
    try {
        FileUtils.set_contents (recovery.document_path (id), "plain");
        recovery.write_info (id, "Budget \"2026\"");
        var found = recovery.pending ();
        assert_cmpint ((int) found.length, CompareOperator.EQ, 1);
        assert_cmpstr (found[0].id, CompareOperator.EQ, id);
        assert_cmpstr (found[0].name, CompareOperator.EQ, "Budget \"2026\"");
        assert_true (found[0].path.has_suffix (".xlsx"));

        // The later kind wins when both copies are there
        FileUtils.set_contents (recovery.document_path (id, 1), "macros");
        assert_true (recovery.pending ()[0].path.has_suffix (".xlsm"));

        // A description that cannot be read still offers the document, under the default name
        FileUtils.set_contents (Path.build_filename (recovery.folder (), id + ".json"), "{broken");
        assert_cmpstr (recovery.pending ()[0].name, CompareOperator.EQ, "Untitled");

        recovery.discard (id);
        assert_cmpint ((int) recovery.pending ().length, CompareOperator.EQ, 0);
        assert_false (FileUtils.test (recovery.document_path (id, 1), FileTest.EXISTS));

        // A description with no document left is cleared away
        recovery.write_info ("orphan", "Gone");
        assert_cmpint ((int) recovery.pending ().length, CompareOperator.EQ, 0);
        assert_false (FileUtils.test (Path.build_filename (recovery.folder (), "orphan.json"), FileTest.EXISTS));
    } catch (Error e) {
        error ("%s", e.message);
    }
}

class Handle : Object {
    public Thread<void*> made_on = Thread.self<void*> ();
    public StringBuilder log = new StringBuilder ();
}

class Session : EngineSession {
    public Session () {
        // Not a lambda: one here would take a reference on the session before there is one
        base ("test-engine", make_handle);
    }

    private static Object make_handle () {
        return new Handle ();
    }

    public async string add (string word, uint delay_us) {
        string so_far = "";
        yield run_on_worker ((handle) => {
            var engine = (Handle) handle;
            // Always the thread that made the handle, never the caller's
            assert_true (engine.made_on == Thread.self<void*> ());
            Thread.usleep (delay_us);
            engine.log.append (word);
            so_far = engine.log.str;
        });
        return so_far;
    }

    public void stop () {
        worker.stop ();
    }
}

void test_engine_session () {
    var session = new Session ();
    var main_thread = Thread.self<void*> ();
    var results = new GenericArray<string> ();
    session.add.begin ("a", 20000, (obj, res) => {
        assert_true (Thread.self<void*> () == main_thread);
        results.add (session.add.end (res));
    });
    session.add.begin ("b", 0, (obj, res) => results.add (session.add.end (res)));
    wait_until (() => results.length == 2);
    // Jobs run in the order they were queued, however long each takes
    assert_cmpstr (results[0], CompareOperator.EQ, "a");
    assert_cmpstr (results[1], CompareOperator.EQ, "ab");
    session.stop ();
    session.stop ();

    assert_null (EngineSession.parse (null));
    assert_cmpint ((int) EngineSession.parse ("{\"n\": 3}").get_object ().get_int_member ("n"), CompareOperator.EQ, 3);
    Test.expect_message (null, LogLevelFlags.LEVEL_WARNING, "*Engine reply:*");
    assert_null (EngineSession.parse ("{nope"));
    Test.assert_expected_messages ();
}

class Finder : Object, FindProvider {
    public string find_label { owned get { return "Find in Sheet"; } }
    public bool has_options { get { return true; } }
    public bool has_previous { get { return true; } }
    public bool find_as_you_type { get { return false; } }
    public GenericArray<string> calls = new GenericArray<string> ();
    public int focused = 0;

    public async string? find_match (string text, FindOptions options, bool forward) {
        calls.add ("find %s %s %s %s".printf (text, options.match_case.to_string (), options.whole_word.to_string (),
                                             forward.to_string ()));
        return text == "missing" ? null : "2 matches";
    }

    public async string? replace_match (string text, string with, FindOptions options, bool all) {
        calls.add ("replace %s %s %s".printf (text, with, all.to_string ()));
        return "1 replaced";
    }

    public void focus_content () {
        focused++;
    }
}

Gtk.Button button (Gtk.Widget root, string label) {
    var buttons = all (root, typeof (Gtk.Button));
    foreach (unowned var widget in buttons.data) {
        if (((Gtk.Button) widget).label == label) {
            return (Gtk.Button) widget;
        }
    }
    error ("no button %s", label);
}

bool says (Gtk.Widget root, string text) {
    var labels = all (root, typeof (Gtk.Label));
    foreach (unowned var label in labels.data) {
        if (((Gtk.Label) label).label == text) {
            return true;
        }
    }
    return false;
}

void test_find_bar () {
    var finder = new Finder ();
    var bar = new FindBar (finder);
    var window = new Gtk.Window () { child = bar };
    window.present ();
    assert_false (bar.hide_bar ());

    // With nothing to look for, "next" opens the bar instead
    bar.find_next ();
    var search_bars = all (bar, typeof (Gtk.SearchBar));
    var search_bar = (Gtk.SearchBar) search_bars[0];
    assert_true (search_bar.search_mode_enabled);
    assert_cmpint ((int) finder.calls.length, CompareOperator.EQ, 0);

    bar.text = "cat";
    bar.find_next (false);
    wait_until (() => finder.calls.length == 1);
    assert_cmpstr (finder.calls[0], CompareOperator.EQ, "find cat false false false");
    wait_until (() => says (bar, "2 matches"));

    button (bar, "Aa").activate ();
    var toggles = all (bar, typeof (Gtk.ToggleButton));
    var match_case = (Gtk.ToggleButton) toggles[0];
    match_case.active = true;
    wait_until (() => finder.calls.length >= 2);
    assert_cmpstr (finder.calls[finder.calls.length - 1], CompareOperator.EQ, "find cat true false true");

    bar.text = "missing";
    bar.find_next ();
    wait_until (() => !says (bar, "2 matches"));

    bar.show_bar (true);
    var entries = all (bar, typeof (Gtk.Entry));
    var replacement = (Gtk.Entry) entries[0];
    bar.text = "cat";
    replacement.text = "dog";
    finder.calls.remove_range (0, finder.calls.length);
    button (bar, "Replace All").clicked ();
    wait_until (() => finder.calls.length == 1);
    assert_cmpstr (finder.calls[0], CompareOperator.EQ, "replace cat dog true");
    wait_until (() => says (bar, "1 replaced"));
    button (bar, "Replace").clicked ();
    wait_until (() => finder.calls.length == 2);
    assert_cmpstr (finder.calls[1], CompareOperator.EQ, "replace cat dog false");

    // Closing clears the count and hands the keyboard back
    var focused = finder.focused;
    assert_true (bar.hide_bar ());
    assert_cmpint (finder.focused, CompareOperator.EQ, focused + 1);
    assert_false (says (bar, "1 replaced"));
    window.destroy ();
}

class View : Object, Zoomable {
    public int level = 0;
    public void zoom_in () {
        level++;
    }
    public void zoom_out () {
        level--;
    }
    public void zoom_reset () {
        level = 0;
    }
}

void test_status_and_zoom () {
    var message = StatusBar.message_label ();
    var status = new StatusBar (message);
    assert_true (status.get_first_child () == message);
    assert_true (message.hexpand);
    var extra = new Gtk.Label ("extra");
    status.add_extra (extra);
    assert_true (message.get_next_sibling () == extra);
    assert_true (extra.get_next_sibling () == status.zoom);
    var other = new Gtk.Label ("tabs");
    status.set_start (other);
    assert_true (status.get_first_child () == other);
    assert_null (message.get_parent ());

    status.zoom.percent = 150;
    assert_cmpint ((int) status.zoom.percent, CompareOperator.EQ, 150);
    assert_true (says (status.zoom, "150%"));

    var view = new View ();
    var actions = new SimpleActionGroup ();
    ZoomControl.add_actions (actions, view);
    actions.activate_action ("zoom-in", null);
    actions.activate_action ("zoom-in", null);
    actions.activate_action ("zoom-out", null);
    assert_cmpint ((int) view.level, CompareOperator.EQ, 1);
    actions.activate_action ("zoom-fit-width", null); // a view without the idea ignores it
    assert_cmpint ((int) view.level, CompareOperator.EQ, 1);
    actions.activate_action ("zoom-reset", null);
    assert_cmpint ((int) view.level, CompareOperator.EQ, 0);
}

void bounds (Gsk.Path path, float x, float y, float width, float height) {
    Graphene.Rect rect;
    assert_true (path.get_bounds (out rect));
    assert_cmpfloat_with_epsilon (rect.origin.x, x, 0.5);
    assert_cmpfloat_with_epsilon (rect.origin.y, y, 0.5);
    assert_cmpfloat_with_epsilon (rect.size.width, width, 0.5);
    assert_cmpfloat_with_epsilon (rect.size.height, height, 0.5);
}

void test_paths () {
    bounds (Paths.polyline ({ 1, 2, 11, 2, 11, 22 }, true), 1, 2, 10, 20);
    bounds (Paths.rectangle (5, 6, 7, 8), 5, 6, 7, 8);
    bounds (Paths.circle (10, 10, 5), 5, 5, 10, 10);
    // Angles run clockwise from 12 o'clock: a quarter turn is the top right quadrant
    bounds (Paths.wedge (50, 50, 20, 0, 0, Math.PI / 2), 50, 30, 20, 20);
    // A ring segment stops short of the centre
    bounds (Paths.wedge (50, 50, 20, 10, 0, Math.PI / 2), 50, 30, 20, 20);
    assert_cmpint ((int) Paths.wedge (50, 50, 20, 10, 0, Math.PI / 2).to_string ().index_of ("L 50 50"), CompareOperator.LT, 0);
}

void set_up_nothing (void* fixture) {
}

// A case that stopped half way must not leave its windows to the next one
void close_windows (void* fixture) {
    if (Gdk.Display.get_default () == null) {
        return;
    }
    foreach (unowned var widget in Gtk.Window.list_toplevels ()) {
        ((Gtk.Window) widget).destroy ();
    }
}

int main (string[] args) {
    // Recovery files go under a folder of the test's own
    try {
        Environment.set_variable ("XDG_DATA_HOME", DirUtils.make_tmp ("craft-test-XXXXXX"), true);
    } catch (Error e) {
        error ("%s", e.message);
    }
    TestDBus? bus = null;
    if (Environment.find_program_in_path ("dbus-daemon") != null) {
        bus = new TestDBus (TestDBusFlags.NONE);
        var x_display = Environment.get_variable ("DISPLAY");
        bus.up ();
        if (x_display != null) {
            Environment.set_variable ("DISPLAY", x_display, true);
        }
    }
    var display = Gtk.init_check ();
    if (display) {
        Granite.init ();
    }
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    var craft_suite = new TestSuite ("craft");
    craft_suite.add (new TestCase ("recovery", set_up_nothing, (fixture) => test_recovery (), close_windows));
    craft_suite.add (new TestCase ("engine-session", set_up_nothing, (fixture) => test_engine_session (), close_windows));
    if (display) {
        craft_suite.add (new TestCase ("find-bar", set_up_nothing, (fixture) => test_find_bar (), close_windows));
        craft_suite.add (new TestCase ("status-and-zoom", set_up_nothing, (fixture) => test_status_and_zoom (), close_windows));
        craft_suite.add (new TestCase ("paths", set_up_nothing, (fixture) => test_paths (), close_windows));
    }
    TestSuite.get_root ().add_suite ((owned) craft_suite);
    var status = Test.run ();
    if (bus != null) {
        bus.stop ();
    }
    // Releasing the bus would wait on the connection GTK keeps until exit
    Process.exit (status);
}
