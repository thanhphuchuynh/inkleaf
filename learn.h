// Saved words for the native screen. cards.tsv is written by learn.lua; answers
// are appended to reviews.tsv and reach KOReader's database later. Keep the
// intervals and session rules equal to learn.lua (`make test` compares them).
#pragma once

struct Card {
    string word, book, sound, vi, en, sentence, origin;
    long long due = 0, last = 0;
    int streak = 0;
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
    static constexpr int kLearned = 6, kKnown = 8, kSession = 10;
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
            if ((f.size() != 11 && f.size() != 12) || f[0].empty()) continue;
            Card c;
            c.word = f[0]; c.due = atoll(f[1].c_str()); c.streak = atoi(f[2].c_str()); c.last = atoll(f[4].c_str());
            c.book = f[5]; c.vi = f[8]; c.en = f[9]; c.sentence = f[10];
            if (f.size() == 12) c.origin = f[11];
            c.sound = f[6] + (f[6].empty() || f[7].empty() ? "" : "    ") + f[7];
            cards.push_back(c);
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
    std::vector<int> list(int kind) const {  // 0 due, 1 learning, 2 learned
        std::vector<int> out;
        const long long t = now();
        for (size_t i = 0; i < cards.size(); ++i) {
            const Card &c = cards[i];
            if (kind == 0 ? c.due <= t : (c.streak >= kLearned) == (kind == 2)) out.push_back(int(i));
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
    // Only called with an index that is no longer used afterwards.
    void remove(int i) { if (review(i, "remove")) cards.erase(cards.begin() + i); }
    string next() const { return cards.empty() ? "No saved words yet" : "Next words in " + wait(); }
    string wait() const {
        long long first = cards[0].due;
        for (auto &c : cards) first = std::min(first, c.due);
        return span(first - now());
    }
};
