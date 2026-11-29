# Themes and custom theme framework

Open **Settings → Appearance**. Select Midnight Mint (original), Ocean, Ember, Amethyst, Paper (light), or High Contrast. Selection is saved on this device, across application restarts and account changes. It does not tune, stop, mute or recreate the player. The default remains Midnight Mint.

## Make and share a theme

1. Choose **Create theme** to start from the active theme, or open a preset's options and choose **Customize a copy**.
2. Name it, choose Dark/Light, edit colors and corner roundness. Color dialogs offer remote-friendly preset swatches and a custom `#RRGGBB` field. The preview changes only inside the editor.
3. **Save and use** adds/selects the custom theme. Cancel leaves appearance unchanged. Invalid combinations show an explanation and cannot be saved; the preview retains the last valid combination.
4. Custom theme options offer Edit, Duplicate and Delete. Deleting the active custom theme restores Midnight Mint. Presets cannot be overwritten/deleted.
5. Any theme's options offer **Copy theme JSON**; desktop also offers **Export theme file**. Android TV uses copy/paste for export because the pinned picker has no Save As API. **Import theme file** or **Paste theme** validates and opens a preview/editor; importing does not apply until Save and use. Imported themes receive fresh local IDs, so a file cannot overwrite another theme or a preset.

There are at most 32 custom themes. Theme files are UTF-8 JSON, at most 64 KiB. macOS grants writes only to the file chosen in the native save dialog (`user-selected.read-write` sandbox entitlement); no broad disk permission is requested. No account information, credentials, provider addresses or viewing history are exported. Themes are data: scripts, remote URLs, images, external fonts and arbitrary widget/layout changes are not supported. TV/desktop sizing and input behavior remain application-owned. Video pixels, its black canvas, white labels and dark playback toolbar keep independent, legible media chrome; app browsing panels, guide, artwork fallbacks, dialogs, menus and settings use the chosen theme.

## Format version 1

Start with [themes/cinema.json](../themes/cinema.json), which is tested by the same import validator as the app:

```json
{
  "format": "cjn-theme",
  "version": 1,
  "name": "Cinema Mint",
  "brightness": "dark",
  "cornerRadius": 18,
  "colors": {
    "background": "#0B1018",
    "surface": "#141C28",
    "panel": "#0F1722",
    "row": "#172130",
    "accent": "#B6F2D6",
    "text": "#F4F7FA",
    "muted": "#B6C0CD",
    "outline": "#75859B",
    "warning": "#FFD080"
  }
}
```

All fields and all nine colors are required. Unknown fields, unknown versions, invalid types, transparent colors and missing roles are rejected. Colors must be opaque six-digit hex. Names are 1–48 characters; brightness is `dark` or `light`; cornerRadius is a finite number from 0 to 24 logical pixels. Selection does not automatically follow the OS or a schedule.

| Role | Use |
| --- | --- |
| background | App canvas and navigation |
| surface | Material surfaces and dialogs |
| panel | Browsing panels over/alongside video |
| row | Channel rows, cards, menus and previews |
| accent | Selection, progress and keyboard/remote focus |
| text | Primary text |
| muted | Secondary text and inactive navigation |
| outline | Borders and scrollbar thumb |
| warning | Actionable notices, errors and validation |

Primary/secondary text, accent and warning require at least **4.5:1** contrast against every base surface and an accent-tinted focus surface. Borders require **3:1** against the base surfaces. Button-label colors are derived from the fill. Disabled states and real video imagery are separate from this palette validation; it is not certification of an entire device's accessibility. All six supplied palettes pass the validator. Rejecting an import or a failed save preserves the last selected theme and saved settings.

## Dart extension points

- `lib/features/themes/theme_definition.dart`: immutable validated `ThemeDefinition`, JSON codec, contrast checks, `material(tv: ...)`, and `ThemeTokens`, a Flutter `ThemeExtension` with copy/lerp support.
- `theme_presets.dart`: stable preset IDs, descriptions and definitions. To add a bundled preset, add a unique `ThemePreset` entry using `ThemeDefinition.create` (or the `_dark` helper in that file). Reserve the `custom-` prefix for local user themes; do not rename existing IDs without a migration.
- `theme_controller.dart`: appearance selection, restore, custom-theme CRUD, a save guard and failure recovery. It has no provider/player dependency.
- `theme_settings.dart`: preset picker, isolated preview/editor, color picker, file import/export and clipboard sharing.

Use semantic colors in new custom widgets, rather than literal app colors:

```dart
final tokens = themeTokens(context);
return Container(
  decoration: BoxDecoration(
    color: tokens.panel,
    borderRadius: BorderRadius.circular(tokens.cornerRadius),
  ),
  child: Text('Programme guide', style: TextStyle(color: tokens.text)),
);
```

Material widgets use `Theme.of(context).colorScheme`; custom browsing widgets use `themeTokens(context)`. Add a new required token only with a new portable format version and a deliberate migration. No runtime Dart/plugin execution is involved.

## Persistence and verification

The existing schema-2 store gains optional `appearance: {version: 1, selected, custom}` data; it does not rename/delete older settings. Portable files contain no selection ID. Corrupt saved definitions are ignored with an actionable warning and a safe preset fallback. Appearance remains separate from account removal. File writes use the existing serialized, atomic store and backup.

```sh
flutter analyze
flutter test test/theme_test.dart --reporter expanded
flutter test --coverage
```

Tests cover format/contrast/resource rejection, supplied/example-theme round trips, real store restart, save failure recovery, invalid saved settings, compact editor/import preview and rejected color edits. TV and desktop widget cases switch every preset and a custom theme while retaining focus (including a deliberately delayed save), scroll, session, player commands and a single surface lifetime. Native MP4/live-HLS checks separately cycle all supplied themes and a custom theme in every player presentation, checking the real media clock, audio/video metadata and one unchanged stream open. See [NATIVE_VERIFICATION.md](NATIVE_VERIFICATION.md) for commands and limitations; a fake player is not native continuity evidence.
