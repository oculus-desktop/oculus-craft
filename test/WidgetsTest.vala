/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Dialogs, the template and WordArt choosers, the formatting controls, styles and printing, on a real display.
using OculusCraft;

string root;

Gtk.Window host (Gtk.Widget? child = null) {
    var window = new Gtk.Window () { child = child };
    window.present ();
    return window;
}

void test_alert_dialog () {
    var window = host ();
    var dialog = new AlertDialog ("Delete it?", "It cannot be undone.");
    dialog.add_response ("keep", "Keep");
    dialog.add_response ("delete", "Delete");
    dialog.add_response ("archive", "Archive");
    dialog.set_response_appearance ("delete", Appearance.DESTRUCTIVE);
    dialog.set_response_appearance ("archive", Appearance.SUGGESTED);
    dialog.set_response_appearance ("nobody", Appearance.SUGGESTED);
    dialog.default_response = "keep";
    dialog.close_response = "keep";
    dialog.extra_child = new Gtk.CheckButton.with_label ("Also the backup");

    string? got = null;
    dialog.choose.begin (window, null, (obj, res) => got = dialog.choose.end (res));
    var shown_dialog = (Granite.MessageDialog) await_window (typeof (Granite.MessageDialog));
    assert (shown_dialog.transient_for == window && shown_dialog.modal);
    assert (says (shown_dialog, "Delete it?") && says (shown_dialog, "It cannot be undone."));
    assert (dialog.extra_child.is_ancestor (shown_dialog));
    assert (button (shown_dialog, "Delete").has_css_class ("destructive-action"));
    assert (button (shown_dialog, "Archive").has_css_class ("suggested-action"));
    assert (!button (shown_dialog, "Keep").has_css_class ("suggested-action"));
    shown_dialog.response (1);
    wait_until (() => got != null);
    assert (got == "delete");

    // Escape or the close button answers with the close response
    var plain = new AlertDialog ("Just so you know", null);
    plain.add_response ("ok", "OK");
    plain.close_response = "ok";
    got = null;
    plain.choose.begin (null, null, (obj, res) => got = plain.choose.end (res));
    var second = (Granite.MessageDialog) await_window (typeof (Granite.MessageDialog));
    assert (!second.secondary_label.visible);
    second.response (Gtk.ResponseType.DELETE_EVENT);
    wait_until (() => got != null);
    assert (got == "ok");

    // With no close response, dismissing says nothing
    var silent = new AlertDialog ("Quiet", null);
    var answers = 0;
    silent.response.connect (() => answers++);
    silent.present (null);
    answer (typeof (Granite.MessageDialog), Gtk.ResponseType.DELETE_EVENT);
    assert (answers == 0);
    window.destroy ();
}

void test_panel_and_form () {
    var app = new Gtk.Application ("com.oculusdesktop.craft.FormTest", ApplicationFlags.NON_UNIQUE);
    try {
        app.register ();
    } catch (Error e) {
        error ("%s", e.message);
    }
    GLib.Application.set_default (app);
    app.set_accels_for_action ("win.save", { "<Control>s" });
    assert (OculusCraft.Application.accel_tooltip ("win.save", "Save").contains ("Ctrl"));

    var form = new Form ();
    form.section ("File");
    form.shortcut ("Save", "win.save", null);
    form.shortcut ("Unbound", "win.nothing", null);
    form.shortcut ("Copy", null, "<Control>c");
    form.shortcut ("Gesture", null, "Pinch");
    form.shortcut ("Nothing", null, null);
    var entry = new Gtk.Entry ();
    var toggle = new Gtk.Switch ();
    var check = new Gtk.CheckButton.with_label ("Wrap");
    form.row ("Name:", entry);
    form.row ("Live:", toggle);
    form.option (check);
    assert (says (form, "Ctrl+S") && says (form, "Ctrl+C") && says (form, "Pinch"));
    // Text fields fill their column, other controls keep their size
    assert (entry.hexpand && entry.halign == Gtk.Align.FILL);
    assert (!toggle.hexpand && toggle.halign == Gtk.Align.START && check.halign == Gtk.Align.START);
    int column, row, width, height;
    form.query_child (check, out column, out row, out width, out height);
    assert (column == 0 && width == 2);

    var window = host ();
    var applied = 0;
    var panel = new Panel ("Options", form, 500, "Apply");
    panel.applied.connect (() => applied++);
    panel.show_over (window);
    assert (panel.transient_for == window && panel.default_width == 500 && says (panel, "Options"));
    answer (typeof (Panel), Gtk.ResponseType.CANCEL);
    assert (applied == 0);
    var again = new Panel ("Options", new Gtk.Label ("x"), 0, "Apply");
    again.applied.connect (() => applied++);
    again.show_over (null);
    button (again, "Apply").clicked ();
    wait_until (() => applied == 1);

    var info = new Panel ("About", new Gtk.Label ("y"));
    info.show_over (window);
    button (info, "Close").clicked ();
    wait_until (() => !info.visible);
    window.destroy ();
}

