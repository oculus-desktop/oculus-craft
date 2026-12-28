project(
    'oculus-craft',
    'vala', 'c', 'cpp',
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
    dependency('marble-9'),
    dependency('json-glib-1.0'),
    dependency('pangocairo'),
    dependency('poppler-glib'),
    dependency('libadwaita-1', version: '>=1.8.0'),
    meson.get_compiler('c').find_library('m'),
]

# The thesaurus: libmythes is C++, behind a small C face that the Vala code binds through vapi/.
add_project_arguments('--vapidir', meson.current_source_dir() / 'vapi', language: 'vala')
# A library of its own, so that valac never sees the `mythes` package name (it has no vapi).
thesaurus_lib = static_library(
    'craft-thesaurus',
    'src/thesaurus/craft-thesaurus.cpp',
    dependencies: [dependency('mythes'), dependency('glib-2.0')],
    pic: true,
)

sources = files(
    'src/Thesaurus.vala',
    'src/ThesaurusDialog.vala',
    'src/Dialogs.vala',
    'src/TemplateChooser.vala',
    'src/WordArt.vala',
    'src/Worker.vala',
    'src/EngineSession.vala',
    'src/Style.vala',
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
    dependencies: deps + [meson.get_compiler('cpp').find_library('mythes-1.2')],
    link_whole: thesaurus_lib,
    include_directories: include_directories('src/thesaurus'),
    vala_args: ['--pkg', 'craft-thesaurus'],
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
    requires: ['gtk4', 'granite-9', 'marble-9', 'json-glib-1.0', 'poppler-glib', 'libadwaita-1'],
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

# Where apps find the release version of their own source (the nearest 27.0-N tag):
#   version = run_command('sh', craft.get_variable('app_version'), meson.project_source_root(), check: true)
app_version = meson.current_source_dir() / 'tools' / 'app-version.sh'
stamp_metainfo = meson.current_source_dir() / 'tools' / 'stamp-metainfo.sh'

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

# The thesaurus reader, and its dialog when there is a display
thesaurus_test = executable(
    'test-thesaurus',
    'test/ThesaurusTest.vala',
    link_with: liboculuscraft,
    include_directories: include_directories('.'),
    dependencies: deps,
    build_by_default: false,
)
test('thesaurus', thesaurus_test, is_parallel: false)

version_test = executable(
    'test-version',
    'test/VersionTest.vala',
    dependencies: [dependency('glib-2.0'), dependency('gobject-2.0')],
    build_by_default: false,
)
test('version', version_test, env: ['CRAFT_TOOLS=' + meson.current_source_dir() / 'tools'])
