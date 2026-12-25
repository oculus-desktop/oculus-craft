/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// The document lifecycle and the application skeleton, driven through a stand-in app on a private session bus.
using OculusCraft;

string root;
TestApp app;

class TestDoc : DocumentWindow {
    public bool doc = false;
    public bool dirty = false;
    public int64 edits = 0;
    public string? file_path = null;
    public bool protected_file = false;
    public bool prepare_ok = true;
    public string? save_error = null;
    public string? pdf_error = null;
    public bool snapshot_ok = true;
    public bool print_fails = false;
    public bool warn_lossy = false;
    public bool load_fails = false;
    public GenericArray<string> log = new GenericArray<string> ();

    public TestDoc (Gtk.Application application) {
        Object (application: application,
                recovery: new Recovery ("craft-window-test", "Untitled", { "doc" }));
        var new_action = new SimpleAction ("new", null);
        new_action.activate.connect (() => log.add ("new"));
        add_action (new_action);
    }

    public override string app_name { get { return "Scribe"; } }
    public override string document_noun { get { return "document"; } }
    public override bool has_document { get { return doc; } }
    public override bool is_dirty { get { return dirty; } }
    public override int64 generation { get { return edits; } }
    public override string? document_path { get { return file_path; } }
    public override bool read_only { get { return protected_file; } }
    public override string[] writable_extensions { owned get { return { "doc", "txt" }; } }
    public override string[] writable_names { owned get { return { "Document", "Plain Text" }; } }
    public override string unsaved_reason { get { return "Unsaved document"; } }
    public override bool is_blank { get { return !doc && !opening; } }

    public bool took (string what) {
        for (int i = 0; i < log.length; i++) {
            if (log[i] == what) {
                return true;
            }
        }
        return false;
    }

    public override async bool prepare () {
        return prepare_ok;
    }

    protected override async void load_document (File file) {
        log.add ("load " + file.get_basename ());
        if (load_fails) {
            show_open_error (file.get_basename (), "bad magic");
            return;
        }
        doc = true;
        dirty = false;
        // A recovery copy is not the document's own file
        var from_recovery = file.get_path ().has_prefix (recovery.folder ());
        file_path = from_recovery ? null : file.get_path ();
        loaded (file.get_basename (), from_recovery);
    }

    protected override async string? engine_save (string path, bool in_place) {
        log.add ("save %s %s".printf (Path.get_basename (path), in_place.to_string ()));
        if (save_error == null) {
            put_file (path, "saved");
            file_path = path;
            dirty = false;
        }
        return save_error;
    }

    protected override async bool engine_snapshot (string path) {
        log.add ("snapshot");
        if (snapshot_ok) {
            put_file (path, "copy");
        }
        return snapshot_ok;
    }

    protected override async string? engine_export_pdf (string path) {
        log.add ("pdf " + Path.get_basename (path));
        return pdf_error;
    }

    protected override async void engine_print () throws Error {
        log.add ("print");
        if (print_fails) {
            throw new IOError.FAILED ("no paper");
        }
    }

    protected override void saved (string path) {
        log.add ("saved " + Path.get_basename (path));
    }

    protected override void save_window_state () {
        log.add ("state");
    }

    protected override bool lossy_warning (string path, out string heading, out string body) {
        heading = "Lose formatting?";
        body = "Plain text keeps only the words.";
        return warn_lossy && path.has_suffix (".txt");
    }

    protected override void open_failed () {
        log.add ("open failed");
    }

    protected override DocumentWindow new_window () {
        return new TestDoc (application);
    }

    public void start_blank_doc () {
        doc = true;
        loaded ("Untitled");
    }

    public override void start_blank () {
        log.add ("blank");
        start_blank_doc ();
    }

    public override void focus_document () {
        log.add ("focus");
    }

    public void change () {
        dirty = true;
        edits++;
        update_title ();
    }

    // The protected parts an app calls
    public void loaded_name (string name) {
        loaded (name);
    }

    public void remember_path (string path) {
        remember (path);
    }

    public void open_now (File file) {
        open_checked.begin (file);
    }

    public async File? pick () {
        return yield choose_open_file ("Open", "Documents", { "doc", "txt" });
    }

    public void shortcuts (Form form) {
        show_shortcuts_panel (form);
    }

    public void about () {
        show_about_dialog ("text-x-generic", "1.2", "Writes things", "Engine", { "Engine https://example.org" });
    }
}