void test_template_chooser () {
    var window = host ();
    var empty = new TemplateChooser ();
    var done = false;
    empty.choose.begin (window, (obj, res) => {
        assert (empty.choose.end (res) == null);
        done = true;
    });
    wait_until (() => done);

    var chooser = new TemplateChooser ();
    chooser.title = "New from Template";
    chooser.add ("blank", "Blank", "An empty page");
    var preview = new Gtk.Label ("picture");
    chooser.add ("letter", "Letter", null, preview);

    string? picked = "unset";
    chooser.choose.begin (window, (obj, res) => picked = chooser.choose.end (res));
    var panel = (Panel) await_window (typeof (Panel));
    var list = (Gtk.ListBox) first (panel, typeof (Gtk.ListBox));
    assert (says (panel, "Blank") && says (panel, "An empty page") && says (panel, "Letter"));
    // The preview replaces the icon and is only a picture
    assert (preview.is_ancestor (list) && !((Gtk.Widget) preview.get_parent ()).can_target);
    assert (list.get_selected_row ().get_index () == 0);
    button (panel, "Create").clicked ();
    wait_until (() => picked == "blank");

    // Activating a row accepts it
    var second = new TemplateChooser ();
    second.accept_label = "Use";
    second.add ("a", "A");
    second.add ("b", "B");
    picked = "unset";
    second.choose.begin (window, (obj, res) => picked = second.choose.end (res));
    panel = (Panel) await_window (typeof (Panel));
    list = (Gtk.ListBox) first (panel, typeof (Gtk.ListBox));
    assert (button (panel, "Use") != null);
    list.row_activated (list.get_row_at_index (1));
    wait_until (() => picked == "b");

    var third = new TemplateChooser ();
    third.add ("a", "A");
    picked = "unset";
    third.choose.begin (window, (obj, res) => picked = third.choose.end (res));
    answer (typeof (Panel), Gtk.ResponseType.CANCEL);
    wait_until (() => picked == null);
    window.destroy ();
}

class Chosen : Object {
    public int count = 0;
    public string text;
    public string? style;
    public string? transform;
}

WordArtStyle[] art_styles () {
    var flat = new WordArtStyle ("flat", "Flat");
    flat.fill = "#ff0000";
    flat.italic = true;
    flat.bold = false;
    var rich = new WordArtStyle ("rich", "Rich");
    rich.fill = "#0000ff";
    rich.fill2 = "#00ff00";
    rich.shadow = "#ff00ff";
    rich.outline = "not a colour";
    rich.outline_width = 2;
    return { flat, rich };
}

Panel open_art (Chosen chosen, bool editing, bool with_text, WordArtTransform[] transforms, string initial = "Hello") {
    WordArtDialog.choose (null, "WordArt", art_styles (), transforms, initial, (text, style, transform) => {
        chosen.count++;
        chosen.text = text;
        chosen.style = style;
        chosen.transform = transform;
    }, editing, with_text);
    return (Panel) await_window (typeof (Panel));
}

