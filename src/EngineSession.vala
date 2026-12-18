/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /**
     * The base of an app's async facade over its Rust engine. The engine session is not thread-safe, and layout,
     * recalculation or rasterising can take long enough to freeze the UI, so one dedicated `Worker` thread
     * creates, uses and frees it; every other thread queues jobs and gets results back on the main loop:
     *
     * {{{
     * public async Result open (string path) {
     *     Result? result = null;
     *     yield run_on_worker ((handle) => {
     *         result = collect (((Handle) handle).engine, ((Handle) handle).engine.open (path));
     *     });
     *     return result;
     * }
     * }}}
     *
     * A subclass passes the handle's factory to the constructor (the handle is wrapped in a small GObject, since
     * the engines' own handles are compact classes) and unwraps it in its own typed `submit`.
     */
    public abstract class EngineSession : Object {
        protected Worker worker;

        protected EngineSession (string thread_name, owned WorkerCreate create) {
            worker = new Worker (thread_name, (owned) create);
        }

        /**
         * Runs `job` on the worker thread with the handle and resumes the caller on the main loop when it is done.
         * Results go out through variables the closure captures.
         */
        protected async void run_on_worker (owned WorkerJob job) {
            SourceFunc resume = run_on_worker.callback;
            worker.submit ((handle) => {
                job (handle);
                Idle.add ((owned) resume);
            });
            yield;
        }

        /** The JSON in `text`, or null for null, empty or invalid text (invalid text is logged). */
        public static Json.Node? parse (string? text) {
            if (text == null) {
                return null;
            }
            try {
                var parser = new Json.Parser ();
                parser.load_from_data (text);
                return parser.steal_root ();
            } catch (Error e) {
                warning ("Engine reply: %s", e.message);
                return null;
            }
        }
    }
}
