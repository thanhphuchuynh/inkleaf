// InkLeaf native home screen. KOReader loads behind it, and it
// writes the chosen action to <root>/home.action. Any failure exits non-zero,
// and the Lua shelf takes over.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <fcntl.h>
#include <string>
#include <strings.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>
extern "C" {
#include "shelf.h"
}
#define STB_TRUETYPE_IMPLEMENTATION
#define STBTT_STATIC
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-function"
#include "third_party/stb_truetype.h"
#pragma clang diagnostic pop

using std::string;

static string slurp(const string &path) {
    string out;
    if (FILE *f = fopen(path.c_str(), "rb")) {
        char buf[16384];
        size_t n;
        while ((n = fread(buf, 1, sizeof buf, f)) > 0) out.append(buf, n);
        fclose(f);
    }
    return out;
}

struct Canvas {
    int w, h;
    std::vector<uint8_t> px;
    Canvas(int w, int h) : w(w), h(h), px(size_t(w) * h, 255) {}
    void rect(int x, int y, int rw, int rh, uint8_t c) {
        int x1 = std::min(w, x + rw), y1 = std::min(h, y + rh);
        x = std::max(0, x);
        for (y = std::max(0, y); y < y1; ++y)
            if (x1 > x) memset(&px[size_t(y) * w + x], c, x1 - x);
    }
};

