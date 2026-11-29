# Bundled typography

The UI uses unmodified Lato static TrueType files, weights 400/500/600/700, from the official [google/fonts Lato directory](https://github.com/google/fonts/tree/main/ofl/lato). Copyright (c) 2010–2014 tyPoland Łukasz Dziedzic; reserved font name Lato. Distribution is permitted under SIL Open Font License 1.1. The complete upstream notice is bundled at [Lato-OFL.txt](../assets/licenses/Lato-OFL.txt) and registered in Settings → Open-source licenses. Fonts are included in the app and make no network requests at runtime.

Files fetched on 2026-11-29; SHA-256 pins:

| File | SHA-256 |
| --- | --- |
| `Lato-Regular.ttf` | `d636e4683231f931eda222d588e944d082bfd3bdba02f928bee461c0f185b251` |
| `Lato-Medium.ttf` | `d3ac182a6833e005745dd75679fbad081c0b12535df4e93ad8ed57817a31a338` |
| `Lato-SemiBold.ttf` | `71b8b7decbe75a881ed267be539d402bd1e9420b799658aada4e0d1bd5af803c` |
| `Lato-Bold.ttf` | `8a0aace75d33794eece4b28187bfc1df0bbd2888b5d8a56e01788c8d65d16be1` |

`lib/app/typography.dart` defines title/body/metadata roles for desktop and larger TV sizing, with tabular digits for times. Theme palettes share this typography; custom theme JSON remains colors, brightness and corner radius only. Flutter selects a fallback for characters absent from Lato. The fonts total approximately 2.6 MB before package compression.