class TestApp : OculusCraft.Application {
    public int configured = 0;
    public GenericArray<TestDoc> made = new GenericArray<TestDoc> ();

    public TestApp () {
        base ("com.oculusdesktop.craft.Test", "Start a new document");
    }

    protected override AppWindow create_window () {
        var window = new TestDoc (this);
        made.add (window);
        return window;
    }

    protected override void configure () {
        configured++;
    }
}

void put_file (string path, string text) {
    try {
        FileUtils.set_contents (path, text);
    } catch (Error e) {
        error ("%s", e.message);
    }
}

string in_root (string name) {
    return Path.build_filename (root, name);
}

TestDoc window_with (string? name = null) {
    var window = new TestDoc (app);
    window.present ();
    if (name != null) {
        put_file (in_root (name), "text");
        window.open_now (File.new_for_path (in_root (name)));
        wait_until (() => window.doc);
    }
    return window;
}

void shut (TestDoc window) {
    window.force_close ();
    settle (30);
}

// Answers the shown alert with its response number `code`.
void reply (int code) {
    answer (typeof (Granite.MessageDialog), code);
}

int toast_count (TestDoc window, string text) {
    var labels = all (window.toast_overlay, typeof (Gtk.Label));
    var n = 0;
    for (int i = 0; i < labels.length; i++) {
        if (((Gtk.Label) labels[i]).label == text) {
            n++;
        }
    }
    return n;
}

void expect_toast (TestDoc window, string text) {
    wait_until (() => toast_count (window, text) > 0);
    window.toast_overlay.dismiss_all ();
    wait_until (() => toast_count (window, text) == 0);
}

void test_title () {
    var window = window_with ();
    window.child = window.toast_overlay;
    assert_false (window.has_unsaved_changes ());
    assert_true (window.is_blank);
    assert_true (window.can_take_recovery ());
    window.start_blank ();
    assert_cmpstr (window.title, CompareOperator.EQ, "Untitled");
    assert_cmpstr (window.document_name, CompareOperator.EQ, "Untitled");
    window.change ();
    assert_cmpstr (window.title, CompareOperator.EQ, "• Untitled");
    assert_true (window.update_title ());
    window.dirty = false;
    assert_false (window.update_title ());
    assert_cmpstr (window.title, CompareOperator.EQ, "Untitled");
    window.change ();
    shut (window);
}

void test_names () {
    assert_cmpstr (DocumentWindow.extension_of ("/a/b/Report.DOC"), CompareOperator.EQ, "doc");
    assert_cmpstr (DocumentWindow.extension_of ("README"), CompareOperator.EQ, "");
    var window = window_with ();
    assert_cmpstr (window.suggested_name ("pdf"), CompareOperator.EQ, "Untitled.pdf");
    window.open_now (File.new_for_path (in_root ("plan.v2.doc")));
    wait_until (() => window.doc);
    assert_cmpstr (window.suggested_name ("txt"), CompareOperator.EQ, "plan.v2.txt");
    assert_true (window.is_writable_path ("x.TXT"));
    assert_false (window.is_writable_path ("x.pdf"));
    assert_cmpint ((int) window.openable_extensions.length, CompareOperator.EQ, 2);
    assert_cmpstr (window.openable_extensions[1], CompareOperator.EQ, "txt");
    shut (window);
}