struct Font {
    stbtt_fontinfo info;
    bool load(const string &path) {
        int fd = open(path.c_str(), O_RDONLY | O_CLOEXEC);
        struct stat st;
        if (fd < 0) return false;
        void *data = MAP_FAILED;
        if (!fstat(fd, &st) && st.st_size > 1000) data = mmap(nullptr, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
        close(fd);
        return data != MAP_FAILED && stbtt_InitFont(&info, (const uint8_t *)data, 0);
    }
};

#include "learn.h"
#include "library.h"

static std::vector<int> codepoints(const string &s) {
    std::vector<int> out;
    for (size_t i = 0; i < s.size();) {
        unsigned char c = s[i++];
        int n = c < 0x80 ? 0 : c >> 5 == 6 ? 1 : c >> 4 == 14 ? 2 : c >> 3 == 30 ? 3 : -1;
        if (n < 0) { out.push_back(0xFFFD); continue; }
        int cp = n ? c & (0x3F >> n) : c;
        while (n-- > 0 && i < s.size() && (s[i] & 0xC0) == 0x80) cp = cp << 6 | (s[i++] & 0x3F);
        out.push_back(cp);
    }
    return out;
}

// \3 and \4 switch an underline on and off.
static void drawText(Canvas &c, const Font &font, const string &s, int x, int y, int w, int h, int size, int flags) {
    const float scale = stbtt_ScaleForMappingEmToPixels(&font.info, size);
    auto advance = [&](int cp, int next) {
        int adv, lsb;
        if (cp < 5) return 0.f;
        if (next < 5) next = 0;
        stbtt_GetCodepointHMetrics(&font.info, cp, &adv, &lsb);
        return scale * (adv + (next ? stbtt_GetCodepointKernAdvance(&font.info, cp, next) : 0));
    };
    auto cps = codepoints(s);
    auto measure = [&] {
        float total = 0;
        for (size_t i = 0; i < cps.size(); ++i) total += advance(cps[i], i + 1 < cps.size() ? cps[i + 1] : 0);
        return total;
    };
    float width = measure();
    if (width > w) {
        cps.push_back(0x2026);
        while (cps.size() > 1 && (width = measure()) > w) cps.erase(cps.end() - 2);
    }
    int ascent, descent, gap;
    stbtt_GetFontVMetrics(&font.info, &ascent, &descent, &gap);
    const int base = y + int((h - (ascent - descent) * scale) / 2 + ascent * scale);
    float pen = x + (flags & INK_CENTER ? (w - width) / 2 : flags & INK_RIGHT ? w - width : 0), from = -1;
    const int ink = flags & INK_INVERSE ? 255 : 0;
    for (size_t i = 0; i < cps.size(); ++i) {
        if (cps[i] == 3) from = pen;
        if (from >= 0 && (cps[i] == 4 || i + 1 == cps.size())) {
            const float to = cps[i] == 4 ? pen : pen + advance(cps[i], 0);
            c.rect(int(from), base + size / 8, int(to - from), std::max(2, size / 14), uint8_t(ink));
            from = -1;
        }
        if (cps[i] < 5) continue;
        int gw, gh, ox, oy;
        uint8_t *bmp = stbtt_GetCodepointBitmap(&font.info, scale, scale, cps[i], &gw, &gh, &ox, &oy);
        for (int r = 0; bmp && r < gh; ++r)
            for (int q = 0; q < gw; ++q) {
                int dx = int(lroundf(pen)) + ox + q, dy = base + oy + r;
                if (dx < 0 || dy < 0 || dx >= c.w || dy >= c.h) continue;
                uint8_t &d = c.px[size_t(dy) * c.w + dx];
                d = uint8_t(d + (ink - d) * bmp[r * gw + q] / 255);
            }
        stbtt_FreeBitmap(bmp, nullptr);
        pen += advance(cps[i], i + 1 < cps.size() ? cps[i + 1] : 0);
    }
}

static float textWidth(const Font &font, const string &s, int size) {
    const float scale = stbtt_ScaleForMappingEmToPixels(&font.info, size);
    const auto cps = codepoints(s);
    float total = 0;
    for (size_t i = 0; i < cps.size(); ++i) {
        int adv, lsb;
        stbtt_GetCodepointHMetrics(&font.info, cps[i], &adv, &lsb);
        total += scale * (adv + (i + 1 < cps.size() ? stbtt_GetCodepointKernAdvance(&font.info, cps[i], cps[i + 1]) : 0));
    }
    return total;
}

// Word-wrapped text. \1 and \2 switch bold on and off.
// Returns the height used.
static int drawWrapped(Canvas &c, const Font &regular, const Font &bold, const string &s, int x, int y, int w, int h, int size, int flags) {
    struct Piece { string text; bool strong; float x; };
    const int step = size * 145 / 100, lines = std::max(1, h / step);
    std::vector<std::vector<Piece>> out(1);
    bool strong = flags & INK_BOLD, gap = false, cut = false;
    float pen = 0;
    const float space = textWidth(regular, " ", size);
    std::vector<Piece> word;  // pieces that must stay together
    float width = 0;
    string part;
    auto piece = [&] {
        if (part.empty()) return;
        word.push_back({part, strong, width});
        width += textWidth(strong ? bold : regular, part, size);
        part.clear();
    };
    auto flush = [&] {
        piece();
        if (word.empty() || cut) return;
        if (gap && pen + space + width > w) {
            if (int(out.size()) == lines) { cut = true; return; }
            out.emplace_back();
            pen = 0;
            gap = false;
        }
        if (gap) pen += space;
        for (auto &p : word) { p.x += pen; out.back().push_back(p); }
        pen += width;
        gap = true;
        word.clear();
        width = 0;
    };
    for (char ch : s) {
        if (ch == ' ') flush();
        else if (ch == 1) { piece(); strong = true; }
        else if (ch == 2) { piece(); strong = flags & INK_BOLD; }
        else part += ch;
    }
    flush();
    if (cut && !out.back().empty()) out.back().back().text += "…";
    for (size_t i = 0; i < out.size(); ++i) {
        int left = x;
        if (flags & INK_CENTER && !out[i].empty()) {
            auto &last = out[i].back();
            left += std::max(0, int(w - last.x - textWidth(last.strong ? bold : regular, last.text, size)) / 2);
        }
        for (auto &p : out[i])
            drawText(c, p.strong ? bold : regular, p.text, left + int(p.x), y + int(i) * step, w + size - int(p.x), step, size, 0);
    }
    return int(out.size()) * step;
}

// Covers are 8-bit binary PGM thumbnails written by the Lua side.
static bool drawCover(Canvas &c, const string &path, int x, int y, int w, int h) {
    string data = path.empty() ? "" : slurp(path);
    int iw = 0, ih = 0, skip = 0;
    if (sscanf(data.c_str(), "P5 %d %d 255%n", &iw, &ih, &skip) != 2 || !skip) return false;
    ++skip;
    if (iw < 1 || ih < 1 || iw > 2000 || ih > 2000 || data.size() < skip + size_t(iw) * ih) return false;
    const auto *src = (const uint8_t *)data.data() + skip;
    const float ratio = std::min(float(w) / iw, float(h) / ih);
    const int dw = std::max(1, int(iw * ratio)), dh = std::max(1, int(ih * ratio));
    x += (w - dw) / 2;
    y += (h - dh) / 2;
    for (int r = 0; r < dh; ++r)
        for (int q = 0; q < dw; ++q) {
            // Bilinear: thumbnails are close to display size.
            float fx = std::max(0.f, (q + .5f) / ratio - .5f), fy = std::max(0.f, (r + .5f) / ratio - .5f);
            int x0 = std::min(iw - 1, int(fx)), y0 = std::min(ih - 1, int(fy));
            int x1 = std::min(iw - 1, x0 + 1), y1 = std::min(ih - 1, y0 + 1);
            fx -= x0; fy -= y0;
            float top = src[y0 * iw + x0] * (1 - fx) + src[y0 * iw + x1] * fx;
            float low = src[y1 * iw + x0] * (1 - fx) + src[y1 * iw + x1] * fx;
            c.rect(x + q, y + r, 1, 1, uint8_t(top * (1 - fy) + low * fy + .5f));
        }
    return true;
}

struct Book {
    string path, title, author, ext, cover, shelf, key;
    string name;  // title inside the book, as saved with its words
    int progress = 0, words = 0, seconds = 0;
    long long opened = 0;
    bool finished = false;
};

static Book fromPath(const string &path) {
    Book b;
    b.path = path;
    size_t slash = path.rfind('/'), dot = path.rfind('.');
    b.title = cleanTitle(path.substr(slash + 1, dot - slash - 1));
    b.shelf = shelfOf(path);
    b.key = fold(b.title + " " + b.shelf);
    b.ext = path.substr(dot + 1);
    for (char &c : b.ext) c = toupper(c);
    return b;
}

struct App {
    string root;
    Font regular, bold;
    InkState st{};
    InkNode nodes[128];
    int count = 0;
    bool covers = true, englishFirst = false, sleepWord = true;
    int last = 0;  // action of the last tap
    Learn learn;
    std::vector<int> words;  // visible list
    int word = -1;
    std::vector<Book> all, recent, shown;
    std::vector<int> filtered;
    std::vector<string> shelves;  // "" means all books
    string shelf, query, typed;
    std::vector<std::pair<string, int>> days;  // date, minutes
    string stats[5];
    std::vector<string> chips;
    string action, target;  // non-empty action: finished

