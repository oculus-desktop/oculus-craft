/*
 * Copyright 2026 Oculus Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Pure arithmetic: no display needed. Every app's brand pair must keep readable header bar text.
void test_known_ratios () {
    assert (Math.fabs (OculusCraft.Brand.contrast ("#000000", "#ffffff") - 21.0) < 0.01);
    assert (Math.fabs (OculusCraft.Brand.contrast ("#ffffff", "#ffffff") - 1.0) < 0.001);
}

void test_text_follows_the_background () {
    assert (OculusCraft.Brand.text_on ("#6cc18f") == "#1a1a1a");
    assert (OculusCraft.Brand.text_on ("#185c37") == "#ffffff");
}

void test_app_brands_are_readable () {
    // The header bar pairs. Quill's light shade is a little deeper than its AppStream <branding> (#4a7bd0
    // reaches only 4.17:1 with white); the others match theirs.
    var brands = new OculusCraft.Brand[] {
        new OculusCraft.Brand ("#426fc2", "#2b579a"),  // Quill
        new OculusCraft.Brand ("#6cc18f", "#185c37"),  // Cellmere
        new OculusCraft.Brand ("#cf4033", "#8f2a22"),  // Lectern
    };
    foreach (var brand in brands) {
        if (!brand.is_readable ()) {
            Test.fail_printf ("%s / %s: %.2f and %.2f", brand.light, brand.dark,
                OculusCraft.Brand.text_contrast (brand.light), OculusCraft.Brand.text_contrast (brand.dark));
        }
    }
}

void test_css_names_the_colour () {
    var css = new OculusCraft.Brand ("#cf4033", "#8f2a22").css (true);
    assert (css.contains ("@define-color color_primary #8f2a22;"));
    assert (css.contains ("color: #ffffff"));
}

int main (string[] args) {
    Test.init (ref args);
    Test.add_func ("/brand/ratios", test_known_ratios);
    Test.add_func ("/brand/text", test_text_follows_the_background);
    Test.add_func ("/brand/apps-readable", test_app_brands_are_readable);
    Test.add_func ("/brand/css", test_css_names_the_colour);
    return Test.run ();
}
