/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// The thesaurus data reader and its dialog, over a two-word thesaurus of the test's own.
using OculusCraft;

private string mythes_dir = null;

void mythes_up (void* fixture) {
    try {
        mythes_dir = DirUtils.make_tmp ("craft-mythes-XXXXXX");
        // Index offsets are byte positions of each entry in the data file
        FileUtils.set_contents (Path.build_filename (mythes_dir, "th_en_US_v2.dat"),
                                "UTF-8\nhappy|1\n(adj)|glad|content (similar term)\ngoal|1\n(noun)|aim\n");
        FileUtils.set_contents (Path.build_filename (mythes_dir, "th_en_US_v2.idx"), "UTF-8\n2\ngoal|48\nhappy|6\n");
    } catch (FileError e) {
        error ("%s", e.message);
    }
    Environment.set_variable ("OCULUS_CRAFT_MYTHES_DIR", mythes_dir, true);
}

void mythes_down (void* fixture) {
    Environment.unset_variable ("OCULUS_CRAFT_MYTHES_DIR");
    FileUtils.unlink (Path.build_filename (mythes_dir, "th_en_US_v2.dat"));
    FileUtils.unlink (Path.build_filename (mythes_dir, "th_en_US_v2.idx"));
    DirUtils.remove (mythes_dir);
}

void test_locales () {
    var dat = Path.build_filename (mythes_dir, "th_en_US_v2.dat");
    // Another region, and locales that name no language, all get the English data
    foreach (var locale in new string[] { "en_US.UTF-8", "en_GB", "C", "C.UTF-8", "POSIX" }) {
        var thesaurus = new Thesaurus (locale);
        assert_true (thesaurus.available);
        assert_cmpstr (thesaurus.source, CompareOperator.EQ, dat);
    }
}

void test_lookup () {
    var thesaurus = new Thesaurus ("en_US");
    var senses = thesaurus.lookup ("Happy");
    assert_cmpint (senses.length, CompareOperator.EQ, 1);
    // libmythes heads each sense with its part of speech and first synonym
    assert_cmpstr (senses[0].pos, CompareOperator.EQ, "(adj) glad");
    assert_cmpstr (senses[0].synonyms[0], CompareOperator.EQ, "glad");
    // Simple English endings
    assert_cmpint (thesaurus.lookup ("goals").length, CompareOperator.EQ, 1);
    assert_cmpint (thesaurus.lookup ("zzz").length, CompareOperator.EQ, 0);
}

void test_missing_data () {
    var thesaurus = new Thesaurus ("tlh_XX");
    assert_false (thesaurus.available);
    assert_cmpint (thesaurus.lookup ("happy").length, CompareOperator.EQ, 0);
}

Gtk.Button? button_labelled (Gtk.Widget root, string label) {
    var button = root as Gtk.Button;
    if (button != null && button.label == label) {
        return button;
    }
    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        var found = button_labelled (child, label);
        if (found != null) {
            return found;
        }
    }
    return null;
}

void test_dialog_pick () {
    var dialog = new ThesaurusDialog ();
    var picked = "";
    dialog.chosen.connect ((word, index, synonym) => picked = "%s|%d|%s".printf (word, index, synonym));
    assert_true (dialog.look_up ("happy"));
    assert_cmpint (dialog.synonym_count, CompareOperator.EQ, 2);
    assert_null (dialog.picker);
    // The note after a synonym is shown but not put in the document
    button_labelled (dialog, "content (similar term)").clicked ();
    assert_cmpstr (picked, CompareOperator.EQ, "happy|0|content");
}

void test_dialog_words () {
    var dialog = new ThesaurusDialog ();
    assert_true (dialog.look_up_words ({ "zzz", "happy", "goal" }));
    assert_cmpint (dialog.word_index, CompareOperator.EQ, 1);
    assert_nonnull (dialog.picker);
    dialog.picker.selected = 2;
    assert_cmpstr (dialog.word, CompareOperator.EQ, "goal");
    assert_cmpint (dialog.synonym_count, CompareOperator.EQ, 1);
    dialog.picker.selected = 0;
    assert_null (dialog.word);
    assert_cmpint (dialog.synonym_count, CompareOperator.EQ, 0);
    dialog.destroy ();
}

void test_dialog_nothing () {
    var dialog = new ThesaurusDialog ();
    assert_false (dialog.look_up ("zzz"));
    assert_false (dialog.look_up ("  "));
    dialog.destroy ();
}

int main (string[] args) {
    Environment.set_variable ("GTK_A11Y", "none", true);
    Environment.set_variable ("GSK_RENDERER", "cairo", true);
    Environment.set_variable ("GDK_DEBUG", "no-portals", true);
    var display = Gtk.init_check ();
    Test.init (ref args);
    var suite = new TestSuite ("thesaurus");
    suite.add (new TestCase ("locales", mythes_up, (f) => test_locales (), mythes_down));
    suite.add (new TestCase ("lookup", mythes_up, (f) => test_lookup (), mythes_down));
    suite.add (new TestCase ("missing-data", mythes_up, (f) => test_missing_data (), mythes_down));
    if (display) {
        suite.add (new TestCase ("dialog-pick", mythes_up, (f) => test_dialog_pick (), mythes_down));
        suite.add (new TestCase ("dialog-words", mythes_up, (f) => test_dialog_words (), mythes_down));
        suite.add (new TestCase ("dialog-nothing", mythes_up, (f) => test_dialog_nothing (), mythes_down));
    }
    TestSuite.get_root ().add_suite ((owned) suite);
    return Test.run ();
}