    bool init(const string &dir, const string &fonts) {
        root = dir;
        if (!regular.load(fonts + "/NotoSans-Regular.ttf") || !bold.load(fonts + "/NotoSans-Bold.ttf")) return false;
        st.page = 1;
        const string cat = slurp(root + "/catalog");
        for (size_t at = 0; at < cat.size();) {
            string p(cat.c_str() + at);
            at += p.size() + 1;
            if (p.rfind("/mnt/us/documents/", 0) == 0 && p.rfind('.') != string::npos && p.rfind('.') > p.rfind('/'))
                all.push_back(fromPath(p));
        }
        std::sort(all.begin(), all.end(), [](const Book &a, const Book &b) {
            int c = strcasecmp(a.title.c_str(), b.title.c_str());
            return c ? c < 0 : a.path < b.path;
        });
        for (auto &b : all) if (std::find(shelves.begin(), shelves.end(), b.shelf) == shelves.end()) shelves.push_back(b.shelf);
        std::sort(shelves.begin(), shelves.end(), [](const string &a, const string &b) { return fold(a) < fold(b); });
        shelves.insert(shelves.begin(), "");
        const int goal = atoi(slurp(root + "/goal").c_str());
        st.goal = goal >= 1 && goal <= 999 ? goal : 20;
        st.practice = std::max(0, std::min(2, atoi(slurp(root + "/practice").c_str())));
        readState();
        // Pages read with InkLeaf: path, title, words, seconds.
        for (auto &line : split(slurp(root + "/reading.tsv"), '\n')) {
            auto f = split(line, '\t');
            Book *b = f.size() == 4 ? find(f[0]) : nullptr;
            if (b) { b->name = fold(f[1]); b->words = atoi(f[2].c_str()); b->seconds = atoi(f[3].c_str()); }
        }
        learn.root = root;
        learn.load();
        learn.loadStudy();
        st.list = 1;
        update();
        return true;
    }
    Book *find(const string &path) {
        for (auto &b : all) if (b.path == path) return &b;
        return nullptr;
    }
    // Tab-separated snapshot saved by KOReader on exit. Everything is optional.
    void readState() {
        for (auto &s : stats) s = "–";
        stats[0] = std::to_string(all.size());
        stats[1] = "0";
        const string text = slurp(root + "/home.state");
        for (size_t at = 0; at < text.size();) {
            size_t end = std::min(text.find('\n', at), text.size());
            std::vector<string> f;
            for (size_t p = at; p <= end;) {
                size_t t = std::min(text.find('\t', p), end);
                f.push_back(text.substr(p, t - p));
                p = t + 1;
            }
            at = end + 1;
            if (f[0] == "book" && f.size() == 6) {
                const Book *known = find(f[1]);
                if (!known) continue;  // deleted since the last session
                Book b = *known;
                b.progress = std::max(0, std::min(100, atoi(f[2].c_str())));
                b.cover = f[3];
                if (!f[4].empty()) b.title = f[4];
                b.author = f[5];
                recent.push_back(b);
            } else if (f[0] == "read" && f.size() == 5) {
                if (Book *b = find(f[1])) {
                    b->progress = std::max(0, std::min(100, atoi(f[2].c_str())));
                    b->opened = atoll(f[3].c_str());
                    b->finished = f[4] == "1";
                }
            } else if (f[0] == "day" && f.size() == 3) {
                days.push_back({f[1], atoi(f[2].c_str())});
            } else if (f[0] == "history" && f.size() == 2) {
                historyCount = std::max(0, atoi(f[1].c_str()));
            } else if (f[0] == "stats" && f.size() == 6) {
                for (int i = 1; i < 4; ++i) stats[i] = f[i];
            } else if (f[0] == "options" && f.size() >= 3) {
                covers = f[2] == "1";
                englishFirst = f.size() > 3 && f[3] == "1";
                sleepWord = f.size() < 5 || f[4] == "1";
            }
        }
    }
    int historyCount = 0;

    static tm dayBefore(int n) {
        time_t now = time(nullptr);
        tm t = *localtime(&now);
        t.tm_mday -= n;
        t.tm_hour = 12;
        t.tm_isdst = -1;
        mktime(&t);
        return t;
    }
    int minutesOn(int daysAgo) const {
        const tm t = dayBefore(daysAgo);
        char key[16];
        strftime(key, sizeof key, "%Y-%m-%d", &t);
        int minutes = 0, seconds = 0;
        for (auto &d : days) if (d.first == key) minutes = d.second;
        for (auto &d : learn.study) if (d.date == key) seconds += d.seconds;
        return minutes + seconds / 60;
    }
    int lookedUp() const {  // since Monday
        int n = 0;
        for (int i = 0; i <= st.today; ++i) {
            const tm t = dayBefore(i);
            char key[16];
            strftime(key, sizeof key, "%Y-%m-%d", &t);
            for (auto &d : learn.study) if (d.date == key) n += d.lookups;
        }
        return n;
    }
    // Days in a row that met the goal. Today only counts once it is met.
    int streak() const {
        int n = minutesOn(0) >= st.goal;
        while (n < 400 && minutesOn(n + (minutesOn(0) < st.goal)) >= st.goal) ++n;
        return n;
    }
    // "All", then the three largest shelves; the open shelf is always one of them.
    void makeChips() {
        std::vector<std::pair<int, string>> sizes;
        for (auto &s : shelves) if (!s.empty()) {
            int n = 0;
            for (auto &b : all) n += b.shelf == s;
            sizes.push_back({n, s});
        }
        std::stable_sort(sizes.begin(), sizes.end(), [](const std::pair<int, string> &a, const std::pair<int, string> &b) { return a.first > b.first; });
        chips.assign(1, "");
        for (size_t i = 0; i < sizes.size() && i < 3; ++i) chips.push_back(sizes[i].second);
        if (std::find(chips.begin(), chips.end(), shelf) == chips.end()) chips.back() = shelf;
        st.chips = int(chips.size());
        st.chip = int(std::find(chips.begin(), chips.end(), shelf) - chips.begin());
        st.shelved = !shelf.empty();
    }
    // The book to go on with on a shelf: the last one opened that is not finished.
    const Book *nextBook() const {
        for (int i : filtered) if (all[i].opened && !all[i].finished) return &all[i];
        for (int i : filtered) if (!all[i].finished) return &all[i];
        return filtered.empty() ? nullptr : &all[filtered[0]];
    }
    int savedFrom(const Book &b) const {
        const string title = fold(b.title);
        int n = 0;
        for (auto &c : learn.cards) {
            const string from = fold(c.book);
            n += !from.empty() && (from == b.name || from == title || fold(cleanTitle(c.book)) == title);
        }
        return n;
    }
    static int pagesFor(size_t items, int rows) { return std::max(1, int(items + rows - 1) / rows); }

