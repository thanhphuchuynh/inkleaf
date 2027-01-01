# InkLeaf 0.7 — Kindle Basic 4

A CrossInk-inspired home screen for a jailbroken Kindle Basic 4.

A small native C++ program draws Home, Library and Stats straight to the E-Ink
display as soon as InkLeaf starts. KOReader loads behind it while you choose, so
a book opens without waiting for KOReader to start. KOReader then stays loaded,
and shows the same shelf when you close the book.

KOReader opens the touchscreen only after the native screen has closed. If
loading in the background ever fails, `inkleaf/home.loading` stays behind and
InkLeaf loads KOReader after your choice instead; delete that file to try again.
If the native screen cannot run, the KOReader shelf appears.

- Home: continue reading, progress, three more books, cached covers
- Library: a shelf for each folder in `documents` with finished counts, sorting by
  recent or title, search without accents, cleaned-up file names
- Learn: flashcards for words you looked up, word lists, reading stats, and a
  daily reading goal with the last seven days
- Settings: compact list, covers, cover on sleep, saving words, Vietnamese
  dictionary first, flashcard answer in Vietnamese or English

## Learning English

Hold a word in a book to look it up. InkLeaf saves it with its sentence, except
very common words. Looking up a saved word again makes it due for review.
A review shows up to ten due words; intervals are the same as in KOReader's
vocabulary builder, which shares the word list. Words saved in standard KOReader
are copied in on the first start; its own list is not changed.

Meanings come from the StarDict dictionaries installed in KOReader: any
English-Vietnamese one whose entries start with `@word`, and GCIDE for English.
GCIDE is old, so some English definitions are dated. Word forms not found are
tried without their ending. Answers are written to `inkleaf/reviews.tsv` and
move into KOReader's database the next time it refreshes the word list.

## Install

Requires KUAL and standard KOReader in `/mnt/us/koreader`. Copy the folders
from the release ZIP to USB storage, merging `extensions` and `documents`. Eject,
then tap InkLeaf in the library, or choose KUAL -> Open InkLeaf. The library item
needs sh_integration, part of the KindleModding Universal Hotfix. Firmware and boot files are not touched.

Covers, progress and stats on the native screen are saved each time KOReader
closes, so the first start shows plain boxes. Covers live in
`inkleaf/cache/inkleaf`. Delete that folder to retry a missing cover. DRM books
are unsupported. Book progress sidecars may be shared with KOReader.

After a failure, check `inkleaf/launch.log` and `koreader/crash.log`. To uninstall,
remove `inkleaf`, `extensions/inkleaf` and `documents/InkLeaf.sh`, never the whole
`extensions` or `documents` folder.

## Build (macOS)

```
make test              # native layout with a mocked KOReader, plus the scanner
make arm ZIG=zig       # cross-compile with Zig 0.13
make test-arm          # run the ARM programs in an emulator
./test_koreader.sh DIR BOOKS  # open books in real KOReader (Docker)
./test_kindle.sh DIR    # touchscreen handover with a copy of the Kindle's koreader folder
make archive           # build/InkLeaf-Basic4.zip
```

`make test` needs KOReader's NotoSans-Regular.ttf and NotoSans-Bold.ttf in
`build/fonts`. `third_party/stb_truetype.h` is public domain / MIT.

None of these measure display latency or replace testing on the Kindle.