void test_open_asks_first () {
    var window = window_with ("one.doc");
    window.change ();
    var other = File.new_for_path (in_root ("two.doc"));

    // Cancel keeps the document
    window.open_now (other);
    var dialog = await_window (typeof (Granite.MessageDialog));
    assert_true (says (dialog, "Save changes to “one.doc” before opening another document?"));
    reply (0);
    settle ();
    assert_cmpstr (window.document_name, CompareOperator.EQ, "one.doc");
    assert_true (window.dirty);
    assert_false (window.took ("load two.doc"));

    // A save that fails keeps it too, and offers Save As
    window.save_error = "disk full";
    window.open_now (other);
    reply (2);
    wait_until (() => window.took ("save one.doc true"));
    var failed = await_window (typeof (Granite.MessageDialog));
    assert_true (says (failed, "Couldn’t save “one.doc”"));
    assert_true (says (failed, "Your changes are still in the document. Try saving under another name or in another folder."));
    reply (Gtk.ResponseType.CLOSE);
    assert_false (window.took ("load two.doc"));

    window.save_error = null;
    window.open_now (other);
    reply (2);
    wait_until (() => window.took ("load two.doc"));
    assert_true (window.took ("saved one.doc"));
    assert_cmpstr (window.document_name, CompareOperator.EQ, "two.doc");

    window.change ();
    window.open_now (File.new_for_path (in_root ("three.doc")));
    reply (1);
    wait_until (() => window.took ("load three.doc"));

    // An edit that cannot be committed stops the open
    window.prepare_ok = false;
    window.open_now (other);
    settle ();
    assert_cmpstr (window.document_name, CompareOperator.EQ, "three.doc");

    // A file already open is shown where it is rather than opened twice
    var second = window_with ();
    second.open_now (File.new_for_path (in_root ("three.doc")));
    settle ();
    assert_cmpint ((int) second.log.length, CompareOperator.EQ, 0);
    ((ActionGroup) window).activate_action ("open-recent", new Variant.string (File.new_for_path (in_root ("four.doc")).get_uri ()));
    settle ();
    window.prepare_ok = true;
    ((ActionGroup) window).activate_action ("open-recent", new Variant.string (File.new_for_path (in_root ("four.doc")).get_uri ()));
    wait_until (() => window.took ("load four.doc"));
    shut (second);
    shut (window);
}

void test_close () {
    var window = window_with ("close.doc");
    window.change ();
    window.close ();
    var dialog = await_window (typeof (Granite.MessageDialog));
    assert_true (says (dialog, "Save changes to “close.doc” before closing?"));
    // A second request while the question is up does not ask again
    window.close ();
    reply (0);
    settle ();
    assert_true (window.visible);
    assert_false (window.took ("state"));

    window.prepare_ok = false;
    window.close ();
    settle ();
    assert_true (window.visible);
    assert_null (shown (typeof (Granite.MessageDialog)));
    window.prepare_ok = true;

    window.close ();
    reply (2);
    wait_until (() => !window.visible);
    assert_true (window.took ("save close.doc true"));
    assert_true (window.took ("state"));

    var discarded = window_with ("drop.doc");
    discarded.change ();
    discarded.close ();
    reply (1);
    wait_until (() => !discarded.visible);
    assert_false (discarded.took ("save drop.doc true"));
    assert_true (discarded.took ("state"));

    var clean = window_with ("clean.doc");
    clean.close ();
    wait_until (() => !clean.visible);
}

string[] copies () {
    string[] found = {};
    foreach (var entry in new Recovery ("craft-window-test", "Untitled", { "doc" }).pending ()) {
        found += entry.name;
    }
    return found;
}

void test_autosave () {
    var window = window_with ("auto.doc");
    window.autosave_seconds = 1;
    window.snapshot_ok = false;
    window.change ();
    wait_until (() => window.took ("snapshot"));
    assert_cmpint ((int) copies ().length, CompareOperator.EQ, 0);

    window.snapshot_ok = true;
    wait_until (() => copies ().length == 1);
    assert_cmpstr (copies ()[0], CompareOperator.EQ, "auto.doc");
    // The same generation is not written again
    var written = window.log.length;
    settle (1600);
    assert_cmpint ((int) window.log.length, CompareOperator.EQ, written);

    // A clean save removes the copy
    var done = false;
    window.save.begin ((obj, res) => done = window.save.end (res));
    wait_until (() => done);
    assert_cmpint ((int) copies ().length, CompareOperator.EQ, 0);
    window.change ();
    wait_until (() => copies ().length == 1);
    window.note_saved ();
    assert_cmpint ((int) copies ().length, CompareOperator.EQ, 0);

    // 0 turns autosave off
    window.autosave_seconds = 0;
    written = window.log.length;
    window.change ();
    settle (1600);
    assert_cmpint ((int) window.log.length, CompareOperator.EQ, written);
    shut (window);
}

void leave_copy (string id, string name) {
    var recovery = new Recovery ("craft-window-test", "Untitled", { "doc" });
    put_file (recovery.document_path (id), "copy");
    recovery.write_info (id, name);
}

