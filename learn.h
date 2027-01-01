// Saved words for the native screen. cards.tsv is written by learn.lua; answers
// are appended to reviews.tsv and reach KOReader's database later. Keep the
// intervals and session rules equal to learn.lua (`make test` compares them).
#pragma once

struct Card {
    struct Sense { string kind, vi, en; };
    string word, book, ipa, sound, vi, en, sentence, origin;
    std::vector<Sense> senses;  // for words with several meanings
    long long due = 0, last = 0;
    int streak = 0;
    bool use(const string &wanted) {
        for (auto &s : senses) if (s.vi == wanted) {
            vi = s.vi; en = s.en;
            sound = ipa + (ipa.empty() || s.kind.empty() ? "" : "    ") + s.kind;
            return true;
        }
        return false;
    }
    // The next meanings after the one in use. Same order as learn.lua.
    std::vector<const Sense *> others(size_t most) const {
        std::vector<const Sense *> out;
        size_t at = senses.size();
        for (size_t i = 0; i < senses.size(); ++i) if (senses[i].vi == vi) at = i + 1;
        for (size_t i = 0; i < senses.size() && out.size() < most; ++i) {
            const Sense &s = senses[(at + i) % senses.size()];
            const bool shown = s.vi == vi || std::any_of(out.begin(), out.end(), [&](const Sense *o) { return o->vi == s.vi; });
            if (!shown) out.push_back(&s);  // noun and adjective can share one
        }
        return out;
    }
};

static long long interval(int streak) {
    static const long long steps[] = {300, 1800, 43200, 86400, 172800, 345600, 604800, 1296000};
    return streak < 8 ? steps[std::max(0, streak)] : 2592000LL << std::min(streak - 8, 6);
}

static string span(long long s) {
    auto up = [&](long long unit) { return std::max(1LL, (s + unit - 1) / unit); };
    if (s < 3600) return std::to_string(up(60)) + " min";
    if (s < 86400) return std::to_string(up(3600)) + " h";
    return std::to_string(up(86400)) + (up(86400) == 1 ? " day" : " days");
}

static std::vector<string> split(const string &s, char by) {
    std::vector<string> out;
    for (size_t at = 0;;) {
        const size_t end = s.find(by, at);
        out.push_back(s.substr(at, end == string::npos ? end : end - at));
        if (end == string::npos) return out;
        at = end + 1;
    }
}

// Time spent on reviews and words looked up, one line per event in study.tsv.
struct Study { string date; int seconds, lookups; };

struct Learn {
    static constexpr int kLearned = 6, kKnown = 8, kSession = 10, kTyped = 2;
    string root;
    std::vector<Card> cards;
    std::vector<int> queue, missed;
    int total = 0, done = 0;
    long long stamp = -1, mark = 0;
    std::vector<Study> study;