void apply (Panel panel, Chosen chosen) {
    var before = chosen.count;
    panel.response (Gtk.ResponseType.ACCEPT);
    wait_until (() => chosen.count == before + 1 && shown (typeof (Panel)) == null);
}

void test_word_art () {
    var wave = new WordArtTransform ("wave", "Wave");
    var chosen = new Chosen ();

    var panel = open_art (chosen, false, true, { wave });
    var gallery = (Gtk.FlowBox) first (panel, typeof (Gtk.FlowBox));
    var flat = gallery.get_child_at_index (0).child;
    var rich = gallery.get_child_at_index (1).child;
    assert (flat.tooltip_text == "Flat" && gallery.get_child_at_index (0).is_selected ());
    // Each swatch is drawn the way its style says: fill colour; shadow under a gradient; unknown outline in black
    assert (painted (flat, "#ff0000") > 20);
    assert (painted (flat, "#ff00ff") == 0);
    assert (painted (rich, "#000000") > 20);
    apply (panel, chosen);
    assert (chosen.text == "Hello" && chosen.style == "flat" && chosen.transform == null);

    panel = open_art (chosen, false, true, { wave });
    gallery = (Gtk.FlowBox) first (panel, typeof (Gtk.FlowBox));
    ((Gtk.Entry) first (panel, typeof (Gtk.Entry))).text = "  New words  ";
    gallery.select_child (gallery.get_child_at_index (1));
    ((Gtk.DropDown) first (panel, typeof (Gtk.DropDown))).selected = 1;
    apply (panel, chosen);
    assert (chosen.text == "New words" && chosen.style == "rich" && chosen.transform == "wave");

    // Editing changes nothing unless asked; blank text keeps the old words
    panel = open_art (chosen, true, true, { wave });
    ((Gtk.Entry) first (panel, typeof (Gtk.Entry))).text = "   ";
    apply (panel, chosen);
    assert (chosen.text == "Hello" && chosen.style == null && chosen.transform == null);

    panel = open_art (chosen, true, false, { wave });
    assert (all (panel, typeof (Gtk.Entry)).length == 0);
    ((Gtk.DropDown) first (panel, typeof (Gtk.DropDown))).selected = 1;
    apply (panel, chosen);
    assert (chosen.transform == "none");

    panel = open_art (chosen, true, false, { wave });
    ((Gtk.DropDown) first (panel, typeof (Gtk.DropDown))).selected = 2;
    apply (panel, chosen);
    assert (chosen.transform == "wave");

    panel = open_art (chosen, false, true, {});
    assert (all (panel, typeof (Gtk.DropDown)).length == 0);
    var count = chosen.count;
    panel.response (Gtk.ResponseType.CANCEL);
    wait_until (() => shown (typeof (Panel)) == null);
    assert (chosen.count == count);
}

class Sent : Object {
    public GenericArray<string> commands = new GenericArray<string> ();
    public int done = 0;
    public string take () {
        assert (commands.length == 1);
        var only = commands[0];
        commands.remove_index (0);
        return only;
    }
}

Sent watch (FormatControls controls) {
    var sent = new Sent ();
    controls.command.connect ((name, json) => sent.commands.add (name + " " + (json ?? "-")));
    controls.done.connect (() => sent.done++);
    return sent;
}

