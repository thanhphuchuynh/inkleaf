#!/usr/bin/env python3
"""Make package/inkleaf/levels.tsv from https://github.com/openlanguageprofiles/olp-en-cefrj
Usage: levels.py <folder with the two vocabulary profile CSV files>"""
import csv, re, sys
from pathlib import Path
order = ["A1", "A2", "B1", "B2", "C1", "C2"]
kinds = {"noun": "n", "verb": "v", "adjective": "a", "adverb": "r"}
words = {}
for name in ("cefrj-vocabulary-profile-1.5.csv", "octanove-vocabulary-profile-c1c2-1.0.csv"):
    for row in csv.DictReader(open(Path(sys.argv[1], name), encoding="utf-8-sig")):
        level = row["CEFR"].strip()
        if level not in order: continue
        for w in row["headword"].split("/"):
            w = w.strip().lower()
            if not (w.isascii() and w.isalpha() and len(w) > 2): continue
            new = (max(0, order.index(level) - 1), kinds.get(row["pos"].strip(), "-"))
            if w not in words or new[0] < words[w][0]: words[w] = new
# glosses.txt: corrected meanings as "word main n:noun v:verb a:adjective"
fixed = {}
for entry in re.split(r"[;\n]", Path(__file__).with_name("glosses.txt").read_text()):
    entry = entry.strip()
    if not entry or entry[0] == "#" or entry.startswith("with n:"): continue
    word, rest = entry.split(" ", 1)
    main, *others = re.split(r"\s+(?=[nva]:)", rest)
    others = dict(o.split(":", 1) for o in others)
    fixed[word] = "\t".join([main, others.get("n", ""), others.get("v", ""), others.get("a", "")]).rstrip("\t")
for w in sorted(set(fixed) - set(words)): print("not in the word list:", w)
# As easy as the word they come from.
for w in """boxing burning clothing dating fighting filling finding growing killing moving opening packing parking planning prepared remaining rolling setting shooting spelling standing teaching trying turning working worrying learning saving fixed expected improved marked including known times""".split(): words[w] = (0, words[w][1])
# level: 0 is A1/A2, then 1 B1, 2 B2, 3 C1, 4 C2
out = ["# CEFR-J Wordlist 1.5 (Yukio Tono, TUFS) and Octanove Vocabulary Profile C1/C2 (CC BY-SA 4.0)"]
out += [f"{w}\t{l}\t{k}" + ("\t" + fixed[w] if w in fixed and l else "") for w, (l, k) in sorted(words.items())]
Path("package/inkleaf/levels.tsv").write_text("\n".join(out) + "\n")
print(len(words), "words,", len(fixed), "with a corrected hint")
for w, f in fixed.items():
    for part in f.split("\t"):
        if len(part) > 22: print("long:", w, part)