    static long long now() { return time(nullptr); }
    static void apply(Card &c, const string &kind, long long at) {
        c.streak = kind == "got" ? c.streak + 1 : kind == "know" ? std::max(c.streak, int(kKnown)) : 0;
        c.last = at;
        c.due = at + interval(c.streak);
    }
    // True if the file changed since the last call. KOReader may write it while home is open.
    bool load() {
        struct stat st;
        const long long seen = stat((root + "/cards.tsv").c_str(), &st) ? 0 : (long long)st.st_mtime * 1000003 + st.st_size;
        if (seen == stamp) return false;
        stamp = seen;
        cards.clear();
        queue.clear();
        for (auto &line : split(slurp(root + "/cards.tsv"), '\n')) {
            auto f = split(line, '\t');
            if (f.size() < 11 || f.size() > 13 || f[0].empty()) continue;
            Card c;
            c.word = f[0]; c.due = atoll(f[1].c_str()); c.streak = atoi(f[2].c_str()); c.last = atoll(f[4].c_str());
            c.book = f[5]; c.vi = f[8]; c.en = f[9]; c.sentence = f[10];
            if (f.size() > 11) c.origin = f[11];
            c.ipa = f[6];
            if (f.size() == 13 && !f[12].empty()) {
                auto parts = split(f[12], '|');
                for (size_t i = 0; i + 2 < parts.size(); i += 3) c.senses.push_back({parts[i], parts[i + 1], parts[i + 2]});
            }
            c.sound = f[6] + (f[6].empty() || f[7].empty() ? "" : "    ") + f[7];
            cards.push_back(c);
        }
        for (auto &line : split(slurp(root + "/choices.tsv"), '\n')) {  // meanings chosen by hand
            auto f = split(line, '\t');
            if (f.size() == 2) for (auto &c : cards) if (c.word == f[0]) c.use(f[1]);
        }
        std::vector<long long> before;
        for (auto &c : cards) before.push_back(c.last);
        for (auto &line : split(slurp(root + "/reviews.tsv"), '\n')) {
            auto f = split(line, '\t');
            if (f.size() != 3) continue;
            for (size_t i = 0; i < cards.size(); ++i)
                if (cards[i].word == f[0] && atoll(f[2].c_str()) > before[i]) {
                    if (f[1] == "remove") cards[i].word.clear();
                    else apply(cards[i], f[1], atoll(f[2].c_str()));
                }
        }
        cards.erase(std::remove_if(cards.begin(), cards.end(), [](const Card &c) { return c.word.empty(); }), cards.end());
        return true;
    }
    void loadStudy() {
        study.clear();
        for (auto &line : split(slurp(root + "/study.tsv"), '\n')) {
            auto f = split(line, '\t');
            if (f.size() == 3) study.push_back({f[0], std::max(0, atoi(f[1].c_str())), std::max(0, atoi(f[2].c_str()))});
        }
    }
    // Long pauses are not study time.
    void spend() {
        const long long t = now(), seconds = std::max(0LL, std::min(60LL, t - mark));
        mark = t;
        if (!seconds) return;
        char today[16];
        const time_t at = t;
        strftime(today, sizeof today, "%Y-%m-%d", localtime(&at));
        study.push_back({today, int(seconds), 0});
        if (FILE *f = fopen((root + "/study.tsv").c_str(), "ab")) { fprintf(f, "%s\t%lld\t0\n", today, seconds); fclose(f); }
    }
    std::vector<int> list(int kind) const {  // 0 due, 1 learning, 2 learned, 3 phrases
        std::vector<int> out;
        const long long t = now();
        for (size_t i = 0; i < cards.size(); ++i) {
            const Card &c = cards[i];
            if (kind == 0 ? c.due <= t : kind == 3 ? c.word.find(' ') != string::npos : (c.streak >= kLearned) == (kind == 2)) out.push_back(int(i));
        }
        std::sort(out.begin(), out.end(), [&](int a, int b) {
            if (!kind && cards[a].due != cards[b].due) return cards[a].due < cards[b].due;
            return cards[a].word < cards[b].word;
        });
        return out;
    }
    void start() {
        queue = list(0);
        if (queue.size() > size_t(kSession)) queue.resize(kSession);
        total = int(queue.size());
        done = 0;
        mark = now();
        missed.clear();
    }
    bool review(int i, const char *kind) {
        const long long t = now();
        FILE *f = fopen((root + "/reviews.tsv").c_str(), "ab");
        if (!f) return false;
        const bool ok = fprintf(f, "%s\t%s\t%lld\n", cards[i].word.c_str(), kind, t) > 0;
        if (fclose(f) || !ok) return false;
        apply(cards[i], kind, t);
        return true;
    }
    void answer(bool got) {
        const int i = queue.front();
        if (!review(i, got ? "got" : "forgot")) { fprintf(stderr, "InkLeaf home: review not saved\n"); return; }
        spend();
        queue.erase(queue.begin());
        if (got) { ++done; return; }
        queue.push_back(i);
        if (std::find(missed.begin(), missed.end(), i) == missed.end()) missed.push_back(i);
    }
    void choose(Card &c, const string vi) {
        c.use(vi);
        if (FILE *f = fopen((root + "/choices.tsv").c_str(), "ab")) { fprintf(f, "%s\t%s\n", c.word.c_str(), vi.c_str()); fclose(f); }
    }
    // Only called with an index that is no longer used afterwards.
    void remove(int i) { if (review(i, "remove")) cards.erase(cards.begin() + i); }
    static string lower(string s) { for (char &c : s) if (c >= 'A' && c <= 'Z') c += 32; return s; }
    static bool letter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
    // The form of the word that stands in its sentence.
    static string form(const Card &c) {
        const size_t a = c.sentence.find('\1'), b = c.sentence.find('\2', a == string::npos ? 0 : a);
        return a == string::npos || b == string::npos ? c.word : c.sentence.substr(a + 1, b - a - 1);
    }
    // Practice 0: cards, then typing for words remembered twice; 1 cards; 2 typing.
    static bool types(const Card &c, int practice) {
        const string f = form(c);
        return practice != 1 && (practice == 2 || c.streak >= kTyped) && !(c.vi + c.en).empty() && !f.empty() && f.size() < 20 && std::all_of(f.begin(), f.end(), [](char x) { return letter(x) || x == ' '; })
            && std::count(c.sentence.begin(), c.sentence.end(), '\1') < 2;
    }
    static bool right(const Card &c, const string &typed) {
        string text;
        for (char x : typed) if (x != ' ' || (!text.empty() && text.back() != ' ')) text += x;
        if (!text.empty() && text.back() == ' ') text.pop_back();
        return lower(text) == lower(form(c)) || lower(text) == lower(c.word);
    }
    // Hide the answer where a definition uses it.
    static string mask(const string &text, const Card &c) {
        auto stem = [](string w) { w = lower(w.substr(0, w.find(' '))); if (w.size() > 3) w.pop_back(); return w; };
        const string a = stem(c.word), b = stem(form(c));
        string out;
        for (size_t i = 0; i < text.size();) {
            size_t n = 0;
            while (i + n < text.size() && letter(text[i + n])) ++n;
            if (!n) { out += text[i++]; continue; }
            const string w = text.substr(i, n), low = lower(w);
            out += !low.compare(0, a.size(), a) || !low.compare(0, b.size(), b) ? "____" : w;
            i += n;
        }
        return out;
    }
    static string gap(const Card &c, const string &text, int result) {
        const string shown = "\1" + (result ? form(c) : text.empty() ? "______" : text + "_") + "\2";
        const size_t a = c.sentence.find('\1'), b = c.sentence.find('\2', a == string::npos ? 0 : a);
        return a == string::npos || b == string::npos ? shown : c.sentence.substr(0, a) + shown + c.sentence.substr(b + 1);
    }
    // A word for the sleep screen: one still being learned, if possible. Same rule as sleep.lua.
    const Card *remember() const {
        std::vector<const Card *> learning;
        for (auto &c : cards) if (c.streak < kLearned && !c.sentence.empty()) learning.push_back(&c);
        if (learning.empty()) for (auto &c : cards) learning.push_back(&c);
        return learning.empty() ? nullptr : learning[now() / 7 % learning.size()];
    }
    string next() const { return cards.empty() ? "Hold a word in a book to save it here." : "Next words in " + wait(); }
    string wait() const {
        long long first = cards[0].due;
        for (auto &c : cards) first = std::min(first, c.due);
        return span(first - now());
    }
};
