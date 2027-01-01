#!/usr/bin/env python3
"""Make package/inkleaf/words.tsv, the dictionary behind the look-up pop-up.
Usage: python3 -I dictionary.py <simple-extract.jsonl.gz> <en-vi.jsonl.gz>
Both come from kaikki.org (Wiktionary, CC BY-SA). The second one is the lines of
raw-wiktextract-data.jsonl.gz for English words with a Vietnamese translation.
Lines are sorted by bytes, so the Kindle can search the file without loading it:
word, part of speech, level, sound, Vietnamese, English meanings split by |"""
import collections, gzip, json, re, sys, unicodedata
from pathlib import Path
here = Path(__file__).resolve().parent
kinds = {"noun": "n", "verb": "v", "adj": "a", "adv": "r", "prep": "p", "conj": "c", "pron": "o", "intj": "i", "det": "d", "article": "d",
         "num": "m", "phrase": "h", "prep_phrase": "h", "proverb": "h", "contraction": "h", "particle": "t"}
order = "vnarpcodimthsk"  # only for words whose usual part of speech is unknown
levels = {}
for line in (here / "package/inkleaf/levels.tsv").read_text().splitlines():
    if line[0] != "#": levels[line.split("\t")[0]] = line.split("\t")[1:3]


def own(name):
    """Meanings written for InkLeaf: word -> {part of speech: meaning}"""
    out = {}
    for entry in re.split(r"[;\n]", "\n".join(l for l in (here / name).read_text().splitlines() if not l.startswith("#"))):
        entry = entry.strip()
        if not entry or " " not in entry: continue
        word, rest = entry.split(" ", 1)
        main, *others = re.split(r"\s+(?=[nva]:)", rest)
        kind = levels.get(word, ["", ""])[1]
        out[word] = {k: v for k, v in [(kind if kind in "nvar" and kind else "-", main)] + [o.split(":", 1) for o in others] if v != "-"}
    return out


def phrases():
    """Our own phrases: s may have words in between ("put the lamp out"), k may not."""
    for line in (here / "phrases.txt").read_text().splitlines():
        if line[0] == "#": continue
        name, level, vi, en = [x.strip() for x in line.split("|")]
        yield name.rstrip("*"), "s" if name[-1] == "*" else "k", {"B1": "1", "B2": "2", "C1": "3"}.get(level, "0"), vi, en


unfit = re.compile(r"\b(sex\w*|homosexual|intercourse|genital\w*|masturbat\w*|prostitut\w*|penis|vagina\w*|testicles?|breasts|buttocks|orgasm\w*|erotic|slang)\b", re.I)


def tidy(s):
    s = re.sub(r"\s+", " ", s.replace("\t", " ").replace("|", "/")).strip()
    return re.sub(r"\s+([.,;:])", r"\1", s)


def english(senses, phrase=False, keep=4):
    out = []
    for s in senses:
        tags = set(s.get("tags") or []) | {t.lower() for t in s.get("raw_tags") or []}
        if s.get("form_of") or s.get("alt_of") or tags & {"obsolete", "archaic", "dated", "rare", "vulgar", "historical", "offensive", "slur"}: continue
        text = tidy((s.get("glosses") or [""])[-1])
        text = re.sub(r"^(\([^)]*\)[,:]?\s*)+", "", text)
        if len(text) < 6 or re.match(r"(The )?(third[- ]person|simple past|past|plural|present participle|alternative|misspelling|comparative|superlative)\b.{0,60}\bof\b", text, re.I): continue
        text = text[0].upper() + text[1:]
        if len(text) > 170: text = text[:170].rsplit(" ", 1)[0].rstrip(",;:") + "…"
        elif text[-1] not in ".!?…": text += "."
        if text not in out: out.append(text)
    clean = [t for t in out if not unfit.search(t)]
    return (clean or ([] if phrase else out))[:keep]


def merge(parts, limit=3):
    out, seen = [], []
    for p in parts:
        p = tidy(re.sub(r"\([^)]*\)", "", p)).strip(" ,.;")
        if not p or len(p) > 40 or not re.fullmatch(r"[\wÀ-ỹ ,'’/-]+", p) or re.search(r"[\u3000-\u9fff]", p): continue
        # "thuỷ" and "thủy" are the same word; "gắng" adds nothing to "cố gắng".
        key = " " + " ".join("".join(sorted(unicodedata.normalize("NFD", w))) for w in re.sub(r"^(sự|việc|tính|cái|con|một cách) ", "", p.lower()).split()) + " "
        if any(key in k or k in key for k in seen): continue
        out.append(p)
        seen.append(key)
        if len(out) == limit: break
    return ", ".join(out)