    void update() {
        st.rows = 7;
        st.pages = 1;
        st.due = int(learn.list(0).size());
        st.saved = int(learn.cards.size());
        st.has_last = historyCount > 0 && !recent.empty();
        shown.clear();
        if (st.tab == 1) makeChips();
        if (st.tab == 0) {
            auto push = [&](const Book &b) {
                if (shown.size() == 4) return;
                for (auto &s : shown) if (s.path == b.path) return;
                shown.push_back(b);
            };
            for (auto &b : recent) push(b);
            for (auto &b : all) push(b);
            for (size_t i = 0; i < shown.size(); ++i) st.progress[i] = shown[i].progress;
        } else if (st.tab == 1) {
            filtered.clear();
            const bool searching = st.view == INK_VIEW_SEARCH;
            const string wanted = fold(query);
            for (size_t i = 0; i < all.size(); ++i)
                if (searching ? !query.empty() && matches(all[i].key, wanted) : shelf.empty() || all[i].shelf == shelf) filtered.push_back(int(i));
            if (searching || !st.sort || st.view == INK_VIEW_PROGRESS)
                std::stable_sort(filtered.begin(), filtered.end(), [&](int a, int b) { return all[a].opened > all[b].opened; });
            if (st.view == INK_VIEW_SHELVES) {
                st.pages = pagesFor(shelves.size(), 8);
                st.page = std::max(1, std::min(st.pages, st.page));
            } else {
                const int rows = searching ? 5 : st.view == INK_VIEW_PROGRESS ? 6 : st.rows;
                st.pages = pagesFor(filtered.size(), rows);
                st.page = searching ? 1 : std::max(1, std::min(st.pages, st.page));
                for (size_t i = size_t(st.page - 1) * rows; i < filtered.size() && int(shown.size()) < rows; ++i)
                    shown.push_back(all[filtered[i]]);
            }
        }
        st.today = (dayBefore(0).tm_wday + 6) % 7;
        for (int i = 0; i < 7; ++i) st.week[i] = i <= st.today ? minutesOn(st.today - i) : 0;
        st.count = int(shown.size());
        if (st.tab == 1 && !filtered.empty()) st.finished = finished() * 1000 / int(filtered.size());
        if (st.tab == 1 && st.view == INK_VIEW_SHELVES) st.count = std::min(8, int(shelves.size()) - (st.page - 1) * 8);
        if (st.tab == 2 && st.view == INK_VIEW_WORDS) {
            words = learn.list(st.list);
            st.pages = std::max(1, (int(words.size()) + 6) / 7);
            st.page = std::max(1, std::min(st.pages, st.page));
            st.count = std::min(7, int(words.size()) - (st.page - 1) * 7);
        }
        st.phrase = st.view == INK_VIEW_TYPE && card() && Learn::form(*card()).find(' ') != string::npos;
        st.others = st.view == INK_VIEW_WORD && card() ? int(card()->others(2).size()) : 0;
        st.learned = card() && card()->streak >= Learn::kLearned;
        count = ink_layout(&st, nodes, 128);
    }

