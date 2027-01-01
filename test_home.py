"""Drive the native home screen on the Mac. Usage: test_home.py <binary command...>

Needs build/fonts/NotoSans-{Regular,Bold}.ttf (copied from KOReader).
"""
import subprocess
import sys
import tempfile
from datetime import date
from pathlib import Path

command = sys.argv[1:] or ["build/home"]
D = "/mnt/us/documents/"
books = [D + n for n in ("Zorba.epub", "English/Dune.epub", "Tiếng Việt.pdf", "a_note.txt", "Broken name.EPUB")]
books += [D + f"Shelf {i:02}.epub" for i in range(12)]
checks = 0


def run(root, *steps):
    global checks
    out, action = Path(root, "shot.pgm"), Path(root, "home.action")
    action.unlink(missing_ok=True)
    subprocess.run([*command, root, "build/fonts", "--sim", str(out), *steps], check=True)
    data = out.read_bytes()
    assert data.startswith(b"P5 1072 1448 255\n") and len(data) == 17 + 1072 * 1448
    checks += 1
    return data[17:], action.read_text().split("\n")[:2] if action.exists() else None


def ink(px, x0, y0, x1, y1):
    """Share of dark pixels inside a region given in thousandths."""
    x0, x1, y0, y1 = x0 * 1072 // 1000, x1 * 1072 // 1000, y0 * 1448 // 1000, y1 * 1448 // 1000
    part = b"".join(px[y * 1072 + x0:y * 1072 + x1] for y in range(y0, y1))
    return sum(v < 128 for v in part) / len(part)


with tempfile.TemporaryDirectory() as root:
    # No files at all: still a usable screen.
    px, action = run(root)
    assert ink(px, 45, 300, 955, 400) > .01 and action is None
    assert run(root, "500,450")[1] == ["files", ""]

    Path(root, "catalog").write_bytes(b"".join(b.encode() + b"\0" for b in books) + b"/etc/passwd\0/mnt/us/documents/noext\0")
    px, _ = run(root)
    assert run(root, "500,250")[1] == ["open", D + "a_note.txt"]  # alphabetical before any history

    cover = Path(root, "cover.pgm")
    cover.write_bytes(b"P5 300 400 255\n" + bytes(300 * 400))
    broken = Path(root, "broken.pgm")
    broken.write_bytes(b"P5 300 400 255\nshort")
    state = [f"history\t4", f"book\t{books[1]}\t68\t{cover}\tDune\tFrank Herbert",
             f"book\t{D}deleted.epub\t10\t\tDeleted\tNobody",
             f"book\t{books[2]}\t5\t{broken}\tTiếng Việt: Đường về\t", "book\tbad line", "",
             f"stats\t4\t12\t8h 25m\t0h 17m\t{date.today()}", "options\t0\t1"]
    Path(root, "home.state").write_text("\n".join(state) + "\n")
    px, _ = run(root)
    assert ink(px, 60, 180, 300, 420) > .7, "cover drawn"
    assert ink(px, 355, 371, 740, 381) > .9 and ink(px, 760, 380, 920, 382) < .01, "progress bar"
    assert run(root, "500,250")[1] == ["open", books[1]]
    assert run(root, "120,650")[1] == ["open", books[2]], "deleted book skipped"

    library = "370,950"
    one, two = run(root, library)[0], run(root, library, "swipe-left")[0]
    three = run(root, library, "swipe-left", "850,870")[0]
    assert one != two != three
    assert run(root, library, *["swipe-left"] * 9)[0] == three, "stops at the last page"
    assert run(root, library, "swipe-left", "swipe-right")[0] == one
    assert run(root, library, "620,120", "400,200")[1] == ["open", books[2]], "PDF filter"
    assert run(root, library, "400,200")[1] == ["open", books[3]]
    assert run(root, library, "swipe-left", "100,120")[0] == one, "filter returns to page 1"

    px, action = run(root, "620,950", "500,740")
    assert action is None and ink(px, 710, 125, 960, 690) > .005
    today = px
    Path(root, "home.state").write_text("\n".join(state).replace(str(date.today()), "2020-01-01"))
    assert run(root, "620,950", "500,740")[0] != today, "yesterday's reading is not shown as today"

    # Learning: an empty tab, then a full review.
    learn = "620,950"
    assert run(root, learn, "500,320")[1] is None
    past = 1000
    cards = [f"word{i}\t{past + i}\t0\t0\t{past}\tDune\t/x/\tdanh từ\tnghĩa {i}\tmeaning {i}\tThe \x01word{i}\x02 is here." for i in range(12)]
    Path(root, "cards.tsv").write_text("\n".join(cards) + "\n")
    reviews = Path(root, "reviews.tsv")
    home, _ = run(root)
    assert ink(home, 46, 467, 70, 535) > .95, "review strip on Home"
    front, _ = run(root, "500,500")
    back, _ = run(root, "500,500", "500,900")
    assert front != back and not reviews.exists()
    run(root, "500,500", "500,900", "200,900")
    assert reviews.read_text().startswith("word0\tforgot\t")
    reviews.unlink()
    _, action = run(root, learn, "500,320", *["500,900", "800,900"] * 10, "500,900")
    log = [line.split("\t")[:2] for line in reviews.read_text().splitlines()]
    assert log == [[f"word{i}", "got"] for i in range(10)] and action is None, log
    run(root, "500,500", *["500,900", "800,900"] * 2)  # answers survive a restart: two words left
    assert len(reviews.read_text().splitlines()) == 12
    assert run(root, learn, "500,320")[0] == run(root, learn)[0], "nothing left to review"
    run(root, learn, "500,450", "500,220", "500,920")  # My words > first word > I know this word
    assert reviews.read_text().splitlines()[-1].startswith("word0\tknow\t")
    words = run(root, learn, "500,450")[0]
    assert run(root, learn, "500,450", "swipe-left")[0] != words
    assert run(root, learn, "500,740")[0] not in (words, run(root, learn)[0]), "stats open from Learn"
    for line in ("\t\t", "a\tb", "word1\tgot\tx"):  # damaged files are ignored
        with reviews.open("a") as f: f.write(line + "\n")
    with Path(root, "cards.tsv").open("a") as f: f.write("broken\n\n")
    run(root, learn, "500,450")
    assert run(root, "870,950")[1] == ["settings", ""]
    assert run(root, "890,40")[1] == ["exit", ""]
print(f"Native home passed ({checks} runs)")
