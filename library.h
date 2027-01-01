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
    if (out.find(' ') == string::npos && out.find('-') != string::npos) {
        for (char &c : out) if (c == '-') c = ' ';
        if (out[0] >= 'a' && out[0] <= 'z') out[0] -= 32;
    }
    return out.empty() ? name : out;
}

static string shelfOf(const string &path) {
    const size_t from = sizeof "/mnt/us/documents/" - 1, slash = path.find('/', from);
    return slash == string::npos ? "Other" : path.substr(from, slash - from);
}