void test_recovery_offer () {
    var window = window_with ();
    window.offer_recovery ();
    assert_null (shown (typeof (Granite.MessageDialog)));

    leave_copy ("r1", "First");
    leave_copy ("r2", "Second");
    window.offer_recovery ();
    var dialog = await_window (typeof (Granite.MessageDialog));
    assert_true (says (dialog, "Recover Unsaved Documents?"));
    reply (1);
    assert_cmpint ((int) copies ().length, CompareOperator.EQ, 2);
    assert_false (window.doc);

    var before = app.get_windows ().length ();
    window.offer_recovery ();
    reply (2);
    wait_until (() => window.recovered && app.get_windows ().length () == before + 1);
    assert_true (window.title.has_prefix ("• "));
    assert_true (window.has_unsaved_changes ());
    var other = (TestDoc) app.get_windows ().data;
    wait_until (() => other != window && other.recovered);

    // A recovered document has no file of its own, so Save asks where to keep it
    window.save.begin ();
    answer (typeof (Gtk.FileChooserDialog), Gtk.ResponseType.CANCEL);
    assert_true (window.recovered);

    shut (other);
    shut (window);
    assert_cmpint ((int) copies ().length, CompareOperator.EQ, 0);

    leave_copy ("r3", "Third");
    var last = window_with ();
    last.offer_recovery ();
    reply (0);
    assert_cmpint ((int) copies ().length, CompareOperator.EQ, 0);
    assert_false (last.doc);
    shut (last);
}

// Starts Save As and hands back its chooser; `result` is "true" or "false" when it finishes.
class SaveAs : Object {
    public string? result = null;
}

SaveAs save_as (TestDoc window) {
    var state = new SaveAs ();
    window.save_as.begin ((obj, res) => state.result = window.save_as.end (res).to_string ());
    return state;
}

// Accepts the chooser with `name` typed, after choosing filter number `format` (or leaving it alone).
void choose (string name, int format = -1) {
    var chooser = (Gtk.FileChooserDialog) await_window (typeof (Gtk.FileChooserDialog));
    chooser.set_current_name (name);
    if (format >= 0) {
        chooser.filter = (Gtk.FileFilter) chooser.get_filters ().get_item (format);
    }
    settle ();
    answer (typeof (Gtk.FileChooserDialog), Gtk.ResponseType.ACCEPT);
}

void test_save_as () {
    var window = window_with ("letter.doc");
    window.child = window.toast_overlay;
    window.protected_file = true;

    // Save on a read-only file asks for a new name
    var state = new SaveAs ();
    window.save.begin ((obj, res) => state.result = window.save.end (res).to_string ());
    choose ("copy.doc");
    wait_until (() => state.result == "true");
    assert_true (window.took ("save copy.doc false"));
    assert_cmpstr (window.document_name, CompareOperator.EQ, "copy.doc");
    assert_true (window.took ("focus"));

    // Each pair: what was typed, which format was picked, what is written
    string[] typed = { "noext", "twice.doc.doc", "switch.doc", "odd.pdf", "kept.txt" };
    int[] formats = { -1, -1, 1, -1, -1 };
    string[] expected = { "noext.doc", "twice.doc", "switch.txt", "odd.pdf.doc", "kept.txt" };
    for (int i = 0; i < typed.length; i++) {
        window.log.remove_range (0, window.log.length);
        window.file_path = in_root ("letter.doc");
        window.loaded_name ("letter.doc");
        state = save_as (window);
        choose (typed[i], formats[i]);
        wait_until (() => state.result != null);
        assert_true (window.took ("save %s false".printf (expected[i])));
        if (expected[i] != typed[i]) {
            expect_toast (window, "Saving as “%s”".printf (expected[i]));
        }
    }

    state = save_as (window);
    answer (typeof (Gtk.FileChooserDialog), Gtk.ResponseType.CANCEL);
    wait_until (() => state.result == "false");

    window.prepare_ok = false;
    state = save_as (window);
    wait_until (() => state.result == "false");
    window.prepare_ok = true;
    window.doc = false;
    state = save_as (window);
    wait_until (() => state.result == "false");
    shut (window);
}

