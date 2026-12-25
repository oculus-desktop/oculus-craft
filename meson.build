project(
    'oculus-craft',
    'vala', 'c',
    version: '0.1.0',
    license: 'GPL-3.0-or-later',
    meson_version: '>=0.58.0'
)

# Version 1 of the ABI. Bump `soversion` (and the vapi/pc names) only for a breaking change.
api_version = '1'

# Strings here use the application's default text domain (dgettext (null, …)), so each app's own catalog translates them.
add_project_arguments('-DGETTEXT_PACKAGE="oculus-craft"', language: 'c')

deps = [
    dependency('glib-2.0'),
    dependency('gobject-2.0'),
    dependency('gio-2.0'),
    dependency('gtk4'),
    dependency('granite-9'),
    dependency('json-glib-1.0'),
    dependency('pangocairo'),
    dependency('poppler-glib'),
    dependency('libadwaita-1', version: '>=1.8.0'),
    meson.get_compiler('c').find_library('m'),
]

sources = files(
    'src/Dialogs.vala',
    'src/TemplateChooser.vala',
    'src/WordArt.vala',
    'src/Worker.vala',
    'src/EngineSession.vala',
    'src/Style.vala',
    'src/Brand.vala',
    'src/ZoomControl.vala',
    'src/StatusBar.vala',
    'src/Raster.vala',
    'src/NodeCache.vala',
    'src/Paths.vala',
    'src/Recovery.vala',
    'src/Printing.vala',
    'src/AppWindow.vala',
    'src/FindBar.vala',
    'src/FormatControls.vala',
    'src/DocumentWindow.vala',
    'src/Application.vala',
)

liboculuscraft = library(
    'oculuscraft',
    sources,
    dependencies: deps,
    version: '1.0.0',
    soversion: api_version,
    vala_header: 'oculuscraft.h',
    vala_vapi: 'oculuscraft-@0@.vapi'.format(api_version),
    vala_gir: 'OculusCraft-@0@.gir'.format(api_version),
    install: true,
    install_dir: [true, get_option('includedir') / 'oculuscraft-@0@'.format(api_version), get_option('datadir') / 'vala' / 'vapi', true],
)

import('pkgconfig').generate(
    liboculuscraft,
    name: 'oculuscraft-@0@'.format(api_version),
    description: 'Shared GTK4 and Granite code for the Oculus Desktop office applications',
    subdirs: 'oculuscraft-@0@'.format(api_version),
    requires: ['gtk4', 'granite-9', 'json-glib-1.0', 'poppler-glib', 'libadwaita-1'],
)

# For use as a meson subproject (see the consuming apps' meson.build):
#   craft = subproject('oculus-craft')
#   add_project_arguments('--vapidir', craft.get_variable('oculuscraft_vapidir'), '--pkg', 'oculuscraft-1', language: 'vala')
# The generated vapi lives in this build directory, and the library is linked through the dependency.
oculuscraft_vapidir = meson.current_build_dir()
oculuscraft_dep = declare_dependency(
    link_with: liboculuscraft,
    include_directories: include_directories('.'),
    dependencies: deps,
)

# Pure tests: no display needed.
brand_test = executable(
    'test-brand',
    'test/BrandTest.vala',
    'src/Brand.vala',
    dependencies: [dependency('glib-2.0'), dependency('gobject-2.0'), meson.get_compiler('c').find_library('m')],
    build_by_default: false,
)
test('brand', brand_test)

# The cache sits in Raster.vala beside the texture helper; the test links only what it needs.
raster_test = executable(
    'test-raster',
    'test/RasterTest.vala',
    'src/Raster.vala',
    'src/NodeCache.vala',
    'src/Paths.vala',
    dependencies: [dependency('glib-2.0'), dependency('gobject-2.0'), dependency('gdk-pixbuf-2.0'), dependency('gtk4'), meson.get_compiler('c').find_library('m')],
    build_by_default: false,
)
test('raster', raster_test)

# Recovery files, the engine thread and the shared widgets, through the library itself
toolkit_test = executable(
    'test-toolkit',
    'test/ToolkitTest.vala',
    link_with: liboculuscraft,
    include_directories: include_directories('.'),
    dependencies: deps,
    build_by_default: false,
)
test('toolkit', toolkit_test)

# Dialogs, controls, styles and printing on a display; exits 77 without one
widgets_test = executable(
    'test-widgets',
    'test/Support.vala',
    'test/WidgetsTest.vala',
    link_with: liboculuscraft,
    include_directories: include_directories('.'),
    dependencies: deps,
    build_by_default: false,
)
# One display, one keyboard focus: the display tests do not run side by side
test('widgets', widgets_test, is_parallel: false)

# The document window and application lifecycle, on a private session bus; exits 77 without a display or dbus-daemon
window_test = executable(
    'test-window',
    'test/Support.vala',
    'test/WindowTest.vala',
    link_with: liboculuscraft,
    include_directories: include_directories('.'),
    dependencies: deps,
    build_by_default: false,
)
# Choosers and autosave make this take about half a minute
test('window', window_test, timeout: 120, is_parallel: false)