    int finished() const {
        int n = 0;
        for (int b : filtered) n += all[b].finished;
        return n;
    }
    void nextCard() {
        typed.clear();
        st.result = 0;
        st.view = learn.queue.empty() ? INK_VIEW_DONE : Learn::types(learn.cards[learn.queue[0]], st.practice) ? INK_VIEW_TYPE : INK_VIEW_FRONT;
    }
    const Card *card() const {
        if (st.tab != 2) return nullptr;
        if (st.view == INK_VIEW_WORD) return word >= 0 && word < int(learn.cards.size()) ? &learn.cards[word] : nullptr;
        const bool reviewing = st.view == INK_VIEW_FRONT || st.view == INK_VIEW_BACK || st.view == INK_VIEW_TYPE;
        return reviewing && !learn.queue.empty() ? &learn.cards[learn.queue[0]] : nullptr;
    }
    // Pick up words KOReader saved while home is open, but never in the middle of a review.
    bool refresh() {
        if (st.view || !learn.load()) return false;
        update();
        return true;
    }
    static string plural(int n) { return std::to_string(n) + (n == 1 ? " word" : " words"); }
    string learnText(const string &key, int slot) const {
        if (key == "@review") return plural(st.due) + " to review";
        if (key == "@goalline") return std::to_string(minutesOn(0)) + " of " + std::to_string(st.goal) + " min today";
        if (key == "@goaltext") return "goal " + std::to_string(st.goal) + " min a day";
        if (key == "@streakline") return streak() ? std::to_string(streak()) + "-day streak" : "";
        if (key == "@reached") {
            int n = 0;
            for (int i = 0; i <= st.today; ++i) n += st.week[i] >= st.goal;
            return std::to_string(n) + " of " + std::to_string(st.today + 1) + (st.today ? " days reached" : " day reached");
        }
        if (key == "@list") {
            static const char *names[] = {"Due", "Learning", "Known", "Phrases"};
            return string(names[slot]) + " " + std::to_string(learn.list(slot).size());
        }
        if (key == "@speedname" || key == "@speedlast") {
            const Book *b = nullptr;
            if (!recent.empty()) for (auto &x : all) if (x.path == recent[0].path && x.seconds >= 60) b = &x;
            if (key == "@speedname") return b ? "Speed in " + recent[0].title : "Reading speed";
            return b ? std::to_string(b->words * 60LL / b->seconds) + " words a minute" : "Read a few pages first";
        }
        if (key == "@goalnum") return std::to_string(st.goal);
        if (key == "@minutes") return slot <= st.today ? std::to_string(st.week[slot]) : "";
        if (key == "@day") return string("MonTueWedThuFriSatSun").substr(slot * 3, 3);
        if (key == "@duenum") return std::to_string(st.due);
        if (key == "@duewords") return st.due == 1 ? "word to" : "words to";
        if (key == "@donewords") return learn.done == 1 ? "word reviewed" : "words reviewed";
        if (key == "@total") return stats[3];
        if (key == "@lookedup") return std::to_string(lookedUp());
        if (key == "@due") return st.due ? plural(st.due) : st.saved ? "All done" : "No words yet";
        if (key == "@next") return learn.next();
        if (key == "@saved") return st.view ? plural(st.saved) : std::to_string(st.saved) + " saved, " + std::to_string(learn.list(2).size()) + " known";
        if (key == "@learned") return plural(int(learn.list(2).size()));
        if (key == "@session") return std::to_string(learn.done + 1) + " of " + std::to_string(learn.total);
        if (key == "@donenum") return std::to_string(learn.done);
        if (key == "@nextready") return st.due ? "now" : learn.cards.empty() ? "–" : "in " + learn.wait();
        if (key == "@continueread") return "Continue reading" + (recent.empty() ? "" : " " + recent[0].title);
        if (key == "@first") return std::to_string(learn.done - int(learn.missed.size()));
        if (key == "@missed") return std::to_string(learn.missed.size());
        const Card *c = card();
        if (st.view == INK_VIEW_WORDS) {
            const size_t i = size_t(st.page - 1) * 7 + slot;
            if (i < words.size()) c = &learn.cards[words[i]];
        }
        if (!c) return "";
        const bool en = englishFirst && !c->en.empty();
        if (key == "@word") return c->word;
        if (key == "@other") { auto list = c->others(2); return slot < int(list.size()) ? list[slot]->vi : ""; }
        if (key == "@meaning") return c->vi.empty() ? c->en : c->vi;
        if (st.view == INK_VIEW_TYPE) {
            if (key == "@sentence") return Learn::gap(*c, typed, st.result);
            if (key == "@count") { const string f = Learn::form(*c); return st.phrase ? std::to_string(std::count(f.begin(), f.end(), ' ') + 1) + " words" : ""; }
            if (key == "@letter") return "Show the first letter";
            if (key == "@verdict") return st.result == 1 ? "Correct" : typed.empty() ? "This is the word." : "Not quite. Look at the spelling.";
            if (key == "@typed") return st.result == 1 ? "Again in " + span(interval(c->streak + 1)) : typed.empty() ? "" : "You typed: " + typed;
            if (!st.result && key == "@second") return en ? c->vi : c->vi.empty() ? "" : Learn::mask(c->en, *c);
            if (!st.result && key == "@main" && (en || c->vi.empty())) return Learn::mask(c->en, *c);
        }
        if (key == "@main") return en ? c->en : !c->vi.empty() ? c->vi : !c->en.empty() ? c->en : "Not in the dictionaries";
        if (key == "@second") return en ? c->vi : c->vi.empty() ? "" : c->en;
        if (key == "@sound") return c->sound;
        if (key == "@sentence") return c->sentence;
        if (key == "@book") return c->book.empty() ? "" : "From " + c->book;
        if (key == "@origincap") return c->origin.empty() ? "" : "Word origin";
        if (key == "@metcap") return c->sentence.empty() ? "" : "Where you met it";
        if (key == "@origin") return c->origin;
        if (key == "@again") return "again in " + span(interval(c->streak + 1));
        if (key == "@when") return c->due <= Learn::now() ? "today" : "in " + span(c->due - Learn::now());
        return "";
    }

