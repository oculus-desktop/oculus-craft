/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Printing: the engine writes the document as a PDF, and GTK prints its pages as vectors through poppler. In a
// sandbox the print dialog and the job go through the print portal.
namespace OculusCraft.Printing {
    /**
     * Prints the PDF at `pdf_path`, then deletes it. The caller has the engine write it (to a file from
     * `temp_path`) because only the app knows how. `app` names the custom paper size, `what` the thing
     * printed in an error ("document", "sheet").
     */
    public async void print (string app, string pdf_path, Gtk.Window parent, string job_name,
                             string what = "document") throws Error {
        var temp = pdf_path;
        Poppler.Document? loaded = null;
        try {
            loaded = new Poppler.Document.from_file (File.new_for_path (temp).get_uri (), null);
        } finally {
            FileUtils.unlink (temp);
        }
        if (loaded == null) {
            throw new IOError.FAILED ("could not prepare the %s".printf (what));
        }
        Poppler.Document pdf = loaded;

        var operation = new Gtk.PrintOperation () {
            job_name = job_name,
            n_pages = pdf.get_n_pages (),
            embed_page_setup = true,
            use_full_page = false
        };
        // Pages keep their own size; the printer's margins are not applied on top of them.
        operation.begin_print.connect (() => operation.n_pages = pdf.get_n_pages ());
        operation.request_page_setup.connect ((ctx, page_nr, setup) => {
            var page = pdf.get_page (page_nr);
            if (page != null) {
                double w, h;
                page.get_size (out w, out h);
                setup.set_orientation (w > h ? Gtk.PageOrientation.LANDSCAPE : Gtk.PageOrientation.PORTRAIT);
                setup.set_paper_size (new Gtk.PaperSize.custom (app, "Page", double.min (w, h), double.max (w, h),
                                                                Gtk.Unit.POINTS));
            }
        });
        operation.draw_page.connect ((ctx, page_nr) => {
            var page = pdf.get_page (page_nr);
            if (page == null) {
                return;
            }
            double w, h;
            page.get_size (out w, out h);
            var cr = ctx.get_cairo_context ();
            var scale = double.min (ctx.get_width () / w, ctx.get_height () / h);
            cr.scale (scale, scale);
            page.render_for_printing (cr);
        });

        // run() usually keeps its own main loop going until the job is done, so "done" can arrive before this
        // method has paused. Resuming it then would run its earlier steps a second time and crash.
        var finished = false;
        var waiting = false;
        Error? failure = null;
        operation.done.connect ((result) => {
            if (result == Gtk.PrintOperationResult.ERROR) {
                try {
                    operation.get_error ();
                } catch (Error e) {
                    failure = e;
                }
            }
            finished = true;
            if (waiting) {
                print.callback ();
            }
        });
        operation.run (Gtk.PrintOperationAction.PRINT_DIALOG, parent);
        if (!finished) {
            waiting = true;
            yield;
        }
        if (failure != null) {
            throw failure;
        }
    }

    /** A fresh file name in the cache folder for an app's print job. */
    public string temp_path (string app) {
        return Path.build_filename (Environment.get_user_cache_dir (), "%s-print-%u.pdf".printf (app, Random.next_int ()));
    }
}
