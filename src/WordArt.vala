/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

namespace OculusCraft {
    /** One entry of an app's WordArt gallery: how it looks in the preview, and the id the engine knows it by. */
    public class WordArtStyle : Object {
        public string id { get; construct; }
        public string name { get; construct; }
        /** Text fill as #rrggbb; with `fill2` the fill runs from `fill` (top) to `fill2` (bottom). */
        public string fill { get; set; default = "#1f2937"; }
        public string? fill2 { get; set; default = null; }
        /** Outline colour and width in points; no outline when null. */
        public string? outline { get; set; default = null; }
        public double outline_width { get; set; default = 1; }
        /** Drop-shadow colour; no shadow when null. */
        public string? shadow { get; set; default = null; }
        public bool bold { get; set; default = true; }
        public bool italic { get; set; default = false; }

        public WordArtStyle (string id, string name) {
            Object (id: id, name: name);
        }
    }

    /** A text warp (Transform) the engine offers: the id it takes and the name shown. */
    public class WordArtTransform : Object {
        public string id { get; construct; }
        public string name { get; construct; }

        public WordArtTransform (string id, string name) {
            Object (id: id, name: name);
        }
    }

    /**
 * What the dialog chose. `style_id` is null when editing and the current style was kept. `transform_id` is null for
 * no transform (inserting) or no change (editing), and "none" when editing and the text was straightened.
 */
public delegate void WordArtChosen (string text, string? style_id, string? transform_id);

    /** A style's swatch: "Abc" drawn the way the style says. */
    private class WordArtSwatch : Gtk.DrawingArea {
        private WordArtStyle style;
        private string sample;

        public WordArtSwatch (WordArtStyle style, string sample) {
            this.style = style;
            this.sample = sample;
            content_width = 76;
            content_height = 52;
            set_draw_func (draw);
        }

        private static void set_source (Cairo.Context cr, string hex, double alpha = 1) {
            var c = Gdk.RGBA ();
            if (!c.parse (hex)) {
                c.parse ("#000000");
            }
            cr.set_source_rgba (c.red, c.green, c.blue, alpha);
        }

