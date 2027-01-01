// Kindle Basic 4 display, touch and sleep handling. Included by home.cpp.
// The display ABI matches KOReader's mxcfb_kindle_h.lua (MediaTek "lab126 MTK").
#pragma once
#include <cerrno>
#include <csignal>
#include <linux/fb.h>
#include <linux/input.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/wait.h>

struct MtkUpdate {
    struct { uint32_t top, left, width, height; } region;
    uint32_t waveform, mode, marker;
    int32_t temp;
    uint32_t flags;
    int32_t dither, quant;
    uint32_t alt[7];
    uint32_t swipeDirection, swipeSteps;
    uint32_t histBw, histGray, tsPxp, tsEpdc;
};
static_assert(sizeof(MtkUpdate) == 96, "MTK update layout");
constexpr unsigned long kSendUpdate = 0x4060462E, kSetFlags = 0x4004463B;

struct Screen {
    int fd = -1;
    uint8_t *mem = nullptr, *base = nullptr;
    size_t len = 0;
    int w = 0, h = 0, stride = 0;
    uint32_t marker = 0x494E4B00;
    int partials = 0;

    // Refuse anything unexpected before writing a single pixel.
    bool open() {
        fd = ::open("/dev/fb0", O_RDWR | O_CLOEXEC);
        fb_fix_screeninfo fix{};
        fb_var_screeninfo var{};
        if (fd < 0 || ioctl(fd, FBIOGET_FSCREENINFO, &fix) || ioctl(fd, FBIOGET_VSCREENINFO, &var)) return false;
        w = var.xres; h = var.yres; stride = fix.line_length; len = fix.smem_len;
        fprintf(stderr, "InkLeaf home: fb '%.16s' %dx%d bpp=%u stride=%d rotate=%u gray=%u yoffset=%u mem=%zu\n",
                fix.id, w, h, var.bits_per_pixel, stride, var.rotate, var.grayscale, var.yoffset, len);
        if (w != 1072 || h != 1448 || var.bits_per_pixel != 8 || stride < w || var.xoffset ||
            (size_t(var.yoffset) + h) * stride > len) return false;
        void *p = mmap(nullptr, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (p == MAP_FAILED) return false;
        mem = (uint8_t *)p;
        base = mem + size_t(var.yoffset) * stride;
        fastMode(true);
        return true;
    }
    void fastMode(bool on) {
        uint32_t flags = 0x80000000u | (on ? 1 : 0);
        ioctl(fd, kSetFlags, &flags);
    }
    bool show(const Canvas &c, int x, int y, int rw, int rh, bool flash) {
        for (int r = y; r < y + rh; ++r) memcpy(base + size_t(r) * stride + x, &c.px[size_t(r) * c.w + x], rw);
        MtkUpdate u{};
        u.region = {uint32_t(y), uint32_t(x), uint32_t(rw), uint32_t(rh)};
        u.waveform = flash ? 2 : 257;  // GC16 / AUTO
        u.mode = flash;
        u.marker = ++marker;
        u.temp = 0x1000;
        u.swipeSteps = 12;
        u.histBw = 1;
        u.histGray = 2;
        if (!ioctl(fd, kSendUpdate, &u)) return true;
        fprintf(stderr, "InkLeaf home: refresh failed: %s\n", strerror(errno));
        return false;
    }
    bool show(const Canvas &c) {
        const bool flash = partials == 0;
        partials = (partials + 1) % 8;  // clear ghosting now and then
        return show(c, 0, 0, w, h, flash);
    }
    ~Screen() {
        if (mem) { fastMode(false); munmap(mem, len); }
        if (fd >= 0) close(fd);
    }
};

struct Touch {
    int fd = -1, slot = 0;
    input_absinfo ax{}, ay{};
    bool down = false, started = false;
    int x = 0, y = 0, x0 = 0, y0 = 0;

