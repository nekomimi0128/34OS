/* 34os-bsod: full-screen stop screen. Two modes:
 *
 *   34os-bsod /dev/<boot-device-node>
 *       Guard the live boot USB. The screen is fully rendered
 *       into a pixmap at startup (while the USB, and its fonts,
 *       are still readable); when the boot device node vanishes,
 *       the window is mapped and the pixmap blitted, so the
 *       screen still appears after the root filesystem is gone.
 *       Error code USB-REMOVED.
 *
 *   34os-bsod --show <CODE>
 *       Render and show the stop screen for CODE immediately.
 *       Used by the detection hooks (notice-watch for OOM and
 *       DISK-FULL, .xinitrc for X-CRASH, the greeter service
 *       OnFailure unit for BOOT-FAILED) and for testing.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/mman.h>
#include <time.h>
#include <sys/sysmacros.h>
#include <X11/Xlib.h>
#include <X11/Xft/Xft.h>

static Display *dpy;
static int scr;
static Window root, win;
static Pixmap pix;
static int sw, sh;
static XftFont *font_head, *font_title, *font_body;
static XftColor white, gold;

static XftFont *load_font(const char *spec)
{
    /* Pick the first candidate that actually has Japanese glyphs. */
    static const char *families[] = {
        "BIZ UDGothic", "Noto Sans CJK JP", "VL Gothic", "sans"
    };
    char buf[256];
    for (size_t i = 0; i < sizeof(families) / sizeof(families[0]); i++) {
        snprintf(buf, sizeof(buf), "%s:%s", families[i], spec);
        XftFont *f = XftFontOpenName(dpy, scr, buf);
        if (f && XftCharExists(dpy, f, 0x3042)) /* U+3042 あ */
            return f;
        if (f)
            XftFontClose(dpy, f);
    }
    return XftFontOpenName(dpy, scr, spec);
}

static int draw_line_c(XftDraw *draw, XftFont *font, XftColor *color,
                       int x, int y, const char *utf8)
{
    XftDrawStringUtf8(draw, color, font, x, y,
                      (const FcChar8 *)utf8, (int)strlen(utf8));
    return y + font->ascent + font->descent + 10;
}

struct StopError {
    const char *code;
    const char *cause;   /* what happened */
    const char *detail;  /* error line detail */
    const char *action;  /* what the user should do */
};

static const struct StopError stop_errors[] = {
    { "USB-REMOVED",
      "USBメモリとの接続が切れました",
      "起動メディアが取り外されました",
      "USBメモリを差し直してから、電源ボタンで再起動してください" },
    { "OOM",
      "メモリが不足し、システムがアプリを強制終了しました",
      "メモリ不足（OOM）が発生しました",
      "電源ボタンで再起動し、開くアプリの数を減らしてください" },
    { "X-CRASH",
      "画面表示の仕組み（ウィンドウマネージャ）が異常終了しました",
      "GUIセッションが終了しました",
      "電源ボタンで再起動してください。繰り返す場合はリカバリーモードを使ってください" },
    { "DISK-FULL",
      "ディスクの空き容量がなくなりました",
      "保存先の空き容量が0になりました",
      "電源ボタンで再起動し、不要なファイルを削除して空き容量を作ってください" },
    { "BOOT-FAILED",
      "起動処理が完了しませんでした",
      "ログイン画面を開始できませんでした",
      "電源ボタンで再起動してください。繰り返す場合はリカバリーモードを使ってください" },
};

static const struct StopError *find_error(const char *code)
{
    for (size_t i = 0; i < sizeof(stop_errors) / sizeof(stop_errors[0]); i++)
        if (strcmp(stop_errors[i].code, code) == 0)
            return &stop_errors[i];
    return NULL;
}

static const struct StopError *current_error;

