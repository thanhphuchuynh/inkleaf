# InkLeaf 0.11 — Kindle Basic 4

A CrossInk-inspired home screen for a jailbroken Kindle Basic 4.

A small native C++ program draws Home, Library and Stats straight to the E-Ink
display as soon as InkLeaf starts. KOReader loads behind it while you choose, so
a book opens without waiting for KOReader to start. KOReader then stays loaded,
and shows the same shelf when you close the book.

KOReader opens the touchscreen only after the native screen has closed. If
loading in the background ever fails, `inkleaf/home.loading` stays behind and
InkLeaf loads KOReader after your choice instead; delete that file to try again.
If the native screen cannot run, the KOReader shelf appears.

- Home: continue reading, words to review, today's minutes and streak, three more books
- Library: a shelf for each folder in `documents` , sorting by recent or title,
  search without accents, cleaned-up file names. Each shelf has a progress screen with
  finished books, reading speed (EPUB), words saved per book and a Continue button
- Look-up pop-up: Vietnamese first, with English, word origin, the whole sentence and
  saving one tap away. It finds phrases ("gave up", "put the lamp out") around the word you
  hold, and picks the meaning that fits the sentence for 125 common words such as "right"
- Words from the open book: ten useful ones before each chapter, a short review after it,
  and an estimate of how many words of the book you know (EPUB)
- A line under each page: Home, page number, time, hints on or off
- Sleep screen with a word to remember
- Vietnamese hints above difficult words in English EPUBs, by level (B1, B2 or C1
  and up). They are drawn over the page, so book files never change. Words you
  saved always get one until you have learned them
- Learn: flashcards and typing for words you looked up, word lists, reading stats, and a
  daily reading goal with this week; reviews count as reading time
- Settings: word hints, saving words, practice, Vietnamese or English first, daily goal,
  sleep screen (word, cover or standard), covers

## Learning English

Hold a word in a book to look it up. InkLeaf saves it with its sentence, except
very common words and names it does not know. Looking up a saved word again makes it due for review.
A review shows up to ten due words; intervals are the same as in KOReader's
vocabulary builder, which shares the word list. Words saved in standard KOReader
are copied in on the first start; its own list is not changed.

The line under the first page of a chapter offers up to ten words to know. Cross out
the ones you know; the others join your words. Long chapters are split into parts of about
4,000 words. On the last page the same place offers a review of the words you met. The
reader menu has **Words in this book**. A book is counted once, in the background, after you open it;
results are in `inkleaf/cache/books`. Settings -> Words before a chapter turns this off.

When a word has several meanings, tap **Use this** next to another one to keep it on the card.
Phrases have their own list in My words.

Words you remembered twice are practised by typing: you see the meaning and the sentence,
and write the missing word. Learn -> Practice switches to cards only or typing only.

**Sentence** in the pop-up translates online through KOReader's Google Translate
support. It asks once before the first sentence is sent, and needs Wi-Fi. Everything
else works offline. **English -> All dictionaries** opens KOReader's own window, which
also appears for words the pop-up cannot explain.

Meanings come from the built-in `words.tsv`: simple English definitions and Vietnamese
meanings for about 29,000 words. The StarDict dictionaries installed in KOReader add
what is missing (phrases and meanings in context: `phrases.txt` and `senses.txt`, written for InkLeaf): any English-Vietnamese one whose entries start with `@word`, GCIDE for
English and the Online Etymology Dictionary for origins. Word forms not found are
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

## Word lists

`words.tsv` is made by `dictionary.py` from [Simple English Wiktionary](https://simple.wiktionary.org)
(definitions) and [English Wiktionary](https://en.wiktionary.org) (Vietnamese translations, and
definitions where the first has none), extracted by [kaikki.org](https://kaikki.org) / Wiktextract,
plus the meanings in `meanings.txt` and `glosses.txt`. Definitions were shortened. `words.tsv` is
shared under CC BY-SA 4.0.

`levels.tsv` is made by `levels.py` from the CEFR-J Wordlist Version 1.5 (compiled by
Yukio Tono, Tokyo University of Foreign Studies) and the Octanove Vocabulary Profile
C1/C2 (CC BY-SA 4.0), both through
[Open Language Profiles](https://github.com/openlanguageprofiles/olp-en-cefrj), plus the
Vietnamese meanings in `glosses.txt`. `levels.tsv` is shared under CC BY-SA 4.0. An
English-Vietnamese StarDict dictionary on the Kindle adds the remaining meanings.