void test_lossy_and_save_errors () {
    var window = window_with ("rich.doc");
    window.warn_lossy = true;
    var path = in_root ("rich.txt");
    var state = new SaveAs ();

    window.save_to.begin (path, false, (obj, res) => state.result = window.save_to.end (res).to_string ());
    var dialog = await_window (typeof (Granite.MessageDialog));
    assert_true (says (dialog, "Lose formatting?"));
    assert_true (says (dialog, "Plain text keeps only the words."));
    reply (0);
    wait_until (() => state.result == "false");
    assert_false (window.took ("save rich.txt false"));

    state = new SaveAs ();
    window.save_to.begin (path, false, (obj, res) => state.result = window.save_to.end (res).to_string ());
    reply (1);
    wait_until (() => state.result == "true");
    // Agreed once, not asked again for the same file
    state = new SaveAs ();
    window.save_to.begin (path, true, (obj, res) => state.result = window.save_to.end (res).to_string ());
    wait_until (() => state.result == "true");

    // The error dialog's Save As button asks for another name
    window.save_error = "read-only folder";
    window.warn_lossy = false;
    window.save.begin ();
    await_window (typeof (Granite.MessageDialog));
    window.save_error = null;
    reply (Gtk.ResponseType.ACCEPT);
    choose ("elsewhere.doc");
    wait_until (() => window.took ("saved elsewhere.doc"));
    shut (window);
}

void test_open_errors_and_panels () {
    var window = window_with ();
    window.load_fails = true;
    window.open_now (File.new_for_path (in_root ("broken.doc")));
    var dialog = await_window (typeof (Granite.MessageDialog));
    assert_true (says (dialog, "Couldn’t open “broken.doc”"));
    assert_true (says (dialog, "The file may be damaged, or in a format Scribe can’t read."));
    assert_true (window.took ("open failed"));
    assert_false (window.doc);
    reply (Gtk.ResponseType.CLOSE);

    window.show_unreachable_error ("dropped.doc");
    dialog = await_window (typeof (Granite.MessageDialog));
    assert_true (says (dialog, "Dropping this file didn’t give Scribe permission to read it. Use Open instead."));
    reply (Gtk.ResponseType.CLOSE);

    var form = new Form ();
    form.shortcut ("Bold", null, "<Control>b");
    window.shortcuts (form);
    var panel = await_window (typeof (Panel));
    assert_cmpstr (panel.title, CompareOperator.EQ, "Keyboard Shortcuts");
    assert_true (says (panel, "Ctrl+B"));
    assert_true (panel.transient_for == window);
    window.log.remove_range (0, window.log.length);
    answer (typeof (Panel), Gtk.ResponseType.CLOSE);
    // Closing it gives the keyboard back to the document
    wait_until (() => window.took ("focus"));

    window.about ();
    var about = (Gtk.AboutDialog) await_window (typeof (Gtk.AboutDialog));
    assert_cmpstr (about.program_name, CompareOperator.EQ, "Scribe");
    assert_cmpstr (about.version, CompareOperator.EQ, "1.2");
    assert_cmpstr (about.comments, CompareOperator.EQ, "Writes things");
    assert_true (about.transient_for == window);
    assert_cmpint (about.license_type, CompareOperator.EQ, Gtk.License.GPL_3_0);
    about.destroy ();
    shut (window);
}

void test_print_and_export () {
    var window = window_with ("print.doc");
    window.child = window.toast_overlay;
    var done = false;
    window.print_document.begin (() => done = true);
    wait_until (() => done);
    assert_true (window.took ("print"));
    assert_cmpint ((int) toast_count (window, "Couldn’t print “print.doc”"), CompareOperator.EQ, 0);
    window.print_fails = true;
    window.print_document.begin ();
    expect_toast (window, "Couldn’t print “print.doc”");

    window.export_pdf.begin ();
    choose ("out.pdf");
    expect_toast (window, "Exported “out.pdf”");
    assert_true (window.took ("pdf out.pdf"));
    window.export_pdf.begin ();
    choose ("bare");
    wait_until (() => window.took ("pdf bare.pdf"));
    window.toast_overlay.dismiss_all ();
    done = false;
    window.export_pdf.begin (() => done = true);
    answer (typeof (Gtk.FileChooserDialog), Gtk.ResponseType.CANCEL);
    wait_until (() => done);

    window.export_pdf_to.begin (in_root ("shown.pdf"));
    wait_until (() => toast_count (window, "Exported “shown.pdf”") > 0);
    assert_true (button (window.toast_overlay, "Show in Files").visible);
    window.toast_overlay.dismiss_all ();

    window.pdf_error = "no fonts";
    var ok = true;
    done = false;
    window.export_pdf_to.begin (in_root ("bad.pdf"), (obj, res) => {
        ok = window.export_pdf_to.end (res);
        done = true;
    });
    wait_until (() => done);
    assert_false (ok);
    expect_toast (window, "Couldn’t export “bad.pdf”");

    window.prepare_ok = false;
    window.log.remove_range (0, window.log.length);
    window.print_document.begin ();
    window.export_pdf.begin ();
    settle ();
    assert_cmpint ((int) window.log.length, CompareOperator.EQ, 0);
    shut (window);
}

