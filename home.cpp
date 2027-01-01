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

static void drawText(Canvas &c, const Font &font, const string &s, int x, int y, int w, int h, int size, int flags) {
    const float scale = stbtt_ScaleForMappingEmToPixels(&font.info, size);
    auto advance = [&](int cp, int next) {
        int adv, lsb;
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
    float pen = x + (flags & INK_CENTER ? (w - width) / 2 : 0);
    const int ink = flags & INK_INVERSE ? 255 : 0;
    for (size_t i = 0; i < cps.size(); ++i) {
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
    string path, title, author, ext, cover;
    int progress = 0;
};

static Book fromPath(const string &path) {
    Book b;
    b.path = path;
    size_t slash = path.rfind('/'), dot = path.rfind('.');
    b.title = path.substr(slash + 1, dot - slash - 1);
    for (char &c : b.title) if (c == '_' || (unsigned char)c < 32) c = ' ';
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
    bool covers = true;
    std::vector<Book> all, recent, shown;
    std::vector<int> filtered;
    string stats[5];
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
        readState();
        update();
        return true;
    }
    const Book *find(const string &path) const {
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
            } else if (f[0] == "history" && f.size() == 2) {
                historyCount = std::max(0, atoi(f[1].c_str()));
            } else if (f[0] == "stats" && f.size() == 6) {
                for (int i = 1; i < 4; ++i) stats[i] = f[i];
                char today[16];
                time_t now = time(nullptr);
                strftime(today, sizeof today, "%Y-%m-%d", localtime(&now));
                stats[4] = f[5] == today ? f[4] : "0h 00m";
            } else if (f[0] == "options" && f.size() == 3) {
                st.compact = f[1] == "1";
                covers = f[2] == "1";
            }
        }
    }
    int historyCount = 0;

    void update() {
        st.rows = 7 + 2 * st.compact;
        shown.clear();
        if (st.tab == 0) {
            auto push = [&](const Book &b) {
                if (shown.size() == 4) return;
                for (auto &s : shown) if (s.path == b.path) return;
                shown.push_back(b);
            };
            for (auto &b : recent) push(b);
            st.has_last = historyCount > 0 && !recent.empty();
            st.recent = historyCount >= 4 && shown.size() == 4;
            for (auto &b : all) push(b);
            for (size_t i = 0; i < shown.size(); ++i) st.progress[i] = shown[i].progress;
        } else if (st.tab == 1) {
            filtered.clear();
            for (size_t i = 0; i < all.size(); ++i) {
                int kind = all[i].ext == "EPUB" ? 1 : all[i].ext == "PDF" ? 2 : 3;
                if (!st.filter || st.filter == kind) filtered.push_back(int(i));
            }
            st.pages = std::max(1, (int(filtered.size()) + st.rows - 1) / st.rows);
            st.page = std::max(1, std::min(st.pages, st.page));
            for (size_t i = size_t(st.page - 1) * st.rows; i < filtered.size() && int(shown.size()) < st.rows; ++i)
                shown.push_back(all[filtered[i]]);
        }
        st.count = int(shown.size());
        count = ink_layout(&st, nodes, 128);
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
        if (key == "@pages") return std::to_string(st.page) + " / " + std::to_string(st.pages) + "   ·   " + std::to_string(filtered.size());
        if (key == "@value") return n.slot >= 0 && n.slot < 5 ? stats[n.slot] : "";
        if (n.slot < 0 || n.slot >= int(shown.size())) return "";
        const Book &b = shown[n.slot];
        if (key == "@title") return b.title;
        if (key == "@author") return b.author.empty() ? b.ext : b.author;
        if (key == "@percent") return b.progress ? std::to_string(b.progress) + "% read" : "Open book  ›";
        return st.tab == 0 && b.progress ? std::to_string(b.progress) + "%" : b.ext;
    }
    void paint(Canvas &c) const {
        c.rect(0, 0, c.w, c.h, 255);
        for (int i = 0; i < count; ++i) {
            const InkNode &n = nodes[i];
            const int x = n.x * c.w / 1000, y = n.y * c.h / 1000;
            const int w = std::max(1, n.w * c.w / 1000), h = std::max(1, n.h * c.h / 1000);
            if (n.style == INK_BOX) c.rect(x, y, w, h, 0);
            else if (n.style == INK_COVER) {
                const Book &b = shown[n.slot];
                if (covers && drawCover(c, b.cover, x, y, w, h)) continue;
                c.rect(x, y, w, h, 0);
                c.rect(x + 8, y + 8, w - 16, h - 16, 255);
                drawText(c, bold, b.ext, x, y, w, h, px(c, 18), INK_CENTER);
            } else if (n.style & INK_TEXT)
                drawText(c, n.style & INK_BOLD ? bold : regular, resolve(n), x, y, w, h, px(c, n.size), n.style);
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
        if (a == INK_EXIT) action = "exit";
        else if (a == INK_FILES) action = "files";
        else if (a == INK_TAB + 3) action = "settings";
        else if (a == INK_PREV || a == INK_NEXT) {
            int next = st.page + (a == INK_NEXT ? 1 : -1);
            if (st.tab != 1 || next < 1 || next > st.pages) return false;
            st.page = next;
        } else if (a >= INK_TAB && a < INK_TAB + 3) {
            if (st.tab == a - INK_TAB) return false;
            st.tab = a - INK_TAB;
        } else if (a >= INK_FILTER && a < INK_FILTER + 4) {
            st.filter = a - INK_FILTER;
            st.page = 1;
        } else if (a >= INK_OPEN && a < INK_OPEN + 10 && a - INK_OPEN < int(shown.size())) {
            action = "open";
            target = shown[a - INK_OPEN].path;
        } else return false;
        if (action.empty()) update();
        return true;
    }
    bool tap(int x, int y) { return act(ink_hit(nodes, count, x, y)); }
    string farewell() const {
        if (action == "open") for (auto &b : shown) if (b.path == target) return "Opening  " + b.title;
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
    // Test mode: home <root> <fonts> --sim out.pgm [x,y | swipe-left | swipe-right]...
    if (argc >= 5 && !strcmp(argv[3], "--sim")) {
        for (int i = 5; i < argc && app.action.empty(); ++i) {
            int x, y;
            if (!strcmp(argv[i], "swipe-left")) app.act(INK_NEXT);
            else if (!strcmp(argv[i], "swipe-right")) app.act(INK_PREV);
            else if (sscanf(argv[i], "%d,%d", &x, &y) == 2) app.tap(x, y);
        }
        Canvas c(1072, 1448);
        app.paint(c);
        if (!app.action.empty()) { app.banner(c, app.farewell()); if (!app.save()) return 4; }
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
