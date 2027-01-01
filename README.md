# InkLeaf 0.4.1 — Kindle Basic 4

A CrossInk-inspired home screen for a jailbroken Kindle Basic 4.

A small native C++ program draws Home, Library and Stats straight to the E-Ink
display as soon as InkLeaf starts. KOReader loads only when you open a book, a
setting or the file browser. It then stays loaded, and shows the same shelf when
you close the book, so the next one opens faster. While Home is showing, a
low-priority helper reads KOReader and the current book into memory so the first
book opens sooner. If the native screen cannot
run, the KOReader shelf appears instead.

- Home: continue reading, progress, three more books, cached covers
- Library: All / EPUB / PDF / Other, paging by swipe or button
- Stats: reading time from this profile's KOReader statistics
- Settings: compact list, covers, cover on sleep, vocabulary builder,
  English-Vietnamese dictionary first (if installed in KOReader)

## Install

Requires KUAL and standard KOReader in `/mnt/us/koreader`. Copy the two folders
from the release ZIP to USB storage, merging `extensions`. Eject, then choose
KUAL -> Open InkLeaf. Firmware and boot files are not touched.

Covers, progress and stats on the native screen are saved each time KOReader
closes, so the first start shows plain boxes. Covers live in `inkleaf/cache/inkleaf`. Delete that folder to retry a missing cover. DRM books
are unsupported. Book progress sidecars may be shared with KOReader.

After a failure, check `inkleaf/launch.log` and `koreader/crash.log`. To uninstall,
remove `inkleaf` and `extensions/inkleaf`, never the whole `extensions` folder.

## Build (macOS)

```
make sim               # clickable preview with sample books
make test              # native layout with a mocked KOReader, plus the scanner
make arm ZIG=zig       # cross-compile with Zig 0.13
make test-arm          # run the ARM programs in an emulator
./test_koreader.sh DIR BOOKS  # open books in real KOReader (Docker)
make archive           # build/InkLeaf-Basic4.zip
```

`make test` needs KOReader's NotoSans-Regular.ttf and NotoSans-Bold.ttf in
`build/fonts`. `third_party/stb_truetype.h` is public domain / MIT.

None of these measure display latency or replace testing on the Kindle.