void test_format_buttons () {
    var controls = new FormatControls ("quill");
    var sent = watch (controls);
    assert (controls.swatch_class == "quill-swatch");

    var row = controls.wrap_row ();
    var bold = controls.toggle ("format-text-bold-symbolic", "Bold", "win.bold", "format.bold");
    var letter = controls.toggle (null, "Italic", null, "format.italic", "I");
    var own = controls.toggle (null, "Own", null, null);
    var paste = controls.plain ("edit-paste-symbolic", "Paste", "win.paste", "edit.paste", "{}");
    var percent = controls.text_button ("%", "Percent", "format.percent");
    var menu = new Menu ();
    var labelled = controls.menu_button ("Borders", null, null, menu);
    var iconed = controls.menu_button ("Insert", "list-add-symbolic", "Insert things", menu);
    var group = controls.group ();
    group.append (bold);
    group.append (controls.separator ());
    row.append (group);
    row.append (controls.spaced ());
    assert (((Gtk.Label) letter.child).label == "I" && bold.icon_name == "format-text-bold-symbolic");
    assert (labelled.label == "Borders" && labelled.tooltip_text == "Borders" && labelled.menu_model == menu);
    assert (iconed.icon_name == "list-add-symbolic" && iconed.tooltip_text == "Insert things");

    bold.clicked ();
    assert (sent.take () == "format.bold -");
    letter.clicked ();
    assert (sent.take () == "format.italic -");
    own.clicked ();
    paste.clicked ();
    assert (sent.take () == "edit.paste {}");
    percent.clicked ();
    assert (sent.take () == "format.percent -");
    assert (sent.done == 4);
    // Showing the selection's state sends nothing
    controls.syncing = true;
    bold.clicked ();
    controls.syncing = false;
    assert (sent.commands.length == 0);

    var size = controls.size_spin ("format.size");
    size.value = 14;
    assert (sent.take () == "format.size {\"size\":14}");
    controls.syncing = true;
    size.value = 20;
    controls.syncing = false;
    assert (sent.commands.length == 0);

    var align = controls.alignment ({ "left", "right" }, { "a", "b" }, { "Left", "Right" }, { null, null },
                                    { "align.left", "align.right" });
    var left = (Gtk.ToggleButton) align.widget.get_first_child ();
    var right = (Gtk.ToggleButton) left.get_next_sibling ();
    controls.syncing = true;
    align.show ("left");
    controls.syncing = false;
    assert (left.active && !right.active && sent.commands.length == 0);
    right.active = true;
    assert (sent.take () == "align.right -");
    // The active alignment cannot be switched off
    right.active = false;
    assert (right.active && sent.commands.length == 0);

    var rgba = Gdk.RGBA ();
    rgba.parse ("#3689e6");
    assert (FormatControls.hex (rgba) == "3689E6");
    assert (FormatControls.string_params ("name", "a\"b") == "{\"name\":\"a\\\"b\"}");
}

void test_color_button () {
    var controls = new FormatControls ("quill");
    var sent = watch (controls);
    var initial = Gdk.RGBA ();
    initial.parse ("#ff0000");
    var color = controls.color_button ("Text Colour", "format.color", initial);
    var hashed = controls.color_button ("Fill", "cell.fill", initial, true);
    var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
    box.append (color);
    box.append (hashed);
    var window = host (box);

    var apply_button = (Gtk.Button) color.get_first_child ();
    var swatch = apply_button.child;
    assert (painted (swatch, "#ff0000") > 100);
    apply_button.clicked ();
    assert (sent.take () == "format.color {\"color\":\"FF0000\"}");

    var arrow = (Gtk.MenuButton) color.get_last_child ();
    arrow.popup ();
    wait_until (() => arrow.popover.get_mapped ());
    var choice = button (arrow.popover, "#68B723");
    assert (painted (choice.child, "#68B723") > 100);
    choice.clicked ();
    assert (sent.take () == "format.color {\"color\":\"68B723\"}");
    wait_until (() => !arrow.popover.visible);
    // The button now applies, and shows, the colour last picked
    assert (painted (swatch, "#68B723") > 100);
    apply_button.clicked ();
    assert (sent.take () == "format.color {\"color\":\"68B723\"}");
    ((Gtk.Button) hashed.get_first_child ()).clicked ();
    assert (sent.take () == "cell.fill {\"color\":\"#FF0000\"}");

    // Any other colour comes from the colour dialog; cancelling it changes nothing
    button (arrow.popover, "More Colours…").clicked ();
    answer (typeof (Gtk.Dialog), Gtk.ResponseType.CANCEL);
    settle ();
    assert (sent.commands.length == 0);
    button (arrow.popover, "More Colours…").clicked ();
    var dialog = (Gtk.Dialog) await_window (typeof (Gtk.Dialog));
    assert (dialog.title == "Text Colour");
    dialog.response (Gtk.ResponseType.OK);
    wait_until (() => sent.commands.length == 1);
    assert (sent.take () == "format.color {\"color\":\"68B723\"}");
    window.destroy ();
}

