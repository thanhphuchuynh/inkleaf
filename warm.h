// Read KOReader's program files and the current book once while the home screen
// is showing, so they come from memory instead of flash when a book is opened.
// This is only a hint to the system: nothing is kept, locked or written.
#pragma once
#include <dirent.h>

struct Warm {
    size_t files = 0, bytes = 0, limit;
    std::vector<char> buf;
    explicit Warm(size_t limit) : limit(limit), buf(65536) {}

    void file(const string &path) {
        int fd = open(path.c_str(), O_RDONLY | O_CLOEXEC);
        if (fd < 0) return;
        ssize_t n = 0;
        while (bytes < limit && (n = read(fd, buf.data(), buf.size())) > 0) bytes += n;
        ++files;
        close(fd);
    }
    void tree(const string &root, int depth = 0) {
        DIR *d = opendir(root.c_str());
        if (!d) return;
        while (auto e = readdir(d)) {
            if (e->d_name[0] == '.' || bytes >= limit) continue;
            const string path = root + "/" + e->d_name;
            struct stat st;
            if (lstat(path.c_str(), &st)) continue;
            if (S_ISDIR(st.st_mode) && depth < 8) tree(path, depth + 1);
            else if (S_ISREG(st.st_mode)) file(path);
        }
        closedir(d);
    }
    // Runs from KOReader's folder. Order follows what opening a book needs first.
    void koreader(const string &book) {
        file("luajit");
        for (const char *dir : {"libs", "ffi", "common", "frontend", "plugins"}) tree(dir);
        struct stat st;
        if (!book.empty() && !stat(book.c_str(), &st) && st.st_size <= 24 << 20) file(book);
    }
};
