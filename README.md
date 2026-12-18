# oculus-craft

`liboculuscraft.so.1`: Vala/GTK4/Granite code shared by Quill and Cellmere (Oculus Desktop's word processor and spreadsheet).
GPL-3.0-or-later.

Vala (`liboculuscraft.so.1`):

- `OculusCraft.AlertDialog`, `Panel`, `Form`, `Appearance`: elementary-style dialogs on Granite.
- `TemplateChooser`: the New from Template list, with optional previews.
- `Application` and `AppWindow`: the shared app skeleton (`--new-document`, quit, window lookup that reuses a window still on its welcome screen, recovery offered once the window is placed, several files at once).
- `Recovery`: crash-recovery copies under the app's data folder, parameterised by app folder and file kinds.
- `Printing`: print a PDF the engine wrote, through poppler and the print portal.
- `Worker` and `EngineSession`: the single engine thread behind each app's async session facade, and the base class that owns it (plus a JSON parse helper).
- `Style`: loads the app's CSS with the shared rules (the round colour swatch) first.

Rust (`rust/`, crate `oculus-craft-ffi`, engine-agnostic): C-string, JSON-argument and panic helpers for a C-ABI bridge, and `portal` (saving to online accounts through the document portal).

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
