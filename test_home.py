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


def keys(text):
    """Taps on the search keyboard."""
    out = []
    for c in text:
        if c == " ": out.append("300,930"); continue
        for r, row in enumerate(("1234567890", "qwertyuiop", "asdfghjkl", "zxcvbnm")):
            if c in row: out.append(f"{25 + (48 if r == 2 else 0) + row.index(c) * 96 + 44},{552 + r * 86 + 39}")
    return out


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
    assert run(root, library, "890,40", *keys("tieng viet"), "400,200")[1] == ["open", books[2]], "search without accents"
    assert run(root, library, "890,40", *keys("dune eng"), "400,200")[1] == ["open", books[1]], "title and shelf"
    assert run(root, library, "200,175", "400,250")[1] == ["open", books[3]], "by title"
    assert run(root, library, "750,175", "400,250", "400,250")[1] == ["open", books[1]], "English shelf"
    chip = (library, "600,115")  # All, Other, English
    assert run(root, *chip, "400,250")[1] == ["open", books[1]], "shelf chip"
    assert run(root, *chip, "750,175", "500,270")[1] == ["open", books[1]], "continue on the shelf screen"
    assert run(root, *chip, "750,175", "890,40")[0] == run(root, *chip)[0], "back from the shelf screen"
    assert run(root, library, "swipe-left", "200,175", "200,175")[0] == one, "sorting returns to page 1"
    for odd in (library, ), (library, "890,40", "800,930", "800,850"), (library, "750,175", "swipe-left"), (library, "400,115", "750,175", "swipe-left", "swipe-left"): run(root, *odd)

    stats = ("620,950", "500,515")
    px, action = run(root, *stats)
    assert action is None and ink(px, 710, 105, 960, 530) > .005
    Path(root, "study.tsv").write_text(f"{date.today()}\t300\t7\n2020-01-01\t900\t9\nbad\n")
    assert run(root, *stats)[0] != px, "review time and lookups are counted"
    Path(root, "study.tsv").unlink()

    # Daily goal: two days that met 20 minutes, then a higher goal.
    from datetime import timedelta
    day = lambda n: (date.today() - timedelta(n)).isoformat()
    Path(root, "home.state").write_text("\n".join(state + [f"read\t{books[3]}\t100\t5000\t1", f"day\t{day(0)}\t25", f"day\t{day(1)}\t21", "day\tbad"]) + "\n")
    assert run(root, library, "400,250")[1] == ["open", books[3]], "last opened first"
    goal = ("620,950", "500,790")
    px, _ = run(root, *goal)
    today = date.today().weekday()  # the week starts on Monday
    box = lambda px, i: ink(px, 50 + i * 132, 515, 65 + i * 132, 585) > .9
    assert [box(px, i) for i in range(7)] == [i in (today, today - 1) for i in range(7)]
    assert run(root, "800,500")[0] == px, "goal opens from Home"
    px, _ = run(root, *goal, "600,350")
    assert Path(root, "goal").read_text() == "30\n" and not box(px, today)
    assert run(root, *goal)[0] == px, "goal is remembered"

    # Learning: an empty tab, then a full review.
    learn = "620,950"
    assert run(root, learn, "500,260")[1] is None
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
    _, action = run(root, learn, "500,260", *["500,900", "800,900"] * 10, "300,900")
    log = [line.split("\t")[:2] for line in reviews.read_text().splitlines()]
    assert log == [[f"word{i}", "got"] for i in range(10)] and action is None, log
    run(root, "500,500", *["500,900", "800,900"] * 2)  # answers survive a restart: two words left
    assert len(reviews.read_text().splitlines()) == 12
    assert run(root, learn, "500,260")[0] == run(root, learn)[0], "nothing left to review"
    run(root, learn, "500,360", "500,220", "750,920")  # My words > first word > I know this word
    assert reviews.read_text().splitlines()[-1].startswith("word0\tknow\t")
    words = run(root, learn, "500,360")[0]
    assert run(root, learn, "500,360", "swipe-left")[0] != words
    assert run(root, learn, "500,515")[0] not in (words, run(root, learn)[0]), "stats open from Learn"
    size = len(reviews.read_text())
    once, _ = run(root, learn, "500,360", "500,220", "200,920")
    assert len(reviews.read_text()) == size, "removing asks first"
    run(root, learn, "500,360", "500,220", "200,920", "200,920")
    assert "\tremove\t" in reviews.read_text().splitlines()[-1]
    assert run(root, learn, "500,360")[0] != words, "removed word is gone"
    for line in ("\t\t", "a\tb", "word1\tgot\tx"):  # damaged files are ignored
        with reviews.open("a") as f: f.write(line + "\n")
    with Path(root, "cards.tsv").open("a") as f: f.write("broken\n\n")
    run(root, learn, "500,360")
    assert run(root, "870,950")[1] == ["settings", ""]
    assert run(root, "890,40")[1] == ["exit", ""]
    # Titles and search keys must equal library.lua, including odd names.
    names = ["in-search-of-the-visual-learner", "x.pdf-cdeKey_AB12", "[A] B (11)", "[A]", "{x}", "a{b}", "---", "a--b", "(1)", "Kiếm Lai - ĐÀO_x", "A &_039_s (2009)",
             "-cdeKey_", "é", "Tie\u0302\u0301ng", "  two  spaces ", "B.PDF", "C (123)", "D ()", "日本-語"]
    Path(root, "catalog").write_bytes(b"".join(f"{D}{'TOEIC/Part 1/' if i % 2 else ''}{n}.epub".encode() + b"\0" for i, n in enumerate(names)))
    native = subprocess.check_output([*command, root, "build/fonts", "--names"], text=True)
    script = """local l=dofile('package/inkleaf/library.lua')
    for p in io.read('*a'):gmatch('[^%z]+') do local t=l.title(p:match('([^/]+)%.%w+$')); print(p..'\\t'..t..'\\t'..l.fold(t..' '..l.shelf(p))) end"""
    lua = subprocess.check_output(["luajit", "-e", script], input=Path(root, "catalog").read_bytes()).decode()
    diff = set(native.splitlines()) ^ set(lua.splitlines())
    assert not diff and len(native.splitlines()) == len(names), diff
print(f"Native home passed ({checks} runs)")
