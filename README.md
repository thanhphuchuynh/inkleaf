# InkLeaf 0.1 — Kindle Basic 4

Independent CrossInk-inspired shelf using stock KOReader on Kindle. Requires
KUAL and `/mnt/us/koreader/koreader.sh` with KO_HOME and late patch support.
No boot, firmware or global plugin changes. Copy both new directories inside
`package` to USB storage, merging `extensions` without replacing its contents.

Safely eject and disconnect USB. Choose KUAL → Open InkLeaf. Tap a format,
swipe left or right, then open a book. Use the reader's file browser action
to return to the shelf. Files opens the regular browser. Exit returns to Kindle.
The scanner refreshes on launch. Only local EPUB/PDF/CBZ/TXT files are listed;
DRM is unsupported. Continue uses this profile's last file. The profile has
separate app settings, but KOReader may share existing book sidecars and
`koreader/crash.log`. Check that log and `inkleaf/launch.log` after failures.
Remove `extensions/inkleaf` and `inkleaf` to uninstall; back up the profile first
if you need its history. Never remove the parent `extensions` folder.

Build from InkLeaf with Zig 0.13:

```
zig cc -x c++ -nostdlib++ -target arm-linux-musleabihf -static -Os -s index.cpp -o package/inkleaf/index
chmod +x package/inkleaf/start.sh
KO_HOME="$(mktemp -d)" luajit test.lua
```

The Mac test mocks KOReader; it does not measure display latency or validate hardware.