static void render(void)
{
    Visual *vis = DefaultVisual(dpy, scr);
    Colormap cmap = DefaultColormap(dpy, scr);

    /* Black background, filled while the disk is still there.
     * Same visual style as the boot-time Recovery screen:
     * white BIZ UDGothic text, left-aligned, on plain black. */
    GC gc = XCreateGC(dpy, pix, 0, NULL);
    XSetForeground(dpy, gc, BlackPixel(dpy, scr));
    XFillRectangle(dpy, pix, gc, 0, 0, (unsigned)sw, (unsigned)sh);
    XFreeGC(dpy, gc);

    if (!XftColorAllocName(dpy, vis, cmap, "white", &white))
        return;
    if (!XftColorAllocName(dpy, vis, cmap, "#D9A834", &gold))
        gold = white;
    XftDraw *draw = XftDrawCreate(dpy, pix, vis, cmap);
    if (!draw)
        return;

    /* B案 layout (bsod-ui-b.png): gold bar on the left edge,
     * gold warning circle + big 停止, subtitle, divider, then
     * 原因 / エラーコード / 対処 as a label/value table.
     * Everything scales with the screen size. */
    int bar_w = sw * 18 / 1280;
    if (bar_w < 6) bar_w = 6;
    XColor gold_x;
    gold_x.red = 0xD9D9; gold_x.green = 0xA8A8; gold_x.blue = 0x3434;
    gold_x.flags = DoRed | DoGreen | DoBlue;
    XAllocColor(dpy, cmap, &gold_x);
    gc = XCreateGC(dpy, pix, 0, NULL);
    XSetForeground(dpy, gc, gold_x.pixel);
    XFillRectangle(dpy, pix, gc, 0, 0, (unsigned)bar_w, (unsigned)sh);

    int x = bar_w + sw * 78 / 1280;
    int y = sh * 90 / 800;
    int circ_d = sh * 88 / 800;
    XSetLineAttributes(dpy, gc, (unsigned)(sh * 6 / 800 > 2 ? sh * 6 / 800 : 2),
                       LineSolid, CapRound, JoinRound);
    XDrawArc(dpy, pix, gc, x, y, (unsigned)circ_d, (unsigned)circ_d,
             0, 360 * 64);
    /* exclamation mark: stem + dot, filled gold */
    int cx = x + circ_d / 2;
    int stem_w = circ_d * 9 / 88;
    if (stem_w < 3) stem_w = 3;
    XFillRectangle(dpy, pix, gc, cx - stem_w / 2, y + circ_d * 22 / 88,
                   (unsigned)stem_w, (unsigned)(circ_d * 32 / 88));
    int dot_d = circ_d * 10 / 88;
    if (dot_d < 4) dot_d = 4;
    XFillArc(dpy, pix, gc, cx - dot_d / 2, y + circ_d * 62 / 88,
             (unsigned)dot_d, (unsigned)dot_d, 0, 360 * 64);
    XFreeGC(dpy, gc);

    int head_y = y + circ_d - sh * 8 / 800;
    draw_line_c(draw, font_head, &white,
                x + circ_d + sw * 42 / 1280, head_y, "停止");

    y = y + circ_d + sh * 72 / 800;
    y = draw_line_c(draw, font_title, &white, x, y,
                    "問題が発生したため、34OS を停止しました");
    y += sh * 18 / 800;
    gc = XCreateGC(dpy, pix, 0, NULL);
    XColor gray_x;
    gray_x.red = gray_x.green = gray_x.blue = 0x5555;
    gray_x.flags = DoRed | DoGreen | DoBlue;
    XAllocColor(dpy, cmap, &gray_x);
    XSetForeground(dpy, gc, gray_x.pixel);
    XFillRectangle(dpy, pix, gc, x, y,
                   (unsigned)(sw - x - sw * 60 / 1280), 1);
    XFreeGC(dpy, gc);
    y += sh * 58 / 800;

    int vx = x + sw * 235 / 1280;
    int row_h = sh * 72 / 800;
    struct { const char *label; const char *value; } rows[3] = {
        { "原因", current_error->cause },
        { "エラーコード", current_error->code },
        { "対処", current_error->action },
    };
    for (int i = 0; i < 3; i++) {
        draw_line_c(draw, font_body, &gold, x, y, rows[i].label);
        /* Wrap long values so they never run off the right edge.
         * Measure with xOff (the advance width actually drawn),
         * not ext.width (ink width only): with the old check the
         * 対処 line at 1280x800 measured as fitting but rendered
         * past the edge. Split at the last 、 that fits, else at
         * the last UTF-8 character that fits; repeat for as many
         * lines as needed and advance the row by that many. */
        int avail = sw - vx - sw * 60 / 1280;
        if (avail < 80) avail = 80;
        int line_h = font_body->ascent + font_body->descent + 6;
        const char *v = rows[i].value;
        int lines = 0;
        while (*v) {
            XGlyphInfo ext;
            XftTextExtentsUtf8(dpy, font_body, (const FcChar8 *)v,
                               (int)strlen(v), &ext);
            if (ext.xOff <= avail) {
                draw_line_c(draw, font_body, &white, vx,
                            y + lines * line_h, v);
                lines++;
                break;
            }
            /* Find the longest prefix that fits. */
            size_t len = strlen(v), fit = 0, comma_fit = 0;
            for (size_t n = 1; n <= len; n++) {
                if (n < len && (v[n] & 0xC0) == 0x80)
                    continue; /* not a character boundary */
                XftTextExtentsUtf8(dpy, font_body, (const FcChar8 *)v,
                                   (int)n, &ext);
                if (ext.xOff > avail)
                    break;
                fit = n;
                if (n >= 3 && memcmp(v + n - 3, "、", 3) == 0)
                    comma_fit = n;
            }
            if (fit == 0) { /* one character wider than avail */
                fit = 1;
                while (fit < len && (v[fit] & 0xC0) == 0x80)
                    fit++;
            }
            size_t cut = comma_fit ? comma_fit : fit;
            char buf[512];
            snprintf(buf, sizeof(buf), "%.*s", (int)cut, v);
            draw_line_c(draw, font_body, &white, vx,
                        y + lines * line_h, buf);
            lines++;
            v += cut;
        }
        y += row_h > lines * line_h + 10 ? row_h
                                         : lines * line_h + 10;
    }
    XftDrawDestroy(draw);
}


