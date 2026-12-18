/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft.Paths {
    private const double ARC_STEP = Math.PI / 48.0;

    /** A line through `xy` (x0, y0, x1, y1, ...), closed into a polygon if `close`. */
    public Gsk.Path polyline (double[] xy, bool close = false) {
        var builder = new Gsk.PathBuilder ();
        for (int i = 0; i + 1 < xy.length; i += 2) {
            if (i == 0) {
                builder.move_to ((float) xy[0], (float) xy[1]);
            } else {
                builder.line_to ((float) xy[i], (float) xy[i + 1]);
            }
        }
        if (close) {
            builder.close ();
        }
        return builder.to_path ();
    }

    /**
     * A pie wedge, or a ring segment if `inner` > 0, between angles `a0` and `a1` in radians measured
     * clockwise from 12 o'clock (as chart instructions give them).
     */
    public Gsk.Path wedge (double cx, double cy, double outer, double inner, double a0, double a1) {
        var builder = new Gsk.PathBuilder ();
        arc (builder, cx, cy, outer, a0, a1, true);
        if (inner > 0) {
            arc (builder, cx, cy, inner, a1, a0, false);
        } else {
            builder.line_to ((float) cx, (float) cy);
        }
        builder.close ();
        return builder.to_path ();
    }

    /** A full circle. */
    public Gsk.Path circle (double cx, double cy, double radius) {
        var builder = new Gsk.PathBuilder ();
        builder.add_circle (Graphene.Point ().init ((float) cx, (float) cy), (float) radius);
        return builder.to_path ();
    }

    /** A rectangle. */
    public Gsk.Path rectangle (double x, double y, double w, double h) {
        var builder = new Gsk.PathBuilder ();
        builder.add_rect (Graphene.Rect ().init ((float) x, (float) y, (float) w, (float) h));
        return builder.to_path ();
    }

    // Adds an arc as short chords, starting a new contour if `begin` and otherwise continuing from the
    // current point. At 48 steps a half turn the chords are within a tenth of a pixel on a 100 px radius.
    private void arc (Gsk.PathBuilder builder, double cx, double cy, double r, double from, double to, bool begin) {
        double sweep = to - from;
        int steps = int.max (1, (int) Math.ceil (Math.fabs (sweep) / ARC_STEP));
        for (int i = 0; i <= steps; i++) {
            double a = from + sweep * i / steps - Math.PI / 2;
            float x = (float) (cx + r * Math.cos (a));
            float y = (float) (cy + r * Math.sin (a));
            if (i == 0 && begin) {
                builder.move_to (x, y);
            } else {
                builder.line_to (x, y);
            }
        }
    }

    /** Fills `path` with `color` into the snapshot. */
    public void fill (Gtk.Snapshot snapshot, Gsk.Path path, Gdk.RGBA color) {
        snapshot.append_fill (path, Gsk.FillRule.WINDING, color);
    }

    /** Strokes `path`; a `dash` of true draws the dashed line charts use for guides. */
    public void stroke (Gtk.Snapshot snapshot, Gsk.Path path, Gdk.RGBA color, double width, bool dash = false) {
        var stroke = new Gsk.Stroke ((float) width);
        if (dash) {
            stroke.set_dash ({ 4.0f, 3.0f });
        }
        snapshot.append_stroke (path, stroke, color);
    }
}