Entry = lambda: {"ipa": "", "vi": [], "en": [], "old": []}
words = collections.defaultdict(lambda: collections.OrderedDict())


def name(r):
    w = r.get("word") or ""
    low = w.lower()
    if r.get("lang_code") != "en" or len(w) > 30 or w.count(" ") > 2 or not re.fullmatch(r"[A-Za-z][A-Za-z' -]*", w): return None
    return low if w == low or low in levels else None


def sound(r):
    found = [s["ipa"] for s in r.get("sounds") or [] if re.fullmatch(r"/[^/]+/", s.get("ipa") or "")]
    return found[0] if found else ""


for r in map(json.loads, gzip.open(sys.argv[1], "rt")):  # Simple English Wiktionary
    w, k = name(r), kinds.get(r.get("pos"), "n" if r.get("pos") == "name" else None)
    if not w or not k: continue
    found = english(r.get("senses") or [], " " in w)
    if not found: continue
    e = words[w].setdefault(k, Entry())
    e["en"] += found
    e["ipa"] = e["ipa"] or sound(r)
for r in map(json.loads, gzip.open(sys.argv[2], "rt")):  # English Wiktionary
    w, k = name(r), kinds.get(r.get("pos"))
    if not w or not k: continue
    groups = collections.OrderedDict()
    for t in r.get("translations") or []:
        if (t.get("lang_code") or t.get("code")) == "vi" and t.get("word"): groups.setdefault(t.get("sense"), []).append(t["word"])
    for s in r.get("senses") or []:
        for t in s.get("translations") or []:
            if (t.get("lang_code") or t.get("code")) == "vi" and t.get("word"): groups.setdefault(tuple(s.get("glosses") or []), []).append(t["word"])
    if not groups: continue
    e = words[w].setdefault(k, Entry())
    lists = list(groups.values())
    e["vi"] += lists[0][:2] + [l[0] for l in lists[1:]] + lists[0][2:]
    e["old"] += english(r.get("senses") or [], " " in w)
    e["ipa"] = e["ipa"] or sound(r)
for file in ("glosses.txt", "meanings.txt"):  # the second one wins
    for w, parts in own(file).items():
        for k, v in parts.items():
            if k == "-": k = next(iter(words[w]), "h") if w in words else "h"
            e = words[w].setdefault(k, Entry())
            e["own"] = v
for w, kind, level, vi, en in phrases():
    words[w] = {kind: {"ipa": "", "vi": [], "en": [en], "old": [], "own": vi}}
    levels[w] = [level, kind]
lines, stats = [], collections.Counter()
for w, parts in words.items():
    level, kind = levels.get(w, ["", ""])
    sounds = [e["ipa"] for e in parts.values() if e["ipa"]]
    def place(k):  # the usual part of speech first
        return (k != kind, not parts[k]["vi"] and not parts[k].get("own") and not parts[k]["en"], -len(parts[k]["en"]) if not kind else 0, order.index(k))
    for k in sorted(parts, key=place):
        e = parts[k]
        vi = e["own"] if k in "sk" else merge([x for x in re.split(r",\s*(?![^()]*\))", e.get("own", "")) if x] + e["vi"])
        en = [x for x in dict.fromkeys(e["en"] or e["old"])][:4]
        if not vi and not en: continue
        stats["lines"] += 1; stats["vi"] += bool(vi); stats["en"] += bool(en); stats["both"] += bool(vi and en)
        lines.append((w.encode(), len(lines), "\t".join([w, k, level, e["ipa"] or (sounds[0] if sounds else ""), vi, "|".join(en)])))
lines.sort(key=lambda l: l[:2])
out = here / "package/inkleaf/words.tsv"
out.write_text("\n".join(l[2] for l in lines) + "\n")
print(dict(stats), len({l[0] for l in lines}), "words", out.stat().st_size // 1024, "KB")
have = collections.defaultdict(lambda: [0, 0])
for l in lines:
    f = l[2].split("\t"); have[f[0]][0] |= bool(f[4]); have[f[0]][1] |= bool(f[5])
for L in "01234":
    ws = [w for w in levels if levels[w][0] == L and " " not in w]
    print("level", L, len(ws), "no Vietnamese", sum(not have[w][0] for w in ws), "no English", sum(not have[w][1] for w in ws))