/* Append one line to errors.log before showing the screen:
 *   2026-12-18T10:05:00+09:00 [OOM] <detail> / <cause> でエラーが
 *   発生しました (発生箇所: bsod.c:<line> main 0x<addr>)
 * Preferred path /var/log/34os/errors.log (survives reboot on an
 * installed system); fall back to /tmp, then $HOME. BSOD_LOG_PATH
 * overrides (tests). Best effort only: a failed or hanging log
 * write must never stop the stop screen.
 * USB-REMOVED on the live system may not be writable at all --
 * the disk is gone -- in which case /tmp (RAM) is the last try. */
static void write_error_log(int line)
{
    char ts[64];
    time_t now = time(NULL);
    struct tm tmv;
    localtime_r(&now, &tmv);
    strftime(ts, sizeof(ts), "%Y-%m-%dT%H:%M:%S%z", &tmv);

    const char *paths[4];
    char home_path[512] = "";
    const char *env = getenv("BSOD_LOG_PATH");
    if (env && *env) {
        paths[0] = env; paths[1] = NULL;
    } else {
        mkdir("/var/log/34os", 0755);
        paths[0] = "/var/log/34os/errors.log";
        paths[1] = "/tmp/34os-errors.log";
        const char *home = getenv("HOME");
        if (home && *home) {
            snprintf(home_path, sizeof(home_path),
                     "%s/.34os-errors.log", home);
            paths[2] = home_path;
        } else {
            paths[2] = NULL;
        }
        paths[3] = NULL;
    }
    for (int i = 0; paths[i]; i++) {
        FILE *f = fopen(paths[i], "a");
        if (!f)
            continue;
        fprintf(f, "%s [%s] %s / %s でエラーが発生しました "
                   "(発生箇所: bsod.c:%d main %p)\n",
                ts, current_error->code, current_error->detail,
                current_error->cause, line, (void *)write_error_log);
        fclose(f);
        return;
    }
    fprintf(stderr, "34os-bsod: could not write errors.log\n");
}

