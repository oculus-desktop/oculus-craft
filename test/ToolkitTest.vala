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
        assert (timer.elapsed () < 10);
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
    assert (recovery.folder ().has_prefix (Environment.get_user_data_dir ()));
    var id = recovery.new_id ();
    assert (id != recovery.new_id ());
    assert (recovery.pending ().length == 0);
    try {
        FileUtils.set_contents (recovery.document_path (id), "plain");
        recovery.write_info (id, "Budget \"2026\"");
        var found = recovery.pending ();
        assert (found.length == 1 && found[0].id == id && found[0].name == "Budget \"2026\"");
        assert (found[0].path.has_suffix (".xlsx"));

        // The later kind wins when both copies are there
        FileUtils.set_contents (recovery.document_path (id, 1), "macros");
        assert (recovery.pending ()[0].path.has_suffix (".xlsm"));

        // A description that cannot be read still offers the document, under the default name
        FileUtils.set_contents (Path.build_filename (recovery.folder (), id + ".json"), "{broken");
        assert (recovery.pending ()[0].name == "Untitled");

        recovery.discard (id);
        assert (recovery.pending ().length == 0);
        assert (!FileUtils.test (recovery.document_path (id, 1), FileTest.EXISTS));

        // A description with no document left is cleared away
        recovery.write_info ("orphan", "Gone");
        assert (recovery.pending ().length == 0);
        assert (!FileUtils.test (Path.build_filename (recovery.folder (), "orphan.json"), FileTest.EXISTS));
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
            assert (engine.made_on == Thread.self<void*> ());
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
        assert (Thread.self<void*> () == main_thread);
        results.add (session.add.end (res));
    });
    session.add.begin ("b", 0, (obj, res) => results.add (session.add.end (res)));
    wait_until (() => results.length == 2);
    // Jobs run in the order they were queued, however long each takes
    assert (results[0] == "a" && results[1] == "ab");
    session.stop ();
    session.stop ();

    assert (EngineSession.parse (null) == null);
    assert (EngineSession.parse ("{\"n\": 3}").get_object ().get_int_member ("n") == 3);
    Test.expect_message (null, LogLevelFlags.LEVEL_WARNING, "*Engine reply:*");
    assert (EngineSession.parse ("{nope") == null);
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
    assert (!bar.hide_bar ());

    // With nothing to look for, "next" opens the bar instead
    bar.find_next ();
    var search_bars = all (bar, typeof (Gtk.SearchBar));
    var search_bar = (Gtk.SearchBar) search_bars[0];
    assert (search_bar.search_mode_enabled && finder.calls.length == 0);

    bar.text = "cat";
    bar.find_next (false);
    wait_until (() => finder.calls.length == 1);
    assert (finder.calls[0] == "find cat false false false");
    wait_until (() => says (bar, "2 matches"));

    button (bar, "Aa").activate ();
    var toggles = all (bar, typeof (Gtk.ToggleButton));
    var match_case = (Gtk.ToggleButton) toggles[0];
    match_case.active = true;
    wait_until (() => finder.calls.length >= 2);
    assert (finder.calls[finder.calls.length - 1] == "find cat true false true");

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
    assert (finder.calls[0] == "replace cat dog true");
    wait_until (() => says (bar, "1 replaced"));
    button (bar, "Replace").clicked ();
    wait_until (() => finder.calls.length == 2);
    assert (finder.calls[1] == "replace cat dog false");

    // Closing clears the count and hands the keyboard back
    var focused = finder.focused;
    assert (bar.hide_bar ());
    assert (finder.focused == focused + 1 && !says (bar, "1 replaced"));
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
    assert (status.get_first_child () == message && message.hexpand);
    var extra = new Gtk.Label ("extra");
    status.add_extra (extra);
    assert (message.get_next_sibling () == extra && extra.get_next_sibling () == status.zoom);
    var other = new Gtk.Label ("tabs");
    status.set_start (other);
    assert (status.get_first_child () == other && message.get_parent () == null);

    status.zoom.percent = 150;
    assert (status.zoom.percent == 150 && says (status.zoom, "150%"));

    var view = new View ();
    var actions = new SimpleActionGroup ();
    ZoomControl.add_actions (actions, view);
    actions.activate_action ("zoom-in", null);
    actions.activate_action ("zoom-in", null);
    actions.activate_action ("zoom-out", null);
    assert (view.level == 1);
    actions.activate_action ("zoom-fit-width", null); // a view without the idea ignores it
    assert (view.level == 1);
    actions.activate_action ("zoom-reset", null);
    assert (view.level == 0);
}

void bounds (Gsk.Path path, float x, float y, float width, float height) {
    Graphene.Rect rect;
    assert (path.get_bounds (out rect));
    assert (Math.fabsf (rect.origin.x - x) < 0.5f && Math.fabsf (rect.origin.y - y) < 0.5f);
    assert (Math.fabsf (rect.size.width - width) < 0.5f && Math.fabsf (rect.size.height - height) < 0.5f);
}

void test_paths () {
    bounds (Paths.polyline ({ 1, 2, 11, 2, 11, 22 }, true), 1, 2, 10, 20);
    bounds (Paths.rectangle (5, 6, 7, 8), 5, 6, 7, 8);
    bounds (Paths.circle (10, 10, 5), 5, 5, 10, 10);
    // Angles run clockwise from 12 o'clock: a quarter turn is the top right quadrant
    bounds (Paths.wedge (50, 50, 20, 0, 0, Math.PI / 2), 50, 30, 20, 20);
    // A ring segment stops short of the centre
    bounds (Paths.wedge (50, 50, 20, 10, 0, Math.PI / 2), 50, 30, 20, 20);
    assert (Paths.wedge (50, 50, 20, 10, 0, Math.PI / 2).to_string ().index_of ("L 50 50") < 0);
}

int main (string[] args) {
    // Recovery files go under a folder of the test's own
    try {
        Environment.set_variable ("XDG_DATA_HOME", DirUtils.make_tmp ("craft-test-XXXXXX"), true);
    } catch (Error e) {
        error ("%s", e.message);
    }
    var display = Gtk.init_check ();
    if (display) {
        Granite.init ();
    }
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    Test.add_func ("/craft/recovery", test_recovery);
    Test.add_func ("/craft/engine-session", test_engine_session);
    if (display) {
        Test.add_func ("/craft/find-bar", test_find_bar);
        Test.add_func ("/craft/status-and-zoom", test_status_and_zoom);
        Test.add_func ("/craft/paths", test_paths);
    }
    return Test.run ();
}
