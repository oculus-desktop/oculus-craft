/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /** Creates the handle; runs on the worker thread. */
    public delegate Object WorkerCreate ();
    public delegate void WorkerJob (Object handle);

    private class WorkItem {
        public WorkerJob? func;
        public bool quit;

        public WorkItem (owned WorkerJob? func, bool quit = false) {
            this.func = (owned) func;
            this.quit = quit;
        }
    }

    /**
     * One dedicated thread that creates, uses and frees a non-thread-safe handle (an engine session), so a
     * long layout or recalculation never freezes the window. Everything else queues jobs for it with `submit`
     * and gets results back on the main loop (a job ends with `Idle.add ((owned) resume)`).
     *
     * The handle is a GObject, freed on the worker thread when it stops. The engines' own handles are compact
     * classes, which Vala cannot pass around generically, so an app wraps its handle in a small GObject.
     */
    public class Worker : Object {
        private AsyncQueue<WorkItem> queue = new AsyncQueue<WorkItem> ();
        private Thread<void*>? thread;
        private WorkerCreate create;

        public Worker (string name, owned WorkerCreate create) {
            this.create = (owned) create;
            thread = new Thread<void*> (name, run);
        }

        private void* run () {
            // Created, used and freed on this thread only.
            var handle = create ();
            while (true) {
                var item = queue.pop ();
                if (item.quit) {
                    break;
                }
                item.func (handle);
            }
            return null;
        }

        /** Queues `func` to run on the worker thread, after everything queued before it. */
        public void submit (owned WorkerJob func) {
            queue.push (new WorkItem ((owned) func));
        }

        /** Stops the thread after the queued jobs. Dispose does this as well. */
        public void stop () {
            if (thread != null) {
                queue.push (new WorkItem (null, true));
                thread.join ();
                thread = null;
            }
        }

        public override void dispose () {
            stop ();
            base.dispose ();
        }
    }
}
