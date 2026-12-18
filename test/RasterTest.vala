/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// The tile/thumbnail cache is pure logic: no display needed.
void test_evicts_the_oldest () {
    var cache = new OculusCraft.LruCache<string> (100);
    cache.put ("a", "A", 40);
    cache.put ("b", "B", 40);
    cache.put ("c", "C", 40);   // 120 > 100: "a" goes
    assert (!cache.contains ("a"));
    assert (cache.contains ("b") && cache.contains ("c"));
    assert (cache.size == 80);
}

void test_lookup_marks_as_used () {
    var cache = new OculusCraft.LruCache<string> (100);
    cache.put ("a", "A", 40);
    cache.put ("b", "B", 40);
    assert (cache.lookup ("a") == "A");   // "b" is now the oldest
    cache.put ("c", "C", 40);
    assert (cache.contains ("a") && !cache.contains ("b"));
}

void test_peek_does_not_mark_as_used () {
    var cache = new OculusCraft.LruCache<string> (100);
    cache.put ("a", "A", 40);
    cache.put ("b", "B", 40);
    assert (cache.peek ("a") == "A");   // "a" is still the oldest
    assert (cache.peek ("zzz") == null);
    cache.put ("c", "C", 40);
    assert (!cache.contains ("a") && cache.contains ("b"));
}

void test_replace_and_oversize () {
    var cache = new OculusCraft.LruCache<string> (50);
    cache.put ("a", "A", 30);
    cache.put ("a", "A2", 10);
    assert (cache.size == 10 && cache.count == 1);
    cache.put ("big", "X", 500);          // alone over budget: kept, everything else dropped
    assert (cache.contains ("big") && !cache.contains ("a") && cache.count == 1);
}

void test_stale_revisions_are_dropped () {
    var cache = new OculusCraft.LruCache<string> (1000);
    cache.put ("old", "1", 10, 3);
    cache.put ("new", "2", 10, 5);
    cache.drop_older_than (5);
    assert (!cache.contains ("old") && cache.contains ("new"));
    assert (cache.revision_of ("new") == 5);
    cache.clear ();
    assert (cache.count == 0 && cache.size == 0);
}

void test_node_cache_keeps_current_nodes_only () {
    var cache = new OculusCraft.NodeCache (2);
    var red = new Gsk.ColorNode (Gdk.RGBA () { red = 1, green = 0, blue = 0, alpha = 1 }, Graphene.Rect ().init (0, 0, 10, 10));
    cache.put ("a", red, 5);
    assert (cache.get_node ("a", 5) == red);
    assert (cache.get_node ("a", 4) == red);   // built from a newer revision than asked: fine
    assert (cache.get_node ("a", 6) == null);  // stale
    assert (cache.get_node ("nope", 0) == null);
    cache.put ("b", red, 1);
    cache.put ("c", red, 1);                   // over capacity: "a" is the oldest
    assert (cache.get_node ("a", 0) == null && cache.count == 2);
}

void test_paths_cover_their_shapes () {
    Graphene.Rect bounds;
    // A pie wedge for a quarter turn from 12 o'clock to 3 o'clock around (50, 50), radius 40.
    assert (OculusCraft.Paths.wedge (50, 50, 40, 0, 0, Math.PI / 2).get_bounds (out bounds));
    assert (Math.fabs (bounds.origin.x - 50) < 0.5 && Math.fabs (bounds.origin.y - 10) < 0.5);
    assert (Math.fabs (bounds.size.width - 40) < 0.5 && Math.fabs (bounds.size.height - 40) < 0.5);
    // A half ring.
    assert (OculusCraft.Paths.wedge (50, 50, 40, 20, 0, Math.PI).get_bounds (out bounds));
    assert (Math.fabs (bounds.size.width - 40) < 0.5);
    assert (OculusCraft.Paths.circle (10, 10, 5).get_bounds (out bounds));
    assert (Math.fabs (bounds.size.width - 10) < 0.01);
    assert (OculusCraft.Paths.polyline ({ 0, 0, 10, 0, 10, 20 }, true).get_bounds (out bounds));
    assert (bounds.size.width == 10 && bounds.size.height == 20);
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/lru/evicts-oldest", test_evicts_the_oldest);
    Test.add_func ("/nodes/cache", test_node_cache_keeps_current_nodes_only);
    Test.add_func ("/paths/shapes", test_paths_cover_their_shapes);
    Test.add_func ("/lru/lookup-marks-used", test_lookup_marks_as_used);
    Test.add_func ("/lru/peek-does-not-mark-used", test_peek_does_not_mark_as_used);
    Test.add_func ("/lru/replace-and-oversize", test_replace_and_oversize);
    Test.add_func ("/lru/stale", test_stale_revisions_are_dropped);
    return Test.run ();
}
