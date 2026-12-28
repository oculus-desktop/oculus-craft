/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// tools/app-version.sh and stamp-metainfo.sh against repositories made for the test.

private string repo = null;
private string tools = null;

string run (string[] argv) {
    try {
        string output;
        int status;
        Process.spawn_sync (repo, argv, null, SpawnFlags.SEARCH_PATH, null, out output, null, out status);
        Process.check_wait_status (status);
        return output.strip ();
    } catch (Error e) {
        error ("%s: %s", argv[0], e.message);
    }
}

void git (string[] args) {
    string[] argv = { "git", "-c", "user.name=t", "-c", "user.email=t@t", "-c", "init.defaultBranch=main",
                      "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false" };
    foreach (var arg in args) {
        argv += arg;
    }
    run (argv);
}

string version () {
    return run ({ "sh", Path.build_filename (tools, "app-version.sh"), repo });
}

void repo_up (void* fixture) {
    try {
        repo = DirUtils.make_tmp ("craft-version-XXXXXX");
    } catch (FileError e) {
        error ("%s", e.message);
    }
}

void repo_down (void* fixture) {
    run ({ "rm", "-rf", repo });
}

void commit (string message) {
    git ({ "commit", "-q", "--allow-empty", "-m", message });
}

void test_no_repository () {
    assert_cmpstr (version (), CompareOperator.EQ, "27.0-0");
}

void test_tags () {
    git ({ "init", "-q" });
    commit ("one");
    git ({ "tag", "v0.5.1" });
    // The old version tags do not count
    assert_cmpstr (version (), CompareOperator.EQ, "27.0-0");
    git ({ "tag", "27.0-1" });
    assert_cmpstr (version (), CompareOperator.EQ, "27.0-1");
    commit ("two");
    assert_cmpstr (version (), CompareOperator.EQ, "27.0-1");
    git ({ "tag", "27.0-2" });
    assert_cmpstr (version (), CompareOperator.EQ, "27.0-2");
}

void test_metainfo () {
    git ({ "init", "-q" });
    commit ("one");
    git ({ "tag", "27.0-3" });
    var file = Path.build_filename (repo, "app.metainfo.xml.in");
    try {
        FileUtils.set_contents (file, "<release version=\"@VERSION@\" date=\"@DATE@\"/>\n<release version=\"0.1\"/>\n");
    } catch (FileError e) {
        error ("%s", e.message);
    }
    var day = run ({ "git", "log", "-1", "--format=%cs" });
    assert_cmpstr (run ({ "sh", Path.build_filename (tools, "stamp-metainfo.sh"), repo, file }), CompareOperator.EQ,
                   "<release version=\"27.0-3\" date=\"%s\"/>\n<release version=\"0.1\"/>".printf (day));
}

int main (string[] args) {
    Test.init (ref args);
    tools = Environment.get_variable ("CRAFT_TOOLS");
    var suite = new TestSuite ("version");
    suite.add (new TestCase ("no-repository", repo_up, (f) => test_no_repository (), repo_down));
    suite.add (new TestCase ("tags", repo_up, (f) => test_tags (), repo_down));
    suite.add (new TestCase ("metainfo", repo_up, (f) => test_metainfo (), repo_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    return Test.run ();
}