void test_font_picker () {
    var controls = new FormatControls ("quill");
    var sent = watch (controls);
    var picker = controls.font_picker ("format.font");
    var window = host (picker.widget);
    var model = (Gtk.StringList) picker.widget.model;

    picker.set_families ({ "Alpha Sans", "Beta Serif", "Gamma Mono" });
    assert (model.get_n_items () == 3 && model.get_string (2) == "Gamma Mono");
    // Filling the list is not a choice
    assert (!controls.syncing && sent.commands.length == 0);
    picker.widget.selected = 1;
    assert (sent.take () == "format.font {\"name\":\"Beta Serif\"}");

    controls.syncing = true;
    picker.show ("Gamma Mono");
    assert (picker.widget.selected == 2);
    // A family the document brought that the list does not have is added
    picker.show ("Delta");
    assert (picker.widget.selected == 3 && model.get_string (3) == "Delta");
    picker.show (null);
    picker.show ("");
    assert (model.get_n_items () == 4);
    controls.syncing = false;
    assert (sent.commands.length == 0);

    var search = (Gtk.SearchEntry) first (picker.widget, typeof (Gtk.SearchEntry));
    var popover = (Gtk.Popover) search.get_ancestor (typeof (Gtk.Popover));
    popover.popup ();
    wait_until (() => popover.get_mapped ());
    search.text = "zzz";
    wait_until (() => says (popover, "No matching fonts") && label (popover, "No matching fonts").visible);
    search.activate ();
    assert (sent.commands.length == 0);
    // A name starting with what was typed beats one that only contains it
    picker.set_families ({ "Old Sans", "Sansation" });
    controls.syncing = true;
    picker.widget.selected = 0;
    controls.syncing = false;
    search.text = "sans";
    wait_until (() => !label (popover, "No matching fonts").visible);
    var done = sent.done;
    search.activate ();
    assert (sent.take () == "format.font {\"name\":\"Sansation\"}" && sent.done > done);
    popover.popup ();
    search.text = "ld s";
    search.activate ();
    assert (sent.take () == "format.font {\"name\":\"Old Sans\"}");

    picker.use_installed ();
    assert (model.get_n_items () > 0);
    for (uint i = 1; i < model.get_n_items (); i++) {
        assert (model.get_string (i - 1).collate (model.get_string (i)) <= 0);
    }
    window.destroy ();
}

Gtk.Label label (Gtk.Widget root, string text) {
    var labels = all (root, typeof (Gtk.Label));
    for (int i = 0; i < labels.length; i++) {
        if (((Gtk.Label) labels[i]).label == text) {
            return (Gtk.Label) labels[i];
        }
    }
    error ("no label %s", text);
}