void test_open_chooser () {
    var window = window_with ();
    put_file (in_root ("Documents/pick.doc"), "x");
    File? picked = null;
    var done = false;
    window.pick.begin ((obj, res) => {
        picked = window.pick.end (res);
        done = true;
    });
    var chooser = (Gtk.FileChooserDialog) await_window (typeof (Gtk.FileChooserDialog));
    var filters = chooser.get_filters ();
    assert_cmpint ((int) filters.get_n_items (), CompareOperator.EQ, 2);
    assert_cmpstr (((Gtk.FileFilter) filters.get_item (0)).name, CompareOperator.EQ, "Documents");
    assert_cmpstr (((Gtk.FileFilter) filters.get_item (1)).name, CompareOperator.EQ, "All Files");
    try {
        chooser.set_file (File.new_for_path (in_root ("Documents/pick.doc")));
    } catch (Error e) {
        error ("%s", e.message);
    }
    settle (500);
    answer (typeof (Gtk.FileChooserDialog), Gtk.ResponseType.ACCEPT);
    wait_until (() => done);
    assert_nonnull (picked);
    assert_cmpstr (picked.get_basename (), CompareOperator.EQ, "pick.doc");

    done = false;
    window.pick.begin ((obj, res) => {
        picked = window.pick.end (res);
        done = true;
    });
    answer (typeof (Gtk.FileChooserDialog), Gtk.ResponseType.CANCEL);
    wait_until (() => done);
    assert_null (picked);
    shut (window);
}

string[] recent_labels (Menu menu) {
    string[] labels = {};
    for (int i = 0; i < menu.get_n_items (); i++) {
        string label;
        menu.get_item_attribute (i, "label", "s", out label);
        labels += label;
    }
    return labels;
}

void test_recent_and_menus () {
    try {
        Gtk.RecentManager.get_default ().purge_items ();
    } catch (Error e) {
        error ("%s", e.message);
    }
    settle ();
    var window = window_with ();
    var menu = new Menu ();
    window.refresh_recent (menu, "No Recent Documents", 2);
    assert_cmpint ((int) recent_labels (menu).length, CompareOperator.EQ, 1);
    assert_cmpstr (recent_labels (menu)[0], CompareOperator.EQ, "No Recent Documents");

    foreach (var name in new string[] { "old.doc", "picture.png", "new.txt", "newest.doc" }) {
        put_file (in_root (name), "x");
        window.remember_path (in_root (name));
        // Modification times are whole seconds apart at worst
        settle (1100);
    }
    // Newest first, documents only, no more than asked for
    wait_until (() => recent_labels (menu).length == 2 && recent_labels (menu)[0] == "newest.doc");
    assert_cmpstr (recent_labels (menu)[1], CompareOperator.EQ, "new.txt");
    string action;
    menu.get_item_attribute (0, "action", "s", out action);
    assert_cmpstr (action, CompareOperator.EQ, "win.open-recent");
    shut (window);

    // When a header menu closes, the keyboard goes back to the document
    var with_menu = window_with ();
    var header = new Gtk.HeaderBar ();
    var button = new Gtk.MenuButton () { menu_model = menu };
    header.pack_start (button);
    with_menu.titlebar = header;
    with_menu.hide ();
    with_menu.present ();
    wait_until (() => with_menu.is_active);
    button.popup ();
    settle ();
    button.popdown ();
    wait_until (() => with_menu.took ("focus"));
    shut (with_menu);
}

// Before and after each case: the application's windows are what the next one counts
void close_documents (void* fixture) {
    foreach (var window in app.get_windows ()) {
        ((TestDoc) window).force_close ();
    }
    close_windows (fixture);
}