    bool open() {
        for (int i = 0; i < 10 && fd < 0; ++i) {
            char path[32], name[64] = "";
            snprintf(path, sizeof path, "/dev/input/event%d", i);
            int f = ::open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
            if (f < 0) continue;
            uint8_t abs[ABS_MAX / 8 + 1] = {};
            ioctl(f, EVIOCGBIT(EV_ABS, sizeof abs), abs);
            auto has = [&](int b) { return abs[b / 8] >> (b % 8) & 1; };
            if (has(ABS_MT_POSITION_X) && has(ABS_MT_POSITION_Y) && !ioctl(f, EVIOCGABS(ABS_MT_POSITION_X), &ax) &&
                !ioctl(f, EVIOCGABS(ABS_MT_POSITION_Y), &ay) && ax.maximum > ax.minimum && ay.maximum > ay.minimum) {
                ioctl(f, EVIOCGNAME(sizeof name), name);
                fprintf(stderr, "InkLeaf home: touch %s '%s' x=%d..%d y=%d..%d\n", path, name, ax.minimum, ax.maximum, ay.minimum, ay.maximum);
                fd = f;
            } else close(f);
        }
        // Without an exclusive grab, taps would also reach the Kindle home underneath.
        return fd >= 0 && !ioctl(fd, EVIOCGRAB, 1);
    }
    // 1: finger lifted, 0: nothing complete yet, -1: device error
    int read() {
        input_event e;
        ssize_t n;
        while ((n = ::read(fd, &e, sizeof e)) == ssize_t(sizeof e)) {
            if (e.type == EV_ABS) {
                if (e.code == ABS_MT_SLOT) slot = e.value;
                else if (slot) continue;  // first finger only
                else if (e.code == ABS_MT_POSITION_X) x = e.value;
                else if (e.code == ABS_MT_POSITION_Y) y = e.value;
                else if (e.code == ABS_MT_TRACKING_ID) down = e.value >= 0;
            } else if (e.type == EV_KEY && e.code == BTN_TOUCH) down = e.value != 0;
            else if (e.type == EV_SYN && e.code == SYN_DROPPED) down = started = false;
            else if (e.type == EV_SYN && e.code == SYN_REPORT) {
                if (down && !started) { started = true; x0 = x; y0 = y; }
                else if (!down && started) { started = false; return 1; }
            }
        }
        return n < 0 && (errno == EAGAIN || errno == EINTR) ? 0 : -1;
    }
    int nx(int v) const { return int(1000LL * (v - ax.minimum) / (ax.maximum - ax.minimum + 1)); }
    int ny(int v) const { return int(1000LL * (v - ay.minimum) / (ay.maximum - ay.minimum + 1)); }
    ~Touch() { if (fd >= 0) close(fd); }  // closing releases the grab
};

// Sleep and wake notifications from the Kindle power daemon.
struct Power {
    int fd = -1;
    pid_t pid = -1;
    string line;
    void open() {
        int p[2];
        if (pipe2(p, O_CLOEXEC)) return;
        pid = fork();
        if (pid == 0) {
            prctl(PR_SET_PDEATHSIG, SIGTERM);
            dup2(p[1], 1);
            execlp("lipc-wait-event", "lipc-wait-event", "-m", "-s", "0", "com.lab126.powerd",
                   "goingToScreenSaver,outOfScreenSaver,wakeupFromSuspend", (char *)nullptr);
            _exit(127);
        }
        close(p[1]);
        if (pid < 0) { close(p[0]); return; }
        fd = p[0];
        fcntl(fd, F_SETFL, O_NONBLOCK);
    }
    // 's' asleep, 'w' awake, 0 nothing
    char read() {
        char buf[256], last = 0;
        ssize_t n;
        while ((n = ::read(fd, buf, sizeof buf)) > 0) line.append(buf, n);
        if (n == 0) { close(fd); fd = -1; }
        for (size_t e; (e = line.find('\n')) != string::npos; line.erase(0, e + 1)) {
            if (line.compare(0, 18, "goingToScreenSaver") == 0) last = 's';
            else if (line.compare(0, 16, "outOfScreenSaver") == 0) last = 'w';
        }
        return last;
    }
    ~Power() {
        if (fd >= 0) close(fd);
        if (pid > 0) { kill(pid, SIGTERM); waitpid(pid, nullptr, 0); }
    }
};

// Lowest-priority helper process. It ends by itself, or as soon as home does.
struct WarmProcess {
    pid_t pid = -1;
    void start(const string &book) {
        const string mem = slurp("/proc/meminfo");
        const size_t at = mem.find("MemAvailable:");
        const long kb = at == string::npos ? 0 : atol(mem.c_str() + at + 13);
        fprintf(stderr, "InkLeaf home: %ld MB available\n", kb / 1024);
        if (kb < 100 * 1024) return;  // would only push out something useful
        pid = fork();
        if (pid) return;
        prctl(PR_SET_PDEATHSIG, SIGKILL);
        setpriority(PRIO_PROCESS, 0, 19);
        syscall(SYS_ioprio_set, 1, 0, 3 << 13);  // idle I/O class
        alarm(90);
        timespec a, b;
        clock_gettime(CLOCK_MONOTONIC, &a);
        Warm w(64 << 20);
        w.koreader(book);
        clock_gettime(CLOCK_MONOTONIC, &b);
        fprintf(stderr, "InkLeaf home: preloaded %zu files, %zu KB in %ld ms\n", w.files, w.bytes / 1024,
                long((b.tv_sec - a.tv_sec) * 1000 + (b.tv_nsec - a.tv_nsec) / 1000000));
        _exit(0);
    }
    ~WarmProcess() { if (pid > 0) { kill(pid, SIGKILL); waitpid(pid, nullptr, 0); } }
};

static double nowMs() {
    timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static int runKindle(App &app) {
    const double start = nowMs();
    Touch touch;
    Power power;
    Screen screen;
    if (!touch.open()) { fprintf(stderr, "InkLeaf home: touchscreen unavailable\n"); return 5; }
    if (!screen.open()) { fprintf(stderr, "InkLeaf home: unsupported display\n"); return 6; }
    Canvas c(screen.w, screen.h);
    app.paint(c);
    if (!screen.show(c)) return 7;
    fprintf(stderr, "InkLeaf home: first frame %.0f ms\n", nowMs() - start);
    power.open();
    WarmProcess warm;
    warm.start(app.recent.empty() ? "" : app.recent[0].path);
    bool asleep = false;
    string clock = App::status();
    while (app.action.empty()) {
        alarm(60);  // if this loop ever hangs, die and let the Lua shelf take over
        pollfd p[2] = {{touch.fd, POLLIN, 0}, {power.fd, POLLIN, 0}};
        const int ready = poll(p, 2, 15000);
        if (ready < 0 && errno != EINTR) return 8;
        if (ready > 0 && p[1].revents) {
            char event = power.read();
            if (event == 's') {
                asleep = true;
                c.rect(0, 0, c.w, c.h, 255);
                if (!app.covers || app.recent.empty() || !drawCover(c, app.recent[0].cover, c.w / 8, c.h / 8, c.w * 3 / 4, c.h * 5 / 8))
                    drawText(c, app.bold, "InkLeaf", 0, c.h / 3, c.w, c.h / 6, App::px(c, 40), INK_CENTER);
                drawText(c, app.regular, "Sleeping", 0, c.h * 4 / 5, c.w, c.h / 10, App::px(c, 18), INK_CENTER);
                screen.partials = 0;
                screen.show(c);
            } else if (event == 'w') {
                asleep = false;
                screen.partials = 0;
                app.paint(c);
                screen.show(c);
            }
        }
        if (ready > 0 && p[0].revents) {
            int got;
            while ((got = touch.read()) == 1) {
                if (asleep || !app.action.empty()) continue;
                const double t = nowMs();
                const int dx = touch.nx(touch.x) - touch.nx(touch.x0), dy = touch.ny(touch.y) - touch.ny(touch.y0);
                const bool swipe = std::abs(dx) > 100 && std::abs(dx) > std::abs(dy);
                bool changed = false;
                if (swipe) changed = app.act(dx < 0 ? INK_NEXT : INK_PREV);
                else if (std::abs(dx) < 50 && std::abs(dy) < 50) changed = app.tap(touch.nx(touch.x0), touch.ny(touch.y0));
                if (!changed || !app.action.empty()) continue;
                app.paint(c);
                if (!screen.show(c)) return 7;
                fprintf(stderr, "InkLeaf home: touch to refresh %.0f ms\n", nowMs() - t);
            }
            if (got < 0) { fprintf(stderr, "InkLeaf home: touch lost\n"); return 8; }
        }
        string now = App::status();
        if (!asleep && app.action.empty() && now != clock) {
            clock = now;
            app.paint(c);
            screen.show(c, c.w / 2, 0, c.w * 3 / 10, c.h * 78 / 1000, false);
        }
    }
    alarm(0);
    app.banner(c, app.farewell());
    const int y = c.h * 916 / 1000;
    screen.show(c, 0, y, c.w, c.h - y, false);
    return app.save() ? 0 : 4;
}
