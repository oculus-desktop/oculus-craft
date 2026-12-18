# oculus-craft

`liboculuscraft.so.1`: Vala/GTK4/Granite code shared by Quill and Cellmere (Oculus Desktop's word processor and spreadsheet).
GPL-3.0-or-later.

Today: `OculusCraft.AlertDialog`, `Panel`, `Form`, `Appearance` (elementary-style dialogs on Granite) and `TemplateChooser` (the New from Template list).
Next, in order: Recovery (parameterised by app id and file kinds), Printing (parameterised by a "write a PDF" callback),
the Application skeleton (actions, quit, new-document, window lookup), then session/result plumbing and the Rust FFI helpers.

Strings use the application's own text domain (`dgettext (null, …)`), so each app's catalog translates them.

## Using it

Apps build it as a meson subproject (`subprojects/oculus-craft`, a symlink to a sibling checkout in development, a source
in the Flatpak manifest):

```
oculuscraft_proj = subproject('oculus-craft')
oculuscraft_dep = oculuscraft_proj.get_variable('oculuscraft_dep')
add_project_arguments('--vapidir', oculuscraft_proj.get_variable('oculuscraft_vapidir'), language: 'vala')
# and, on targets that compile Vala against it: vala_args: ['--pkg', 'oculuscraft-1']
```

A system install (`meson install`) also ships the headers, `oculuscraft-1.vapi`, a GIR and `oculuscraft-1.pc`.

Breaking API changes bump the soversion, the vapi and the pkg-config name together.
