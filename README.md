# oculus-craft

`liboculuscraft.so.1`: Vala/GTK4/Granite code shared by Quill and Cellmere (Oculus Desktop's word processor and spreadsheet).
GPL-3.0-or-later.

Vala (`liboculuscraft.so.1`):

- `OculusCraft.AlertDialog`, `Panel`, `Form`, `Appearance`: elementary-style dialogs on Granite.
- `TemplateChooser`: the New from Template list, with optional previews.
- `Thesaurus` and `ThesaurusDialog`: synonyms from MyThes data through libmythes. The app finds the word and
  replaces it.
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

## App versions

Office apps are versioned `27.0-N`, from the tag CI puts on each release; nobody writes the number. An app's
`meson.build` runs `tools/app-version.sh` (the `app_version` variable) for `Config.VERSION`, and stamps its metainfo
with `tools/stamp-metainfo.sh` (`stamp_metainfo`), which fills `@VERSION@` and `@DATE@` in the newest `<release>`.
When adding the next release's notes, replace the placeholders of the previous entry with the tag it shipped as.