    // Every word of the query must appear somewhere.
    static bool matches(const string &key, const string &wanted) {
        for (auto &w : split(wanted, ' ')) if (key.find(w) == string::npos) return false;
        return true;
    }
    string libraryText(const string &key, int slot) const {
        if (key == "@shelftitle") return shelf.empty() ? "All books" : shelf;
        if (key == "@progresslink") return shelf + " progress  ›";
        if (key == "@books") return std::to_string(filtered.size()) + (filtered.size() == 1 ? " book" : " books");
        if (key == "@sorted") return st.sort ? "Sort:  Title" : "Sort:  Recent";
        if (key == "@chip") return slot >= int(chips.size()) ? "" : chips[slot].empty() ? "All" : chips[slot];
        if (key == "@finishedof") return std::to_string(finished()) + " of " + std::to_string(filtered.size()) + " finished";
        if (key == "@speed") {  // filtered is sorted by last opened here
            for (int b : filtered) if (all[b].seconds >= 60) return std::to_string(all[b].words * 60LL / all[b].seconds) + " words per minute";
            return "";
        }
        if (key == "@continue") {
            const Book *b = nextBook();
            return b ? (b->opened ? "Continue: " : "Start: ") + b->title : "No books here yet";
        }
        if (key == "@query") return query.empty() ? "Type part of a title" : query + "|";
        if (key == "@clear") return query.empty() ? "" : "Clear";
        if (key == "@empty") return query.empty() ? "You can leave out accents." : "No title contains \u201c" + query + "\u201d.";
        const size_t i = size_t(st.page - 1) * 8 + slot;
        if (i >= shelves.size()) return "";
        if (key == "@shelfname") return shelves[i].empty() ? "All books" : shelves[i];
        int total = 0, done = 0;
        for (auto &b : all) if (shelves[i].empty() || b.shelf == shelves[i]) { ++total; done += b.finished; }
        return done ? std::to_string(done) + " of " + std::to_string(total) + " finished" : std::to_string(total) + (total == 1 ? " book" : " books");
    }

    static string status() {
        char buf[48];
        time_t now = time(nullptr);
        strftime(buf, sizeof buf, "%H:%M", localtime(&now));
        string battery = slurp("/sys/class/power_supply/bd71827_bat/capacity");
        return battery.empty() ? buf : string(buf) + "   " + std::to_string(atoi(battery.c_str())) + "%";
    }
    string resolve(const InkNode &n) const {
        const string key = n.text ? n.text : "";
        if (key.empty() || key[0] != '@') return key;
        if (key == "@status") return status();
        if (key == "@pages") return std::to_string(st.page) + " of " + std::to_string(st.pages);
        if (key == "@value" && n.slot == 8) return st.practice == 1 ? "Cards only" : st.practice == 2 ? "Typing only" : "Cards and typing";
        if (key == "@value") return n.slot == 4 ? std::to_string(minutesOn(0)) + " min" : n.slot >= 0 && n.slot < 4 ? stats[n.slot] : "";
        if (st.tab == 2 || key == "@review" || key == "@goalline" || key == "@streakline") return learnText(key, n.slot);
        for (const char *k : {"@shelftitle", "@progresslink", "@books", "@clear", "@sorted", "@chip", "@finishedof", "@speed", "@continue", "@query", "@empty", "@shelfname", "@shelfinfo"})
            if (key == k) return libraryText(key, n.slot);
        if (n.slot < 0 || n.slot >= int(shown.size())) return "";
        const Book &b = shown[n.slot];
        if (key == "@title") return b.title;
        if (key == "@author") return b.author.empty() ? b.ext : b.author;
        if (key == "@found") return mark(b.title, query);
        if (key == "@mark") return "›";
        if (key == "@where") return b.shelf;
        if (key == "@pstate") {
            const int n = savedFrom(b);
            return progressOf(b) + (n ? ", " + plural(n) + " saved" : "");
        }
        return progressOf(b);
    }
    static string progressOf(const Book &b) { return b.finished ? "Finished" : b.progress ? std::to_string(b.progress) + "%" : b.opened ? "Started" : "New"; }
    void paint(Canvas &c) const {
        c.rect(0, 0, c.w, c.h, 255);
        int below = 0;  // where a flowing node continues
        for (int i = 0; i < count; ++i) {
            const InkNode &n = nodes[i];
            const int x = n.x * c.w / 1000, w = std::max(1, n.w * c.w / 1000), h = std::max(1, n.h * c.h / 1000);
            const int y = n.y * c.h / 1000 + (n.style & INK_FLOW ? below : 0);
            if (n.style & INK_BOX) { c.rect(x, y, w, h, n.style & INK_GREY ? 150 : 0); below = y + h; }
            else if (n.style == INK_COVER) {
                const Book &b = shown[n.slot];
                if (covers && drawCover(c, b.cover, x, y, w, h)) continue;
                c.rect(x, y, w, h, 0);
                c.rect(x + 4, y + 4, w - 8, h - 8, 255);
                const int pad = c.w / 50;
                drawWrapped(c, regular, bold, b.title, x + pad, y + h / 5, w - 2 * pad, h * 7 / 10, px(c, n.slot ? 16 : 18), INK_BOLD | INK_CENTER);
            }
            if (!(n.style & INK_TEXT)) continue;
            if (n.style & INK_FRAME) { c.rect(x, y, w, h, 0); c.rect(x + 3, y + 3, w - 6, h - 6, 255); }
            const string text = resolve(n);
            if (n.style & INK_FLOW && text.empty()) continue;
            if (n.style & INK_WRAP) below = y + drawWrapped(c, regular, bold, text, x, y, w, h, px(c, n.size), n.style);
            else {
                drawText(c, n.style & INK_BOLD ? bold : regular, text, x, y, w, h, px(c, n.size), n.style);
                below = y + h;
            }
        }
    }
    // The word to remember while the Kindle sleeps, or the last cover.
    void sleepScreen(Canvas &c, bool word) const {
        c.rect(0, 0, c.w, c.h, 255);
        const Card *k = word ? learn.remember() : nullptr;
        if (k) {
            drawText(c, regular, "Do you remember this word?", 0, c.h * 9 / 100, c.w, c.h / 25, px(c, 18), INK_CENTER);
            drawText(c, bold, k->word, c.w / 20, c.h * 27 / 100, c.w * 9 / 10, c.h / 10, px(c, 56), INK_CENTER);
            drawWrapped(c, regular, bold, k->sentence, c.w / 10, c.h * 42 / 100, c.w * 8 / 10, c.h * 36 / 100, px(c, 24), INK_CENTER);
        } else if (!covers || recent.empty() || !drawCover(c, recent[0].cover, c.w / 8, c.h / 8, c.w * 3 / 4, c.h * 5 / 8))
            drawText(c, bold, "InkLeaf", 0, c.h / 3, c.w, c.h / 6, px(c, 40), INK_CENTER);
        drawText(c, regular, "Press the power button to wake", 0, c.h * 91 / 100, c.w, c.h / 25, px(c, 16), INK_CENTER);
    }
    // Turn the tapped button black at once when the next screen needs time.
    void press(Canvas &c, int a) const {
        for (int i = count - 1; i >= 0; --i) {
            const InkNode &n = nodes[i];
            if (n.action != a) continue;
            const int x = n.x * c.w / 1000, y = n.y * c.h / 1000, x1 = std::min(c.w, x + n.w * c.w / 1000), y1 = std::min(c.h, y + n.h * c.h / 1000);
            for (int r = y; r < y1; ++r) for (int q = x; q < x1; ++q) { uint8_t &p = c.px[size_t(r) * c.w + q]; p = 255 - p; }
            return;
        }
    }
    static int px(const Canvas &c, int size) { return (size * c.w + 599) / 600; }  // matches KOReader's scaleBySize
    void banner(Canvas &c, const string &text) const {
        const int y = c.h * 916 / 1000;
        c.rect(0, y, c.w, c.h - y, 0);
        drawText(c, bold, text, c.w / 20, y, c.w * 9 / 10, c.h - y, px(c, 18), INK_CENTER | INK_INVERSE);
    }

