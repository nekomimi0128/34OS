/* 34os-settings: minimal settings window (Xlib + Xft).
 * Items: default screen after login (CLI/GUI, both form),
 * wallpaper, volume. Settings live in ~/.34os-default-screen
 * and ~/.34os-wallpaper; volume goes through amixer.
 * No terminal needed, so it works in the GUI-only form too.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <X11/Xlib.h>
#include <X11/Xft/Xft.h>
#include <X11/keysym.h>

static Display *dpy;
static int scr;
static Window win;
static int W = 640, H = 480;
static XftFont *font_title, *font_body, *font_small;
static XftColor white, gold, gray;
static char home_dir[512];
static char default_screen[16] = "cli";
static char wallpaper[64] = "steam-locomotive.png";
static int volume = -1;

typedef struct { int x, y, w, h; const char *label; int id; } Button;
static Button buttons[16];
static int nbuttons;

static void read_file(const char *name, char *out, size_t sz,
                      const char *fallback)
{
    char path[600];
    snprintf(path, sizeof path, "%s/%s", home_dir, name);
    FILE *f = fopen(path, "r");
    if (f && fgets(out, (int)sz, f)) {
        out[strcspn(out, "\r\n")] = '\0';
        fclose(f);
        if (*out)
            return;
    }
    if (f)
        fclose(f);
    snprintf(out, sz, "%s", fallback);
}

static void write_file(const char *name, const char *value)
{
    char path[600];
    snprintf(path, sizeof path, "%s/%s", home_dir, name);
    FILE *f = fopen(path, "w");
    if (f) {
        fprintf(f, "%s\n", value);
        fclose(f);
    }
}

static int read_volume(void)
{
    FILE *p = popen("/usr/bin/amixer get Master 2>/dev/null", "r");
    if (!p)
        return -1;
    char line[256];
    int vol = -1;
    while (fgets(line, sizeof line, p)) {
        char *pct = strchr(line, '%');
        if (pct) {
            char *open = strrchr(line, '[');
            if (open && open < pct)
                vol = atoi(open + 1);
        }
    }
    pclose(p);
    return vol;
}

static void set_volume(int delta)
{
    char cmd[128];
    snprintf(cmd, sizeof cmd,
             "/usr/bin/amixer set Master %d%%%s >/dev/null 2>&1",
             delta < 0 ? -delta : delta, delta < 0 ? "-" : "+");
    if (system(cmd) == 0)
        volume = read_volume();
}

static XftFont *load_font(const char *spec)
{
    static const char *families[] = {
        "BIZ UDGothic", "Noto Sans CJK JP", "sans"
    };
    char buf[256];
    for (size_t i = 0; i < sizeof(families) / sizeof(families[0]); i++) {
        snprintf(buf, sizeof buf, "%s:%s", families[i], spec);
        XftFont *f = XftFontOpenName(dpy, scr, buf);
        if (f && XftCharExists(dpy, f, 0x3042))
            return f;
        if (f)
            XftFontClose(dpy, f);
    }
    return XftFontOpenName(dpy, scr, spec);
}

static void draw_text(XftDraw *draw, XftFont *font, XftColor *color,
                      int x, int y, const char *utf8)
{
    XftDrawStringUtf8(draw, color, font, x, y,
                      (const FcChar8 *)utf8, (int)strlen(utf8));
}

static int text_w(XftFont *font, const char *utf8)
{
    XGlyphInfo ext;
    XftTextExtentsUtf8(dpy, font, (const FcChar8 *)utf8,
                       (int)strlen(utf8), &ext);
    return ext.xOff; /* advance width, not ink width */
}

static void add_button(int x, int y, int w, int h, const char *label,
                       int id, int selected, XftDraw *draw, GC gc)
{
    XSetForeground(dpy, gc, selected ? gold.pixel : gray.pixel);
    XDrawRectangle(dpy, win, gc, x, y, (unsigned)w, (unsigned)h);
    if (selected)
        XFillRectangle(dpy, win, gc, x, y, 6, (unsigned)h);
    /* Long labels (加速する動輪) overflowed a 150px button at
     * size=18 and were clipped at the left edge. Fall back to a
     * smaller font when the label does not fit with margin, and
     * never start left of the selected bar. */
    XftFont *font = font_body;
    int tw = text_w(font, label);
    if (font_small && tw > w - 20) {
        font = font_small;
        tw = text_w(font, label);
    }
    int tx = x + (w - tw) / 2;
    if (tx < x + 10) tx = x + 10;
    draw_text(draw, font, selected ? &gold : &white,
              tx, y + h / 2 + font->ascent / 2 - 2, label);
    buttons[nbuttons++] = (Button){ x, y, w, h, label, id };
}

enum { ID_CLI, ID_GUI, ID_WP1, ID_WP2, ID_WP3, ID_VOL_DOWN,
       ID_VOL_UP, ID_CLOSE };