void test_style_keys () {
    var target = new Gtk.Button.with_label ("cell");
    var menus = 0;
    Style.add_context_menu_keys (target, () => menus++);
    assert (press (target, Gdk.Key.Menu));
    assert (press (target, Gdk.Key.F10, Gdk.ModifierType.SHIFT_MASK));
    assert (!press (target, Gdk.Key.F10) && !press (target, Gdk.Key.a));
    assert (menus == 2);

    var list = new Gtk.ListBox ();
    list.append (new Gtk.Label ("one"));
    list.append (new Gtk.Label ("two"));
    var before = new Gtk.Button.with_label ("before");
    var after = new Gtk.Button.with_label ("after");
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    box.append (before);
    box.append (list);
    box.append (after);
    Style.leave_on_tab (list);
    // Outside a window there is nowhere to go
    assert (!press (list, Gdk.Key.Tab));
    var window = host (box);
    var row = list.get_row_at_index (0);

    row.grab_focus ();
    assert (press (list, Gdk.Key.Tab));
    assert (window.get_focus () == after && list.can_focus);
    row.grab_focus ();
    assert (press (list, Gdk.Key.ISO_Left_Tab));
    assert (window.get_focus () == before);
    row.grab_focus ();
    assert (press (list, Gdk.Key.Tab, Gdk.ModifierType.SHIFT_MASK));
    assert (window.get_focus () == before);
    // Ctrl+Tab and other keys are left alone
    assert (!press (list, Gdk.Key.Tab, Gdk.ModifierType.CONTROL_MASK) && !press (list, Gdk.Key.Down));

    // With nothing further on, it wraps round
    box.remove (after);
    row.grab_focus ();
    assert (press (list, Gdk.Key.Tab));
    assert (window.get_focus () == before);
    window.destroy ();
}

void test_style_load () {
    var brand = new Brand ("#b00020", "#004d40");
    Style.load ("quill", ".craft-app-rule { min-width: 123px; min-height: 77px; }", brand);

    // The app's own rules come along with the shared ones
    var sized = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { halign = Gtk.Align.START, valign = Gtk.Align.START };
    sized.add_css_class ("craft-app-rule");
    var bar = new Gtk.HeaderBar ();
    var window = new Gtk.Window () { child = sized, titlebar = bar, default_width = 400, default_height = 300 };
    window.add_css_class ("oculus-brand");
    window.present ();
    wait_until (() => sized.get_width () == 123 && sized.get_height () == 77);

    var styles = Adw.StyleManager.get_default ();
    styles.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
    assert (painted (bar, "#b00020") > 1000);
    // The shade follows the desktop's choice while running
    styles.color_scheme = Adw.ColorScheme.FORCE_DARK;
    assert (painted (bar, "#004d40") > 1000 && painted (bar, "#b00020") == 0);
    styles.color_scheme = Adw.ColorScheme.DEFAULT;
    window.destroy ();
}

string write_pdf (string name, double width, double height, int pages) {
    var path = Path.build_filename (root, name);
    var surface = new Cairo.PdfSurface (path, width, height);
    var cr = new Cairo.Context (surface);
    for (int i = 0; i < pages; i++) {
        cr.rectangle (10, 10, 50, 50);
        cr.fill ();
        cr.show_page ();
    }
    surface.finish ();
    assert (surface.status () == Cairo.Status.SUCCESS);
    return path;
}

// The print dialog finds its printers after it opens; "Print" means nothing before one is selected.
string print_output;


bool has_printer (Gtk.Window dialog) {
    var printer = Value (typeof (Object));
    dialog.get_property ("selected-printer", ref printer);
    return printer.get_object () != null;
}

// Answers the print dialog; returns what `print` threw.
Error? run_print (string pdf, Gtk.Window window, int response) {
    Error? failure = null;
    var finished = false;
    var answered = false;
    var chosen = false;
    // The print dialog can run a loop of its own inside `print`, so answer it from a source set up beforehand.
    var source = Timeout.add (20, () => {
        var dialog = shown (typeof (Gtk.Dialog));
        if (dialog != null && response == Gtk.ResponseType.OK && !chosen) {
            chosen = true;
            var settings = new Gtk.PrintSettings ();
            settings.set_printer ("Print to File");
            settings.set ("output-file-format", "pdf");
            settings.set ("output-uri", File.new_for_path (print_output).get_uri ());
            dialog.set_property ("print-settings", settings);
        }
        if (dialog != null && !answered && (response != Gtk.ResponseType.OK || has_printer (dialog))) {
            answered = true;
            ((Gtk.Dialog) dialog).response (response);
        }
        return Source.CONTINUE;
    });
    Printing.print.begin ("quill", pdf, window, "Job", "sheet", (obj, res) => {
        try {
            Printing.print.end (res);
        } catch (Error e) {
            failure = e;
        }
        finished = true;
    });
    wait_until (() => finished);
    Source.remove (source);
    return failure;
}

