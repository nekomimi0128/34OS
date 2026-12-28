/* 34os-greeter - minimal GUI login screen for the GUI-only form.
 *
 * Started by 34os-greeter.service via xinit as root on tty1:
 *   xinit /usr/local/bin/34os-greeter -- :0 vt1 -ac -nolisten tcp
 * It draws a charcoal (#343434) screen with gold (#D9A834) accents,
 * asks for user name + password, verifies against /etc/shadow with
 * crypt(), then drops privileges and execs the user's ~/.xinitrc
 * (Astro standard / Fluxbox flag, same as gogui). When the session
 * ends, xinit exits and systemd restarts the service, so the login
 * screen comes back - there is no tty login to fall back to.
 *
 * If /etc/34os-gui-autologin exists and contains a user name, the
 * password prompt is skipped for that user (installer opt-in only).
 *
 * Recovery: GRUB menu -> 詳細オプション -> recovery mode. The
 * greeter itself never gives a shell.
 */
#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/keysym.h>
#include <X11/Xft/Xft.h>
#include <crypt.h>
#include <grp.h>
#include <pwd.h>
#include <shadow.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static Display *dpy;
static int scr, sw, sh;
static Window win;
static XftFont *font, *font_big, *font_title;
static XftColor col_text, col_dim, col_gold, col_err;
static unsigned long px_bg, px_field, px_gold;

static char user_buf[64];
static char pass_buf[128];
static int focus_pass;          /* 0 = user field, 1 = password */
static const char *err_msg;

static unsigned long color_pixel(const char *name)
{
    XColor c;
    Colormap cmap = DefaultColormap(dpy, scr);
    if (!XParseColor(dpy, cmap, name, &c) || !XAllocColor(dpy, cmap, &c))
        return BlackPixel(dpy, scr);
    return c.pixel;
}

static void xft_color(const char *name, XftColor *out)
{
    XRenderColor rc;
    unsigned int r, g, b;
    if (sscanf(name, "#%2x%2x%2x", &r, &g, &b) != 3) { r = g = b = 255; }
    rc.red = (unsigned short)(r * 257);
    rc.green = (unsigned short)(g * 257);
    rc.blue = (unsigned short)(b * 257);
    rc.alpha = 0xffff;
    XftColorAllocValue(dpy, DefaultVisual(dpy, scr),
                       DefaultColormap(dpy, scr), &rc, out);
}

static XftFont *open_ui_font(int size, Bool bold)
{
    static const char *families[] = {
        "BIZ UDGothic", "Noto Sans CJK JP", "sans"
    };
    size_t i, n = sizeof families / sizeof families[0];
    char pat[160];
    for (i = 0; i < n; i++) {
        XftFont *f;
        snprintf(pat, sizeof pat, "%s:size=%d%s", families[i], size,
                 bold ? ":weight=bold" : "");
        f = XftFontOpenName(dpy, scr, pat);
        if (!f) continue;
        if (XftCharExists(dpy, f, 0x3042) || i == n - 1)
            return f;
        XftFontClose(dpy, f);
    }
    return NULL;
}

static int text_w(XftFont *f, const char *s)
{
    XGlyphInfo ext;
    XftTextExtentsUtf8(dpy, f, (const FcChar8 *)s, (int)strlen(s), &ext);
    return ext.xOff;
}

static void draw_text(XftDraw *draw, XftFont *f, XftColor *col,
                      int x, int y, const char *s)
{
    XftDrawStringUtf8(draw, col, f, x, y,
                      (const FcChar8 *)s, (int)strlen(s));
}

