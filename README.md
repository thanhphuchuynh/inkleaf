# InkLeaf 0.2 — Kindle Basic 4

A CrossInk-inspired home screen for a jailbroken Kindle Basic 4. Layout, touch
targets and library scanning are native C++. KOReader still does text drawing,
E-Ink refresh, and EPUB/PDF reading, so its startup time remains.

- Home: continue reading, progress, three more books, cached covers
- Library: All / EPUB / PDF / Other, paging by swipe or button
- Stats: reading time from this profile's KOReader statistics
- Settings: compact list, covers, cover on sleep, vocabulary builder,
  English-Vietnamese dictionary first (if installed in KOReader)

## Install

Requires KUAL and standard KOReader in `/mnt/us/koreader`. Copy the two folders
from the release ZIP to USB storage, merging `extensions`. Eject, then choose
KUAL -> Open InkLeaf. Firmware and boot files are not touched.

The first visit to Home extracts covers one at a time; later visits use
`inkleaf/cache/inkleaf`. Delete that folder to retry a missing cover. DRM books
are unsupported. Book progress sidecars may be shared with KOReader.

After a failure, check `inkleaf/launch.log` and `koreader/crash.log`. To uninstall,
remove `inkleaf` and `extensions/inkleaf`, never the whole `extensions` folder.

## Build (macOS)

```
make sim               # clickable preview with sample books
make test              # native layout with a mocked KOReader, plus the scanner
make arm ZIG=zig       # cross-compile with Zig 0.13
make test-arm          # run the ARM layout in an emulator and compare
make archive           # build/InkLeaf-Basic4.zip
```

None of these measure display latency or replace testing on the Kindle.
