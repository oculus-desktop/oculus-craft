/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /** A rendered raster as a GPU-uploadable texture, and the document revision it shows. */
    public class Rendered : Object {
        public Gdk.Texture texture { get; set; }
        public uint64 revision { get; set; }
    }

    namespace Raster {
        /**
         * Turns an engine raster (premultiplied RGBA8, `stride` bytes a row) into a texture. The pixels are
         * copied, since the engine's image is freed when the caller's job ends. `GdkTexture` is immutable and
         * thread-safe, so this may run on the engine's worker thread, leaving the main thread only to hand
         * the texture to a widget; GSK uploads it to the GPU once and then composites it as a render node.
         */
        public Gdk.Texture texture (uint8[] pixels, int width, int height, size_t stride) {
            return new Gdk.MemoryTexture (width, height, Gdk.MemoryFormat.R8G8B8A8_PREMULTIPLIED, new Bytes (pixels), stride);
        }
    }

    /**
     * A least-recently-used cache with a budget in bytes, for rendered tiles and thumbnails: off-screen ones
     * are dropped, oldest first, when the budget is exceeded. A tile's key says what it shows (page or slide,
     * tile column and row, zoom bucket), and `drop_older_than` discards the ones a newer revision made stale.
     */
    public class LruCache<V> : Object {
        private class Entry<V> {
            public string key;
            public V value;
            public size_t cost;
            public uint64 revision;
        }

        private HashTable<string, Entry<V>> table = new HashTable<string, Entry<V>> (str_hash, str_equal);
        // Most recently used first.
        private Queue<Entry<V>> order = new Queue<Entry<V>> ();
        private size_t used = 0;

        public size_t budget { get; construct set; }

        /** The number of entries held. */
        public uint count {
            get {
                return table.size ();
            }
        }

        /** The bytes currently held. */
        public size_t size {
            get {
                return used;
            }
        }

        public LruCache (size_t budget) {
            Object (budget: budget);
        }

        /** The value for `key`, marking it as just used; null if absent. */
        public V? lookup (string key) {
            var entry = table.lookup (key);
            if (entry == null) {
                return null;
            }
            order.remove (entry);
            order.push_head (entry);
            return entry.value;
        }

        /** The value for `key` without marking it used (for drawing what is cached, not asking for it). */
        public V? peek (string key) {
            var entry = table.lookup (key);
            return entry != null ? entry.value : null;
        }

        /** True if there is an entry for `key` (without marking it used). */
        public bool contains (string key) {
            return table.contains (key);
        }

        /** The revision stored with `key`, or 0. */
        public uint64 revision_of (string key) {
            var entry = table.lookup (key);
            return entry != null ? entry.revision : 0;
        }

        /** Adds or replaces an entry, then evicts the least recently used until the budget holds. */
        public void put (string key, V value, size_t cost, uint64 revision = 0) {
            remove (key);
            var entry = new Entry<V> () { key = key, value = value, cost = cost, revision = revision };
            table.insert (key, entry);
            order.push_head (entry);
            used += cost;
            // Keep the newest entry even if it alone is over budget.
            while (used > budget && order.get_length () > 1) {
                var oldest = order.pop_tail ();
                table.remove (oldest.key);
                used -= oldest.cost;
            }
        }

        public void remove (string key) {
            var entry = table.lookup (key);
            if (entry != null) {
                order.remove (entry);
                used -= entry.cost;
                table.remove (key);
            }
        }

        /** Drops every entry whose revision is below `revision` (the document changed under it). */
        public void drop_older_than (uint64 revision) {
            var stale = new GenericArray<string> ();
            for (unowned List<Entry<V>>? node = order.head; node != null; node = node.next) {
                if (node.data.revision < revision) {
                    stale.add (node.data.key);
                }
            }
            for (int i = 0; i < stale.length; i++) {
                remove (stale[i]);
            }
        }

        public void clear () {
            table.remove_all ();
            order.clear ();
            used = 0;
        }
    }
}