static void redraw(void)
{
    Visual *vis = DefaultVisual(dpy, scr);
    Colormap cmap = DefaultColormap(dpy, scr);
    GC gc = XCreateGC(dpy, win, 0, NULL);
    XColor bg;
    bg.red = bg.green = bg.blue = 0x3434;
    bg.flags = DoRed | DoGreen | DoBlue;
    XAllocColor(dpy, cmap, &bg);
    XSetForeground(dpy, gc, bg.pixel);
    XFillRectangle(dpy, win, gc, 0, 0, (unsigned)W, (unsigned)H);
    /* gold bar on the left, same accent as the stop screen */
    XColor gold_x;
    gold_x.red = 0xD9D9; gold_x.green = 0xA8A8; gold_x.blue = 0x3434;
    gold_x.flags = DoRed | DoGreen | DoBlue;
    XAllocColor(dpy, cmap, &gold_x);
    XSetForeground(dpy, gc, gold_x.pixel);
    XFillRectangle(dpy, win, gc, 0, 0, 10, (unsigned)H);

    XftDraw *draw = XftDrawCreate(dpy, win, vis, cmap);
    nbuttons = 0;
    int x = 48, y = 64;
    draw_text(draw, font_title, &white, x, y, "設定");
    y += 56;
    draw_text(draw, font_body, &gold, x, y, "起動時の画面（通常形態）");
    y += 16;
    add_button(x, y, 150, 44, "CLI", ID_CLI,
               strcmp(default_screen, "cli") == 0, draw, gc);
    add_button(x + 170, y, 150, 44, "GUI", ID_GUI,
               strcmp(default_screen, "gui") == 0, draw, gc);
    y += 84;
    draw_text(draw, font_body, &gold, x, y, "壁紙");
    y += 16;
    add_button(x, y, 180, 44, "加速する動輪", ID_WP1,
               strcmp(wallpaper, "steam-locomotive.png") == 0, draw, gc);
    add_button(x + 196, y, 150, 44, "月影", ID_WP2,
               strcmp(wallpaper, "mountain-moon.png") == 0, draw, gc);
    add_button(x + 362, y, 150, 44, "灯台", ID_WP3,
               strcmp(wallpaper, "lighthouse.png") == 0, draw, gc);
    y += 84;
    draw_text(draw, font_body, &gold, x, y, "音量");
    y += 16;
    add_button(x, y, 70, 44, "-", ID_VOL_DOWN, 0, draw, gc);
    char volbuf[32];
    if (volume >= 0)
        snprintf(volbuf, sizeof volbuf, "%d%%", volume);
    else
        snprintf(volbuf, sizeof volbuf, "--");
    draw_text(draw, font_body, &white, x + 96,
              y + 22 + font_body->ascent / 2 - 2, volbuf);
    add_button(x + 170, y, 70, 44, "+", ID_VOL_UP, 0, draw, gc);
    add_button(W - 48 - 120, H - 48 - 44, 120, 44, "閉じる",
               ID_CLOSE, 0, draw, gc);
    XftDrawDestroy(draw);
    XFreeGC(dpy, gc);
    XFlush(dpy);
}

int main(void)
{
    const char *home = getenv("HOME");
    snprintf(home_dir, sizeof home_dir, "%s", home ? home : "/home/user");
    read_file(".34os-default-screen", default_screen,
              sizeof default_screen, "cli");
    read_file(".34os-wallpaper", wallpaper, sizeof wallpaper,
              "steam-locomotive.png");
    volume = read_volume();

    dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "34os-settings: GUIで実行してください\n");
        return 1;
    }
    scr = DefaultScreen(dpy);
    font_title = load_font("size=30:weight=bold");
    font_body = load_font("size=18");
    font_small = load_font("size=14");
    Visual *vis = DefaultVisual(dpy, scr);
    Colormap cmap = DefaultColormap(dpy, scr);
    XftColorAllocName(dpy, vis, cmap, "white", &white);
    XftColorAllocName(dpy, vis, cmap, "#D9A834", &gold);
    XftColorAllocName(dpy, vis, cmap, "#888888", &gray);

    win = XCreateSimpleWindow(dpy, RootWindow(dpy, scr), 100, 80,
                              (unsigned)W, (unsigned)H, 1,
                              BlackPixel(dpy, scr),
                              BlackPixel(dpy, scr));
    XStoreName(dpy, win, "設定");
    XSelectInput(dpy, win, ExposureMask | ButtonPressMask |
                 KeyPressMask | StructureNotifyMask);
    Atom wm_delete = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    XSetWMProtocols(dpy, win, &wm_delete, 1);
    XMapWindow(dpy, win);

    for (;;) {
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type == Expose || ev.type == ConfigureNotify) {
            if (ev.type == ConfigureNotify) {
                W = ev.xconfigure.width;
                H = ev.xconfigure.height;
            }
            redraw();
        } else if (ev.type == ClientMessage) {
            break;
        } else if (ev.type == KeyPress) {
            if (XLookupKeysym(&ev.xkey, 0) == XK_Escape)
                break;
        } else if (ev.type == ButtonPress) {
            int mx = ev.xbutton.x, my = ev.xbutton.y;
            for (int i = 0; i < nbuttons; i++) {
                Button *b = &buttons[i];
                if (mx < b->x || mx >= b->x + b->w ||
                    my < b->y || my >= b->y + b->h)
                    continue;
                switch (b->id) {
                case ID_CLI:
                    snprintf(default_screen, sizeof default_screen, "cli");
                    write_file(".34os-default-screen", "cli");
                    break;
                case ID_GUI:
                    snprintf(default_screen, sizeof default_screen, "gui");
                    write_file(".34os-default-screen", "gui");
                    break;
                case ID_WP1:
                    snprintf(wallpaper, sizeof wallpaper,
                             "steam-locomotive.png");
                    write_file(".34os-wallpaper", wallpaper);
                    break;
                case ID_WP2:
                    snprintf(wallpaper, sizeof wallpaper,
                             "mountain-moon.png");
                    write_file(".34os-wallpaper", wallpaper);
                    break;
                case ID_WP3:
                    snprintf(wallpaper, sizeof wallpaper,
                             "lighthouse.png");
                    write_file(".34os-wallpaper", wallpaper);
                    break;
                case ID_VOL_DOWN: set_volume(-5); break;
                case ID_VOL_UP:   set_volume(5);  break;
                case ID_CLOSE:    XCloseDisplay(dpy); return 0;
                }
                redraw();
                break;
            }
        }
    }
    XCloseDisplay(dpy);
    return 0;
}