        private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
            var layout = area.create_pango_layout (sample);
            var font = new Pango.FontDescription ();
            font.set_weight (style.bold ? Pango.Weight.BOLD : Pango.Weight.NORMAL);
            font.set_style (style.italic ? Pango.Style.ITALIC : Pango.Style.NORMAL);
            font.set_absolute_size (30 * Pango.SCALE);
            layout.set_font_description (font);
            int w, h;
            layout.get_pixel_size (out w, out h);
            cr.translate ((width - w) / 2, (height - h) / 2);
            if (style.shadow != null) {
                cr.save ();
                cr.translate (2, 2);
                set_source (cr, style.shadow, 0.7);
                Pango.cairo_show_layout (cr, layout);
                cr.restore ();
            }
            if (style.fill2 != null) {
                // Filling the glyph outlines takes a gradient, which show_layout would flatten.
                var gradient = new Cairo.Pattern.linear (0, 0, 0, h);
                var top = Gdk.RGBA ();
                var bottom = Gdk.RGBA ();
                top.parse (style.fill);
                bottom.parse (style.fill2);
                gradient.add_color_stop_rgb (0, top.red, top.green, top.blue);
                gradient.add_color_stop_rgb (1, bottom.red, bottom.green, bottom.blue);
                cr.set_source (gradient);
                Pango.cairo_layout_path (cr, layout);
                cr.fill ();
            } else {
                set_source (cr, style.fill);
                Pango.cairo_show_layout (cr, layout);
            }
            if (style.outline != null) {
                set_source (cr, style.outline);
                cr.set_line_width (style.outline_width);
                cr.set_line_join (Cairo.LineJoin.ROUND);
                Pango.cairo_layout_path (cr, layout);
                cr.stroke ();
            }
        }
    }

    /**
     * Insert › WordArt and Format WordArt, the same in both apps: type the text, pick a style from the gallery and,
     * where the engine has text warps, a transform. The app supplies the styles and what to run with the choice.
     * When `editing`, no style starts selected (nothing is changed unless one is picked) and the transform list
     * starts with "Keep" and offers "None" to straighten; `with_text` false hides the text field.
     */
    public class WordArtDialog : Object {
        public static void choose (Gtk.Widget? parent, string title, owned WordArtStyle[] styles, owned WordArtTransform[] transforms,
                                   string initial_text, owned WordArtChosen done, bool editing = false, bool with_text = true,
                                   string? apply_label = null) {
            var entry = new Gtk.Entry () { text = initial_text, hexpand = true, activates_default = true };
            entry.update_property (Gtk.AccessibleProperty.LABEL, GLib.dgettext (null, N_ ("WordArt text")), -1);

            var gallery = new Gtk.FlowBox () {
                selection_mode = Gtk.SelectionMode.SINGLE,
                max_children_per_line = 5,
                min_children_per_line = 3,
                homogeneous = true,
                row_spacing = 4,
                column_spacing = 4
            };
            Style.leave_on_tab (gallery);
            gallery.update_property (Gtk.AccessibleProperty.LABEL, GLib.dgettext (null, N_ ("WordArt styles")), -1);
            foreach (var style in styles) {
                var swatch = new WordArtSwatch (style, GLib.dgettext (null, N_ ("Abc")));
                swatch.tooltip_text = style.name;
                swatch.update_property (Gtk.AccessibleProperty.LABEL, style.name, -1);
                gallery.append (swatch);
            }
            if (styles.length > 0 && !editing) {
                gallery.select_child (gallery.get_child_at_index (0));
            }
            var frame = new Gtk.ScrolledWindow () {
                child = gallery,
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                min_content_height = 120,
                max_content_height = 220,
                propagate_natural_height = true,
                width_request = 420
            };

            // The panel is destroyed before `applied` fires, so keep what was chosen instead of reading widgets then.
            var typed = initial_text;
            var picked_style = editing ? -1 : 0;
            var picked_warp = 0;
            entry.changed.connect (() => { typed = entry.text; });
            gallery.selected_children_changed.connect (() => {
                var picked = gallery.get_selected_children ();
                if (picked != null) {
                    picked_style = picked.data.get_index ();
                }
            });

            Gtk.DropDown? warp = null;
            var form = new Form ();
            if (with_text) {
                form.section (GLib.dgettext (null, N_ ("Text")));
                form.row (GLib.dgettext (null, N_ ("Text:")), entry);
            }
            form.section (GLib.dgettext (null, N_ ("Style")));
            form.option (frame);
            if (transforms.length > 0) {
                var names = new Gtk.StringList (null);
                if (editing) {
                    names.append (GLib.dgettext (null, N_ ("Keep")));
                }
                names.append (GLib.dgettext (null, N_ ("None")));
                foreach (var t in transforms) {
                    names.append (t.name);
                }
                warp = new Gtk.DropDown (names, null);
                warp.update_property (Gtk.AccessibleProperty.LABEL, GLib.dgettext (null, N_ ("Text transform")), -1);
                warp.notify["selected"].connect (() => { picked_warp = (int) warp.selected; });
                form.row (GLib.dgettext (null, N_ ("Transform:")), warp);
            }

            var panel = new Panel (title, form, 0, apply_label ?? GLib.dgettext (null, N_ ("Insert")));
            panel.applied.connect (() => {
                var text = typed.strip ();
                // Editing lists "Keep" then "None" before the transforms; inserting lists only "None".
                var lead = editing ? 2 : 1;
                string? transform = null;
                if (picked_warp >= lead) {
                    transform = transforms[picked_warp - lead].id;
                } else if (editing && picked_warp == 1) {
                    transform = "none";
                }
                done (text == "" ? initial_text : text, picked_style >= 0 ? styles[picked_style].id : null, transform);
            });
            panel.show_over (parent);
            if (with_text) {
                entry.grab_focus ();
            }
        }
    }
}
