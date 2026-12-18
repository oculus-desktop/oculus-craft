/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * Crash recovery. While a document has unsaved changes a window keeps a copy of it, and a small
     * description of it, under the app's data folder. A clean save or close removes both; whatever is
     * left over when the app starts belongs to a session that did not finish, and is offered back.
     *
     * `extensions` are the file kinds a copy can have (Quill: docx; Cellmere: xlsx, and xlsm for a
     * workbook with macros). `document_path` takes the index of the kind.
     */
    public class Recovery : Object {
        public struct Entry {
            public string id;
            public string name;
            /** The copy to open. */
            public string path;
        }

        public string app_dir { get; construct; }
        public string default_name { get; construct; }
        private string[] extensions;

        /** `app_dir` is the folder name under the user data directory; `default_name` titles an unnamed entry. */
        public Recovery (string app_dir, string default_name, string[] extensions) {
            Object (app_dir: app_dir, default_name: default_name);
            this.extensions = extensions;
        }

        public string folder () {
            var dir = Path.build_filename (Environment.get_user_data_dir (), app_dir, "recovery");
            DirUtils.create_with_parents (dir, 0700);
            return dir;
        }

        public string new_id () {
            return "%lld-%08x".printf (get_real_time () / 1000000, Random.next_int ());
        }

        public string document_path (string id, int kind = 0) {
            return Path.build_filename (folder (), "%s.%s".printf (id, extensions[kind]));
        }

        private string info_path (string id) {
            return Path.build_filename (folder (), id + ".json");
        }

        public void write_info (string id, string name) {
            var b = new Json.Builder ();
            b.begin_object ().set_member_name ("name").add_string_value (name).end_object ();
            try {
                FileUtils.set_contents (info_path (id), Json.to_string (b.get_root (), false));
            } catch (Error e) {
                warning ("Recovery info: %s", e.message);
            }
        }

        public void discard (string id) {
            for (int i = 0; i < extensions.length; i++) {
                FileUtils.unlink (document_path (id, i));
            }
            FileUtils.unlink (info_path (id));
        }

        /** Documents left behind by sessions that did not finish; a later kind wins when several copies exist. */
        public Entry[] pending () {
            Entry[] found = {};
            try {
                var dir = Dir.open (folder ());
                string? file;
                while ((file = dir.read_name ()) != null) {
                    if (!file.has_suffix (".json")) {
                        continue;
                    }
                    var id = file.substring (0, file.length - 5);
                    string? path = null;
                    for (int i = extensions.length - 1; i >= 0 && path == null; i--) {
                        if (FileUtils.test (document_path (id, i), FileTest.EXISTS)) {
                            path = document_path (id, i);
                        }
                    }
                    if (path == null) {
                        FileUtils.unlink (info_path (id));
                        continue;
                    }
                    var name = default_name;
                    try {
                        var parser = new Json.Parser ();
                        parser.load_from_file (info_path (id));
                        name = parser.get_root ().get_object ().get_string_member_with_default ("name", name);
                    } catch (Error e) {
                        debug ("Recovery info unreadable: %s", e.message);
                    }
                    found += Entry () { id = id, name = name, path = path };
                }
            } catch (Error e) {
                debug ("Recovery folder: %s", e.message);
            }
            return found;
        }
    }
}