static void draw(void)
{
    GC gc = DefaultGC(dpy, scr);
    XftDraw *draw;
    int cx = sw / 2, box_w = 420, box_x = cx - box_w / 2;
    int y = sh / 2 - 170;
    char masked[sizeof pass_buf];
    size_t i, plen = strlen(pass_buf);

    XSetForeground(dpy, gc, px_bg);
    XFillRectangle(dpy, win, gc, 0, 0, (unsigned)sw, (unsigned)sh);
    draw = XftDrawCreate(dpy, win, DefaultVisual(dpy, scr),
                         DefaultColormap(dpy, scr));
    if (!draw) return;

    /* Title + gold rule */
    draw_text(draw, font_title, &col_text,
              cx - text_w(font_title, "34OS") / 2, y, "34OS");
    y += 18;
    XSetForeground(dpy, gc, px_gold);
    XFillRectangle(dpy, win, gc, box_x, y, (unsigned)box_w, 3);
    y += 52;
    draw_text(draw, font_big, &col_text,
              cx - text_w(font_big, "ログイン") / 2, y, "ログイン");
    y += 44;

    /* User field */
    draw_text(draw, font, &col_dim, box_x, y, "ユーザー名");
    y += 10;
    XSetForeground(dpy, gc, px_field);
    XFillRectangle(dpy, win, gc, box_x, y, (unsigned)box_w, 40);
    XSetForeground(dpy, gc, focus_pass ? px_field : px_gold);
    XDrawRectangle(dpy, win, gc, box_x, y, (unsigned)box_w - 1, 39);
    draw_text(draw, font_big, &col_text, box_x + 12,
              y + 28, user_buf[0] ? user_buf : "");
    y += 66;

    /* Password field */
    draw_text(draw, font, &col_dim, box_x, y, "パスワード");
    y += 10;
    XSetForeground(dpy, gc, px_field);
    XFillRectangle(dpy, win, gc, box_x, y, (unsigned)box_w, 40);
    XSetForeground(dpy, gc, focus_pass ? px_gold : px_field);
    XDrawRectangle(dpy, win, gc, box_x, y, (unsigned)box_w - 1, 39);
    for (i = 0; i < plen && i < sizeof masked - 1; i++)
        masked[i] = '*';
    masked[i] = '\0';
    draw_text(draw, font_big, &col_text, box_x + 12, y + 28, masked);
    y += 70;

    if (err_msg) {
        draw_text(draw, font, &col_err,
                  cx - text_w(font, err_msg) / 2, y, err_msg);
        y += 34;
    }
    {
        const char *hint = "Tab: 項目移動　Enter: ログイン";
        draw_text(draw, font, &col_dim,
                  cx - text_w(font, hint) / 2, y, hint);
    }
    XftDrawDestroy(draw);
    XFlush(dpy);
}

/* Verify user/pass against /etc/shadow. Only regular users. */
static struct passwd *authenticate(const char *user, const char *pass)
{
    struct passwd *pw = getpwnam(user);
    struct spwd *sp;
    struct crypt_data data;
    char *hash;
    if (!pw || pw->pw_uid < 1000) return NULL;
    sp = getspnam(user);
    if (!sp || !sp->sp_pwdp || sp->sp_pwdp[0] == '!' ||
        sp->sp_pwdp[0] == '*' || sp->sp_pwdp[0] == '\0')
        return NULL;
    memset(&data, 0, sizeof data);
    hash = crypt_r(pass, sp->sp_pwdp, &data);
    if (!hash || strcmp(hash, sp->sp_pwdp) != 0) return NULL;
    return pw;
}

/* Drop to the user and exec their X session. Never returns on
 * success; the X server was started with -ac (local only) so the
 * user's clients can connect without a shared cookie file.
 *
 * Do NOT go through a login shell here (v2.1l bug, found by QEMU
 * check 2026-12-17): this process still has /dev/tty1 as its
 * controlling terminal, so "bash -l" sourced
 * /etc/profile.d/34os-fbterm.sh, which exec'd fbterm for tty1
 * before .xinitrc ever ran - the X root window stayed black and
 * Astro never started. A login shell also set the CLI front PATH
 * (/usr/local/34os-front:/usr/local/bin), which hides /usr/bin
 * helpers the session and the WM call by bare name. Run .xinitrc
 * directly with the same standard PATH gogui uses, and mark
 * FBTERM_STARTED so any login shell spawned inside the GUI
 * session cannot hand tty1 to fbterm either. */
static void start_session(struct passwd *pw)
{
    char xinitrc[512];
    XCloseDisplay(dpy);
    if (initgroups(pw->pw_name, pw->pw_gid) != 0) _exit(1);
    if (setgid(pw->pw_gid) != 0) _exit(1);
    if (setuid(pw->pw_uid) != 0) _exit(1);
    setenv("HOME", pw->pw_dir, 1);
    setenv("USER", pw->pw_name, 1);
    setenv("LOGNAME", pw->pw_name, 1);
    setenv("SHELL", pw->pw_shell, 1);
    setenv("PATH",
           "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
           1);
    setenv("FBTERM_STARTED", "1", 1);
    setenv("XDG_SESSION_TYPE", "x11", 1);
    if (!getenv("LANG") || !getenv("LANG")[0])
        setenv("LANG", "ja_JP.UTF-8", 1);
    unsetenv("XAUTHORITY");
    if (chdir(pw->pw_dir) != 0) _exit(1);
    snprintf(xinitrc, sizeof xinitrc, "%s/.xinitrc", pw->pw_dir);
    execl("/bin/sh", "sh", xinitrc, (char *)NULL);
    _exit(1);
}

