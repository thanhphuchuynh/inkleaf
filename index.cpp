#include <dirent.h>
#include <sys/stat.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>

// Stream NUL-separated paths; never follow links or descend into reading metadata.
static bool scan(const char *root, unsigned depth) {
    DIR *dir = opendir(root);
    if (!dir) return false;
    while (auto item = readdir(dir)) {
        const char *name = item->d_name;
        if (*name == '.' || !strcasecmp(name, "dictionaries")) continue;
        if (!strncmp(name,"Indexer_Dump_",13) ||
            (strstr(name,"_crash_") && (!strncmp(name,"pillowd_",8) || !strncmp(name,"KPPMainAppV2_",13)))) continue;
        const char *ext = strrchr(name, '.');
        if (ext && (!strcasecmp(ext, ".sdr") || !strcasecmp(ext, ".sbd"))) continue;
        char path[4096];
        int n = snprintf(path, sizeof path, "%s/%s", root, name);
        if (n < 0 || n >= (int)sizeof path) continue;
        struct stat st;
        if (lstat(path, &st)) continue;
        if (S_ISDIR(st.st_mode) && depth < 20) scan(path, depth + 1);
        if (!S_ISREG(st.st_mode) || !ext || !st.st_size) continue;
        if (!strcasecmp(ext, ".epub") || !strcasecmp(ext, ".pdf") ||
            !strcasecmp(ext, ".cbz") || !strcasecmp(ext, ".txt"))
            fwrite(path, 1, n + 1, stdout);
    }
    closedir(dir);
    return true;
}

int main(int argc, char **argv) {
    return argc == 2 && scan(argv[1], 0) && !fflush(stdout) && !ferror(stdout) ? 0 : 1;
}
