// Readable titles, shelves and accent-free search. Keep equal to library.lua.
#pragma once

static std::vector<int> codepoints(const string &s);

static string fold(const string &s) {
    static const struct { char base; const char *letters; } groups[] = {
        {'a', "àáảãạăằắẳẵặâầấẩẫậÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬ"}, {'e', "èéẻẽẹêềếểễệÈÉẺẼẸÊỀẾỂỄỆ"}, {'i', "ìíỉĩịÌÍỈĨỊ"},
        {'o', "òóỏõọôồốổỗộơờớởỡợÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢ"}, {'u', "ùúủũụưừứửữựÙÚỦŨỤƯỪỨỬỮỰ"}, {'y', "ỳýỷỹỵỲÝỶỸỴ"}, {'d', "đĐ"}};
    static std::vector<std::pair<int, char>> map;
    if (map.empty())
        for (auto &g : groups) for (int c : codepoints(g.letters)) map.push_back({c, g.base});
    string out;
    for (size_t i = 0; i < s.size();) {
        size_t n = 1;
        if ((unsigned char)s[i] >= 192) while (i + n < s.size() && (s[i + n] & 0xC0) == 0x80) ++n;
        const string ch = s.substr(i, n);
        i += n;
        if (n == 1) { out += ch[0] >= 'A' && ch[0] <= 'Z' ? char(ch[0] + 32) : ch[0]; continue; }
        const int cp = codepoints(ch)[0];
        if (cp >= 0x300 && cp <= 0x36F) continue;  // combining accents
        char base = 0;
        for (auto &m : map) if (m.first == cp) base = m.second;
        if (base) out += base; else out += ch;
    }
    return out;
}

static string cleanTitle(const string &name) {
    string t = name;
    for (size_t at; (at = t.find("&_039_")) != string::npos;) t.replace(at, 6, "'");
    size_t key = t.rfind("-cdeKey_");
    if (key != string::npos && key + 8 < t.size() &&
        std::all_of(t.begin() + key + 8, t.end(), [](unsigned char c) { return isalnum(c); })) t.erase(key);
    if (t.size() > 4 && !strcasecmp(t.c_str() + t.size() - 4, ".pdf")) t.erase(t.size() - 4);
    auto blank = [](unsigned char c) { return c == ' ' || (c >= 9 && c <= 13); };
    if (t[0] == '[' && t.find(']') != string::npos) {
        t.erase(0, t.find(']') + 1);
        while (!t.empty() && blank(t[0])) t.erase(0, 1);
    }
    const size_t brace = t.find('{');
    if (brace != string::npos && brace > 0) t.erase(brace);
    if (!t.empty() && t.back() == ')') {
        const size_t open = t.rfind('(');
        const size_t digits = open == string::npos ? 0 : t.size() - open - 2;
        if (digits >= 1 && digits <= 2 && isdigit((unsigned char)t[open + 1]) && isdigit((unsigned char)t[t.size() - 2])) {
            t.erase(open);
            while (!t.empty() && blank(t.back())) t.pop_back();
        }
    }
    string out;
    for (unsigned char c : t) {
        if (c == '_' || c < 32 || c == 127) c = ' ';
        if (c != ' ' || (!out.empty() && out.back() != ' ')) out += char(c);
    }
    if (!out.empty() && out.back() == ' ') out.pop_back();
    // "Atomic Habits by James Clear (James Clear) (books-here.com)" is "Atomic Habits".
    auto tail = [&](char open, char close) {  // where a last " (...)" starts; 0: none
        if (out.size() < 4 || out.back() != close) return size_t(0);
        const size_t at = out.find_last_of(string{open, close}, out.size() - 2);
        return at != string::npos && at > 1 && out[at] == open && out[at - 1] == ' ' ? at - 1 : size_t(0);
    };
    if (const size_t at = tail('[', ']')) out.erase(at);
    if (const size_t at = tail('(', ')'))
        if (out.find(' ', at + 1) == string::npos && out.find('.', at) != string::npos) out.erase(at);
    if (out.size() > 4 && !out.compare(out.size() - 4, 4, " PDF")) out.erase(out.size() - 4);
    if (const size_t at = tail('(', ')')) {
        const string inner = out.substr(at + 2, out.size() - at - 3), rest = out.substr(0, at);
        if (!inner.empty() && fold(rest).find(fold(inner)) != string::npos) {
            out = rest;
            const string whole = fold(out), by = " by " + fold(inner);
            if (whole.size() > by.size() && !whole.compare(whole.size() - by.size(), by.size(), by) && out.size() > inner.size() + 4) out.erase(out.size() - inner.size() - 4);
        }
    }
    if (out.find(' ') == string::npos && out.find('-') != string::npos) {
        for (char &c : out) if (c == '-') c = ' ';
        if (out[0] >= 'a' && out[0] <= 'z') out[0] -= 32;
    }
    return out.empty() ? name : out;
}

static string shelfOf(const string &path) {
    const size_t from = sizeof "/mnt/us/documents/" - 1, slash = path.find('/', from);
    if (slash == string::npos) return "Other";
    string name = path.substr(from, slash - from);
    if (name == "tiengviet") return "Tiếng Việt";
    if (name == "truyen") return "Truyện";
    for (char &c : name) if (c == '_' || (unsigned char)c < 32 || c == 127) c = ' ';
    if (name[0] >= 'a' && name[0] <= 'z') name[0] -= 32;
    return name;
}

// Put \3 and \4 around the first part of a title that matches, for the underline.
static string mark(const string &title, const string &query) {
    string word = fold(query);
    word.erase(0, word.find_first_not_of(' '));
    word = word.substr(0, word.find(' '));
    if (word.empty()) return title;
    std::vector<size_t> at;
    for (size_t i = 0; i < title.size(); ++i) if ((title[i] & 0xC0) != 0x80) at.push_back(i);
    at.push_back(title.size());
    for (size_t i = 0; i + 1 < at.size(); ++i) {
        if (fold(title.substr(at[i])).compare(0, word.size(), word) || fold(title.substr(at[i], at[i + 1] - at[i])).empty()) continue;
        size_t j = i + 1;
        while (j + 1 < at.size() && fold(title.substr(at[i], at[j] - at[i])).size() < word.size()) ++j;
        return title.substr(0, at[i]) + "\3" + title.substr(at[i], at[j] - at[i]) + "\4" + title.substr(at[j]);
    }
    return title;
}