int main(void)
{
    /* Autologin opt-in: /etc/34os-gui-autologin holds the user. */
    FILE *f = fopen("/etc/34os-gui-autologin", "r");
    if (f) {
        char name[64];
        if (fgets(name, sizeof name, f)) {
            struct passwd *pw;
            name[strcspn(name, "\r\n")] = '\0';
            pw = getpwnam(name);
            if (pw && pw->pw_uid >= 1000) {
                fclose(f);
                /* Still need a display for the session; xinit gave
                 * us one via $DISPLAY. Open+close to check X is up
                 * is unnecessary: .xinitrc clients will connect. */
                dpy = XOpenDisplay(NULL);
                if (dpy) start_session(pw);
            }
        }
        fclose(f);
        /* Fall through to the login screen if anything was off. */
    }

    dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "34os-greeter: cannot open display\n");
        return 1;
    }
    scr = DefaultScreen(dpy);
    sw = DisplayWidth(dpy, scr);
    sh = DisplayHeight(dpy, scr);

    px_bg = color_pixel("#343434");     /* 34チャコール */
    px_field = color_pixel("#232323");
    px_gold = color_pixel("#D9A834");   /* 34ゴールド */
    xft_color("#ececec", &col_text);
    xft_color("#9a9a9a", &col_dim);
    xft_color("#D9A834", &col_gold);
    xft_color("#e06c5a", &col_err);

    font = open_ui_font(12, False);
    font_big = open_ui_font(14, False);
    font_title = open_ui_font(36, True);
    if (!font || !font_big || !font_title) {
        fprintf(stderr, "34os-greeter: no usable UI font\n");
        return 1;
    }

    {
        XSetWindowAttributes attr;
        attr.background_pixel = px_bg;
        attr.event_mask = ExposureMask | KeyPressMask | ButtonPressMask;
        win = XCreateWindow(dpy, RootWindow(dpy, scr), 0, 0,
                            (unsigned)sw, (unsigned)sh, 0,
                            CopyFromParent, InputOutput, CopyFromParent,
                            CWBackPixel | CWEventMask, &attr);
    }
    XMapWindow(dpy, win);
    XSetInputFocus(dpy, win, RevertToParent, CurrentTime);
    /* Japanese keyboard layout for the password field. */
    if (system("/usr/bin/setxkbmap jp 2>/dev/null") != 0) { /* best effort */ }
    draw();

    for (;;) {
        XEvent ev;
        XNextEvent(dpy, &ev);
        if (ev.type == Expose) {
            draw();
        } else if (ev.type == ButtonPress) {
            /* Click upper half = user field, lower = password. */
            focus_pass = ev.xbutton.y > sh / 2;
            draw();
        } else if (ev.type == KeyPress) {
            char buf[32];
            KeySym ks = NoSymbol;
            int n = XLookupString(&ev.xkey, buf, sizeof buf - 1, &ks, NULL);
            char *target = focus_pass ? pass_buf : user_buf;
            size_t cap = focus_pass ? sizeof pass_buf : sizeof user_buf;
            size_t len = strlen(target);
            if (ks == XK_Tab || ks == XK_ISO_Left_Tab) {
                focus_pass = !focus_pass;
            } else if (ks == XK_Return || ks == XK_KP_Enter) {
                if (!focus_pass && user_buf[0]) {
                    focus_pass = 1;
                } else {
                    struct passwd *pw = authenticate(user_buf, pass_buf);
                    if (pw) start_session(pw);
                    err_msg = "ユーザー名またはパスワードが違います";
                    pass_buf[0] = '\0';
                    focus_pass = 1;
                }
            } else if (ks == XK_BackSpace || ks == XK_Delete) {
                if (len) target[len - 1] = '\0';
            } else if (n == 1 && buf[0] >= 0x21 && buf[0] < 0x7f) {
                if (len + 1 < cap) {
                    target[len] = buf[0];
                    target[len + 1] = '\0';
                }
            }
            draw();
        }
    }
    return 0;
}