void test_application () {
    assert_cmpint ((int) app.configured, CompareOperator.EQ, 1);

    // The first launch makes a window and offers what an earlier session left behind
    leave_copy ("app1", "Left behind");
    app.activate ();
    assert_cmpint ((int) app.made.length, CompareOperator.EQ, 1);
    var window = app.made[0];
    wait_until (() => shown (typeof (Granite.MessageDialog)) != null);
    reply (0);
    app.activate ();
    assert_cmpint ((int) app.made.length, CompareOperator.EQ, 1);

    app.activate_action ("new-document", null);
    assert_true (window.took ("new"));

    // Several files: the first in the front window, the others in windows of their own
    put_file (in_root ("a.doc"), "a");
    put_file (in_root ("b.doc"), "b");
    app.open ({ File.new_for_path (in_root ("a.doc")), File.new_for_path (in_root ("b.doc")) }, "");
    wait_until (() => app.made.length == 2 && app.made[1].took ("load b.doc") && window.took ("load a.doc"));

    // Quit closes each window so it can ask about its changes
    app.made[1].change ();
    app.activate_action ("quit", null);
    wait_until (() => !window.visible);
    reply (0);
    assert_true (app.made[1].visible);
    shut (app.made[1]);

    app.activate_action ("new-document", null);
    assert_cmpint ((int) app.made.length, CompareOperator.EQ, 3);
    assert_true (app.made[2].took ("blank"));
    shut (app.made[2]);
}

// `--new-document` while the app is running asks it for a document and leaves.
void test_second_instance () {
    var window = window_with ("running.doc");
    var finished = false;
    try {
        var child = new Subprocess (SubprocessFlags.NONE, "/proc/self/exe", "--second-instance");
        child.wait_check_async.begin (null, (obj, res) => {
            try {
                finished = child.wait_check_async.end (res);
            } catch (Error e) {
                error ("%s", e.message);
            }
        });
    } catch (Error e) {
        error ("%s", e.message);
    }
    var before = app.made.length;
    window.present ();
    wait_until (() => finished);
    wait_until (() => window.took ("new"));
    assert_cmpint ((int) app.made.length, CompareOperator.EQ, before);
    shut (window);
    for (var i = before; i < app.made.length; i++) {
        shut (app.made[i]);
    }
}

int main (string[] args) {
    if (args.length > 1 && args[1] == "--second-instance") {
        var second = new TestApp ();
        var status = second.run ({ "test", "--new-document" });
        return second.made.length == 0 ? status : 1;
    }
    root = private_folders ();
    var bus = private_bus ();
    if (bus == null) {
        return 77;
    }
    if (!Gtk.init_check ()) {
        bus.stop ();
        return 77;
    }
    Environment.set_application_name ("Scribe");

    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    var window_suite = new TestSuite ("window");
    app = new TestApp ();
    try {
        app.register ();
    } catch (Error e) {
        error ("%s", e.message);
    }
    app.hold ();
    window_suite.add (new TestCase ("title", close_documents, (fixture) => test_title (), close_documents));
    window_suite.add (new TestCase ("names", close_documents, (fixture) => test_names (), close_documents));
    window_suite.add (new TestCase ("open-asks-first", close_documents, (fixture) => test_open_asks_first (), close_documents));
    window_suite.add (new TestCase ("close", close_documents, (fixture) => test_close (), close_documents));
    window_suite.add (new TestCase ("autosave", close_documents, (fixture) => test_autosave (), close_documents));
    window_suite.add (new TestCase ("recovery-offer", close_documents, (fixture) => test_recovery_offer (), close_documents));
    window_suite.add (new TestCase ("save-as", close_documents, (fixture) => test_save_as (), close_documents));
    window_suite.add (new TestCase ("lossy-and-save-errors", close_documents, (fixture) => test_lossy_and_save_errors (), close_documents));
    window_suite.add (new TestCase ("open-errors-and-panels", close_documents, (fixture) => test_open_errors_and_panels (), close_documents));
    window_suite.add (new TestCase ("print-and-export", close_documents, (fixture) => test_print_and_export (), close_documents));
    window_suite.add (new TestCase ("open-chooser", close_documents, (fixture) => test_open_chooser (), close_documents));
    window_suite.add (new TestCase ("recent-and-menus", close_documents, (fixture) => test_recent_and_menus (), close_documents));
    window_suite.add (new TestCase ("application", close_documents, (fixture) => test_application (), close_documents));
    window_suite.add (new TestCase ("second-instance", close_documents, (fixture) => test_second_instance (), close_documents));
    TestSuite.get_root ().add_suite ((owned) window_suite);
    var status = Test.run ();
    // Not `down`: it fails the run if anything still holds the session bus, which GTK does until exit.
    bus.stop ();
    // Leave without releasing `bus`, whose finaliser would wait half a minute for that connection.
    Process.exit (status);
}