    // Returns true if the screen changed or the app finished.
    bool act(int a) {
        const bool sure = st.confirm && a == INK_REMOVE;
        st.confirm = a == INK_REMOVE && !sure;
        if (a == INK_EXIT) action = "exit";
        else if (a == INK_FILES) action = "files";
        else if (a == INK_TAB + 3) action = "settings";
        else if (a == INK_PREV || a == INK_NEXT) {
            int next = st.page + (a == INK_NEXT ? 1 : -1);
            const bool paged = st.tab == 1 ? st.view != INK_VIEW_SEARCH : st.tab == 2 && st.view == INK_VIEW_WORDS;
            if (!paged || next < 1 || next > st.pages) return false;
            st.page = next;
        } else if (a >= INK_TAB && a < INK_TAB + 3) {
            if (st.tab == a - INK_TAB && !st.view) return false;
            st.tab = a - INK_TAB;
            st.view = 0;
            st.page = 1;
            learn.load();
        } else if (a == INK_SORT) {
            st.sort = !st.sort;
            st.page = 1;
        } else if (a == INK_SHELVES || a == INK_SEARCH || a == INK_PROGRESS) {
            st.view = a == INK_SHELVES ? INK_VIEW_SHELVES : a == INK_SEARCH ? INK_VIEW_SEARCH : INK_VIEW_PROGRESS;
            st.page = 1;
        } else if (a >= INK_SHELF && a < INK_SHELF + 8 && size_t(st.page - 1) * 8 + a - INK_SHELF < shelves.size()) {
            shelf = shelves[size_t(st.page - 1) * 8 + a - INK_SHELF];
            st.view = 0;
            st.page = 1;
        } else if (a >= INK_CHIP && a < INK_CHIP + int(chips.size()) && a < INK_CHIP + 4) {
            shelf = chips[a - INK_CHIP];
            st.page = 1;
        } else if (a == INK_CONTINUE) {
            const Book *b = nextBook();
            if (!b) return false;
            action = "open";
            target = b->path;
        } else if (st.view == INK_VIEW_TYPE && a >= INK_KEY && a < INK_KEY_LAYER) {
            if (a == INK_KEY_DELETE) { if (typed.empty()) return false; typed.pop_back(); }
            else if (a < INK_KEY + 26 && typed.size() < 20) typed += char('a' + a - INK_KEY);
            else if (a == INK_KEY_SPACE && !typed.empty() && typed.size() < 20) typed += ' ';
            else return false;
        } else if (a == INK_LETTER && card()) typed = Learn::lower(Learn::form(*card())).substr(0, 1);
        else if (a == INK_CHECK && card()) {
            if (typed.empty()) return false;
            st.result = Learn::right(*card(), typed) ? 1 : 2;
        } else if (a == INK_UNKNOWN) { typed.clear(); st.result = 2; }
        else if (a == INK_NEXTCARD && st.result && card()) { learn.answer(st.result == 1); nextCard(); }
        else if (a >= INK_USE && a < INK_USE + 2 && st.view == INK_VIEW_WORD && card() && a - INK_USE < st.others)
            learn.choose(learn.cards[word], card()->others(2)[a - INK_USE]->vi);
        else if (a == INK_PRACTICE) {
            st.practice = (st.practice + 1) % 3;
            if (FILE *f = fopen((root + "/practice").c_str(), "wb")) { fprintf(f, "%d\n", st.practice); fclose(f); }
        } else if (a == INK_KEY_LAYER) st.digits = !st.digits;
        else if (a >= INK_KEY && a <= INK_KEY_CLEAR) {
            if (a == INK_KEY_CLEAR) query.clear();
            else if (a == INK_KEY_DELETE) { if (!query.empty()) query.pop_back(); }
            else if (query.size() < 30) query += a == INK_KEY_SPACE ? ' ' : char(a - INK_KEY < 26 ? 'a' + a - INK_KEY : '0' + a - INK_KEY - 26);
        } else if (a == INK_GOAL) { st.tab = 2; st.view = INK_VIEW_GOAL; }
        else if (a >= INK_MINUTES && a < INK_MINUTES + 4) {
            static const int values[] = {10, 20, 30, 45};
            st.goal = values[a - INK_MINUTES];
            if (FILE *f = fopen((root + "/goal").c_str(), "wb")) { fprintf(f, "%d\n", st.goal); fclose(f); }
        } else if (a == INK_REVIEW) {
            learn.start();
            if (!learn.total) return false;
            st.result = 0;
            st.tab = 2;
            nextCard();
        } else if (a == INK_SHOW) st.view = INK_VIEW_BACK;
        else if ((a == INK_GOT || a == INK_FORGOT) && !learn.queue.empty()) {
            learn.answer(a == INK_GOT);
            nextCard();
        } else if (a == INK_BACK) {
            if (st.view == INK_VIEW_TYPE && st.result && card()) learn.answer(st.result == 1);  // already checked
            st.view = st.view == INK_VIEW_WORD ? INK_VIEW_WORDS : 0;
        } else if (a == INK_STATS) st.view = INK_VIEW_STATS;
        else if (a == INK_KNOW && card()) {
            learn.review(word, "know");
            st.view = INK_VIEW_WORDS;
        } else if (a == INK_REMOVE && card()) {
            if (sure) { learn.remove(word); st.view = INK_VIEW_WORDS; }
        } else if (a == INK_READ && !recent.empty()) {
            action = "open";
            target = recent[0].path;
        } else if (a >= INK_LIST && a < INK_LIST + 4) {
            st.list = a - INK_LIST;
            st.view = INK_VIEW_WORDS;
            st.page = 1;
        } else if (a >= INK_WORD && a < INK_WORD + 7 && size_t(st.page - 1) * 7 + a - INK_WORD < words.size()) {
            word = words[size_t(st.page - 1) * 7 + a - INK_WORD];
            st.view = INK_VIEW_WORD;
        } else if (a >= INK_OPEN && a < INK_OPEN + 10 && a - INK_OPEN < int(shown.size())) {
            action = "open";
            target = shown[a - INK_OPEN].path;
        } else return false;
        if (action.empty()) update();
        return true;
    }
    bool tap(int x, int y) { return act(last = ink_hit(nodes, count, x, y)); }
    string farewell() const {
        if (action == "open") {
            for (auto *list : {&shown, &recent, &all})
                for (auto &b : *list) if (b.path == target) return "Opening  " + b.title;
        }
        return action == "exit" ? "Closing" : "Loading";
    }
    bool save() const {
        const string path = root + "/home.action";
        FILE *f = fopen((path + ".new").c_str(), "wb");
        if (!f) return false;
        bool ok = fprintf(f, "%s\n%s\n", action.c_str(), target.c_str()) > 0;
        return !fclose(f) && ok && !rename((path + ".new").c_str(), path.c_str());
    }
};

#ifdef __linux__
#include "kindle.h"
#endif

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    App app;
    if (!app.init(argv[1], argv[2])) { fprintf(stderr, "InkLeaf home: fonts unavailable\n"); return 3; }
    if (argc == 4 && !strcmp(argv[3], "--names")) {  // test mode
        for (auto &b : app.all) printf("%s\t%s\t%s\n", b.path.c_str(), b.title.c_str(), b.key.c_str());
        return 0;
    }
    // Test mode: home <root> <fonts> --sim out.pgm [x,y | swipe-left | swipe-right]...
    if (argc >= 5 && !strcmp(argv[3], "--sim")) {
        bool sleep = false;
        for (int i = 5; i < argc && app.action.empty(); ++i) {
            int x, y;
            if (!strcmp(argv[i], "sleep")) sleep = true;
            if (!strcmp(argv[i], "swipe-left")) app.act(INK_NEXT);
            else if (!strcmp(argv[i], "swipe-right")) app.act(INK_PREV);
            else if (sscanf(argv[i], "%d,%d", &x, &y) == 2) app.tap(x, y);
        }
        Canvas c(1072, 1448);
        app.paint(c);
        if (sleep) app.sleepScreen(c, app.sleepWord);
        if (!app.action.empty()) { app.press(c, app.last); app.banner(c, app.farewell()); if (!app.save()) return 4; }
        FILE *f = fopen(argv[4], "wb");
        if (!f) return 4;
        fprintf(f, "P5 %d %d 255\n", c.w, c.h);
        fwrite(c.px.data(), 1, c.px.size(), f);
        return fclose(f) ? 4 : 0;
    }
#ifdef __linux__
    const int status = runKindle(app);
    // Printed after the touchscreen and display are released.
    timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    if (!status) printf("ok %lld\n", (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000);
    return status;
#else
    return 2;
#endif
}
