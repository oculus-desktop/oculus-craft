/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * Retained GSK render nodes, keyed by what they draw and stamped with the revision they were built from.
     * A widget that paints something costly to describe (a chart, a sparkline, a block of laid-out text) builds
     * its node once, and from then on appends the same node each frame: GSK reuses the uploaded glyphs and
     * geometry, and zooming or scrolling is a transform of the node rather than a rebuild.
     */
    public class NodeCache : Object {
        private LruCache<Gsk.RenderNode> nodes;

        /** `capacity` is how many nodes are kept; the least recently used go first. */
        public NodeCache (uint capacity = 256) {
            nodes = new LruCache<Gsk.RenderNode> (capacity);
        }

        public uint count {
            get {
                return nodes.count;
            }
        }

        /** The node for `key` if it was built from `revision` or later; null if absent or stale. */
        public Gsk.RenderNode? get_node (string key, uint64 revision) {
            if (!nodes.contains (key) || nodes.revision_of (key) < revision) {
                return null;
            }
            return nodes.lookup (key);
        }

        public void put (string key, Gsk.RenderNode node, uint64 revision) {
            nodes.put (key, node, 1, revision);
        }

        public void remove (string key) {
            nodes.remove (key);
        }

        public void clear () {
            nodes.clear ();
        }
    }
}
