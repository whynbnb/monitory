# App icon

**English** | [简体中文](../zh/icons.md)

[Back to README](../../README.md)

The icon is designed for Android's adaptive icon specification. A single master image (`design/icon_master.png`, 1254×1254, background `#02050A`) is used to generate all launcher densities, a themed monochrome layer, legacy icons, and the store icon.

<p align="center">
  <img src="../../design/play_store_icon_512.png" width="160" alt="Monitory icon" />
</p>

## Source files

| Path | Purpose |
|---|---|
| `design/icon_master.png` | Master artwork (1254×1254, background `#02050A`) |
| `design/play_store_icon_512.png` | 512×512 store icon, also shown in the READMEs |
| `scripts/gen_icons.swift` | Generator script (macOS Swift + CoreGraphics, no dependencies) |

The generator uses the artwork's minimum enclosing circle (center `(627, 634.5)`, radius `524.2` px in the 1254×1254 master) to position and scale the artwork consistently across outputs.

## Regenerating

Run from the repository root on macOS:

```bash
swift scripts/gen_icons.swift
# or with another source image:
swift scripts/gen_icons.swift path/to/source.png
```

If you replace the master image, adjust the center/radius constants in `scripts/gen_icons.swift` to match the new artwork's composition, and update `ic_launcher_background` in `android/app/src/main/res/values/colors.xml` if the background color changes.

## Generated Android assets

### Adaptive icon (API 26+)

- `res/mipmap-anydpi-v26/ic_launcher.xml`
- `res/mipmap-anydpi-v26/ic_launcher_round.xml`

Both reference:

- `@color/ic_launcher_background` (`#02050A`, defined in `res/values/colors.xml`)
- `@mipmap/ic_launcher_foreground` — 108dp canvas; artwork fits inside a 33dp radius, staying within the 66dp safe zone so launcher masks (circle, squircle, rounded square, etc.) never clip the subject
- `@mipmap/ic_launcher_monochrome` — white alpha silhouette for Android 13+ themed icons (derived from source luminance; the eyes remain transparent)

Per-density foreground and monochrome PNGs are generated at:

| Density | Canvas (108dp) |
|---|---|
| mdpi | 108×108 |
| hdpi | 162×162 |
| xhdpi | 216×216 |
| xxhdpi | 324×324 |
| xxxhdpi | 432×432 |

### Legacy icons (API 24–25)

Rounded-square `ic_launcher.png` (corner radius 20%) and circular `ic_launcher_round.png` at 48, 72, 96, 144, and 192 px (artwork radius 0.45 × size).

### Manifest

`AndroidManifest.xml` declares both `android:icon="@mipmap/ic_launcher"` and `android:roundIcon="@mipmap/ic_launcher_round"`.

## Notes for launchers

- The dark background is part of the adaptive icon background layer, not the foreground, so themed icons and arbitrary masks render correctly.
- Monochrome layers are generated using a luminance ramp between 7 and 22 to produce a smooth alpha silhouette while keeping the dark background transparent.