void test_printing () {
    var path = Printing.temp_path ("quill");
    assert (path.has_prefix (Environment.get_user_cache_dir ()) && path.has_suffix (".pdf"));
    assert (path != Printing.temp_path ("quill"));

    // Only the print-to-file backend, so nothing can reach a real printer
    Gtk.Settings.get_default ().gtk_print_backends = "file";
    var window = host ();
    // Something that is not a PDF fails, and is deleted all the same
    var broken = Path.build_filename (root, "broken.pdf");
    try {
        FileUtils.set_contents (broken, "not a pdf");
    } catch (Error e) {
        error ("%s", e.message);
    }
    assert (run_print (broken, window, Gtk.ResponseType.CANCEL) != null);
    assert (!FileUtils.test (broken, FileTest.EXISTS));

    var cancelled = write_pdf ("cancel.pdf", 200, 300, 1);
    assert (run_print (cancelled, window, Gtk.ResponseType.CANCEL) == null);
    assert (!FileUtils.test (cancelled, FileTest.EXISTS));

    var printed = write_pdf ("job.pdf", 400, 200, 2);
    print_output = Path.build_filename (root, "printed.pdf");
    assert (run_print (printed, window, Gtk.ResponseType.OK) == null);
    assert (!FileUtils.test (printed, FileTest.EXISTS));
    wait_until (() => FileUtils.test (print_output, FileTest.EXISTS));
    try {
        var result = new Poppler.Document.from_file (File.new_for_path (print_output).get_uri (), null);
        assert (result.get_n_pages () == 2);
        double w, h;
        result.get_page (0).get_size (out w, out h);
        // Pages keep their own size and orientation
        assert (Math.fabs (w - 400) < 1 && Math.fabs (h - 200) < 1);
    } catch (Error e) {
        error ("%s", e.message);
    }
    window.destroy ();
}

void test_raster_and_nodes () {
    uint8[] pixels = { 255, 0, 0, 255, 0, 255, 0, 255 };
    var texture = Raster.texture (pixels, 2, 1, 8);
    assert (texture.width == 2 && texture.height == 1);

    var cache = new NodeCache (2);
    var snapshot = new Gtk.Snapshot ();
    snapshot.append_color ({ 1, 0, 0, 1 }, { { 0, 0 }, { 4, 4 } });
    var node = snapshot.free_to_node ();
    cache.put ("chart", node, 5);
    assert (cache.count == 1 && cache.get_node ("chart", 5) == node);
    // Stale or absent is nothing
    assert (cache.get_node ("chart", 6) == null && cache.get_node ("other", 0) == null);
    cache.remove ("chart");
    assert (cache.count == 0);
    cache.put ("a", node, 1);
    cache.put ("b", node, 1);
    cache.put ("c", node, 1);
    assert (cache.count == 2 && cache.get_node ("a", 1) == null);
    cache.clear ();
    assert (cache.count == 0);
}

int main (string[] args) {
    root = private_folders ();
    if (!Gtk.init_check ()) {
        return 77;
    }
    Granite.init ();
    Adw.init ();
    Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
    Test.add_func ("/widgets/alert-dialog", test_alert_dialog);
    Test.add_func ("/widgets/panel-and-form", test_panel_and_form);
    Test.add_func ("/widgets/template-chooser", test_template_chooser);
    Test.add_func ("/widgets/word-art", test_word_art);
    Test.add_func ("/widgets/format-buttons", test_format_buttons);
    Test.add_func ("/widgets/color-button", test_color_button);
    Test.add_func ("/widgets/font-picker", test_font_picker);
    Test.add_func ("/widgets/style-keys", test_style_keys);
    Test.add_func ("/widgets/style-load", test_style_load);
    Test.add_func ("/widgets/printing", test_printing);
    Test.add_func ("/widgets/raster-and-nodes", test_raster_and_nodes);
    return Test.run ();
}