int main(int argc, char **argv)
{
    if (argc < 2)
        return 0;
    int show_now = 0;
    const char *dev = argv[1];
    if (strcmp(argv[1], "--show") == 0) {
        if (argc < 3 || !(current_error = find_error(argv[2]))) {
            fprintf(stderr, "usage: 34os-bsod --show <CODE>\n");
            return 2;
        }
        show_now = 1;
        dev = NULL;
        write_error_log(__LINE__);
    } else {
        current_error = find_error("USB-REMOVED");
    }
    struct stat st;

    /* v2.1g: arming must not be a single shot. At session start the
     * boot device node, the X server and fontconfig may each need a
     * few more seconds; the old code returned 0 silently on the
     * first failure and the stop screen never armed (found in the
     * v2.1f real-hardware test, 2026-11-30). Retry each step and
     * log to stderr (the watcher redirects it to a log file). */
    int tries;
    for (tries = 0; !show_now && tries < 60; tries++) {
        if (stat(dev, &st) == 0)
            break;
        if (tries == 0)
            fprintf(stderr, "34os-bsod: waiting for boot device %s\n", dev);
        sleep(1);
    }
    if (!show_now && tries >= 60) {
        fprintf(stderr, "34os-bsod: boot device %s never appeared\n", dev);
        return 1;
    }

    for (tries = 0; tries < 60; tries++) {
        dpy = XOpenDisplay(NULL);
        if (dpy)
            break;
        if (tries == 0)
            fprintf(stderr, "34os-bsod: waiting for X display\n");
        sleep(1);
    }
    if (!dpy) {
        fprintf(stderr, "34os-bsod: could not open X display\n");
        return 1;
    }
    scr = DefaultScreen(dpy);
    root = RootWindow(dpy, scr);
    sw = DisplayWidth(dpy, scr);
    sh = DisplayHeight(dpy, scr);

    /* Sizes mirror the Recovery screen at 1080p (90/40/27),
     * scaled to the actual display height. */
    char spec[64];
    for (tries = 0; tries < 30; tries++) {
        snprintf(spec, sizeof(spec), "size=%d:weight=bold", sh / 12);
        font_head = load_font(spec);
        snprintf(spec, sizeof(spec), "size=%d:weight=bold", sh * 36 / 800);
        font_title = load_font(spec);
        snprintf(spec, sizeof(spec), "size=%d", sh * 24 / 800);
        font_body = load_font(spec);
        if (font_head && font_title && font_body)
            break;
        if (tries == 0)
            fprintf(stderr, "34os-bsod: waiting for fonts\n");
        sleep(1);
    }
    if (!font_head || !font_title || !font_body) {
        fprintf(stderr, "34os-bsod: could not load fonts\n");
        return 1;
    }

    /* Remember exactly which device we guard. Checking only that
     * the node name still exists is not enough: udev may lag, and
     * another device inserted later can reuse the same node name.
     * The sysfs entry /sys/dev/block/<maj>:<min> disappears with
     * the hardware itself, so watch that too when it exists. */
    dev_t boot_rdev = show_now ? 0 : st.st_rdev;
    char sysfs_path[128] = "";
    if (!show_now)
        snprintf(sysfs_path, sizeof(sysfs_path), "/sys/dev/block/%u:%u",
                 major(boot_rdev), minor(boot_rdev));
    struct stat sys_st;
    int have_sysfs = (!show_now && stat(sysfs_path, &sys_st) == 0);

    XSetWindowAttributes attr;
    attr.override_redirect = True;
    attr.event_mask = ExposureMask;
    win = XCreateWindow(dpy, root, 0, 0, (unsigned)sw, (unsigned)sh, 0,
                        CopyFromParent, InputOutput, CopyFromParent,
                        CWOverrideRedirect | CWEventMask, &attr);
    pix = XCreatePixmap(dpy, root, (unsigned)sw, (unsigned)sh,
                        (unsigned)DefaultDepth(dpy, scr));
    render();
    /* Exercise the copy path once while the disk is still there,
     * so no new code has to be paged in from the dead USB later. */
    XCopyArea(dpy, pix, pix, DefaultGC(dpy, scr), 0, 0,
              (unsigned)sw, (unsigned)sh, 0, 0);
    XSync(dpy, False);

    /* Keep this process resident. After the USB is pulled, any
     * page fault against the live squashfs can hang forever, so
     * the polling loop and the X calls that raise the screen
     * must already be in RAM. Best effort: arming continues
     * even if locking is refused. */
    if (mlockall(MCL_CURRENT | MCL_FUTURE) != 0)
        fprintf(stderr, "34os-bsod: warning: mlockall failed\n");

    /* Only now is the screen really armed: window created,
     * pixmap rendered, copy path exercised, pages locked. */
    if (show_now) {
        fprintf(stderr, "34os-bsod: showing stop screen [%s]\n",
                current_error->code);
    } else {
        fprintf(stderr, "34os-bsod: armed, guarding %s (%u:%u)%s\n", dev,
                major(boot_rdev), minor(boot_rdev),
                have_sysfs ? " via sysfs" : "");
    }
    fflush(stderr);

    /* Poll the boot device; the moment it is gone, show the
     * screen. Gone means: the node vanished, the node now names
     * a different device, or the sysfs entry disappeared. */
    if (!show_now) {
        for (;;) {
            if (stat(dev, &st) != 0 || st.st_rdev != boot_rdev)
                break;
            if (have_sysfs && stat(sysfs_path, &sys_st) != 0)
                break;
            usleep(200 * 1000);
        }
        fprintf(stderr,
                "34os-bsod: boot device %s gone, showing stop screen\n",
                dev);
        fflush(stderr);
        write_error_log(__LINE__);
    }

    XMapRaised(dpy, win);
    XCopyArea(dpy, pix, win, DefaultGC(dpy, scr), 0, 0,
              (unsigned)sw, (unsigned)sh, 0, 0);
    XGrabKeyboard(dpy, win, True, GrabModeAsync, GrabModeAsync,
                  CurrentTime);
    XGrabPointer(dpy, win, True, 0, GrabModeAsync, GrabModeAsync,
                 win, None, CurrentTime);
    XSync(dpy, False);

    XEvent ev;
    for (;;) {
        XNextEvent(dpy, &ev);
        if (ev.type == Expose)
            XCopyArea(dpy, pix, win, DefaultGC(dpy, scr), 0, 0,
                      (unsigned)sw, (unsigned)sh, 0, 0);
    }
    return 0;
}
