/*
 * 34os-wm - the 34OS v2.1 window manager + panel (single-file X11 program)
 *
 * A small reparenting window manager with a built-in bottom panel:
 * start button + start menu, task buttons, built-in status
 * indicators (hotspot / network / volume / battery, polled from
 * NetworkManager, /sys and amixer) and a JST clock, plus its own
 * desktop icon column (project-drawn line-art launchers) down the
 * left edge of the screen. Written against
 * Xlib + Xft only (PNG wallpaper loading uses Imlib2 when built
 * with HAVE_IMLIB2, plain colour otherwise).
 *
 * Design rules (fixed by the 34OS spec):
 *   - flat, dark charcoal + white line art. No rounded corners,
 *     no gradients, no shadows.
 *   - one workspace, one bottom panel, start button at bottom-left.
 *   - generic enough for apps installed later via apt: basic EWMH
 *     (_NET_SUPPORTED, _NET_WM_NAME, _NET_WM_STATE_FULLSCREEN,
 *     dialogs centred over their parent) is honoured.
 */

#define _GNU_SOURCE
#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <X11/cursorfont.h>
#include <X11/Xft/Xft.h>

#include <dirent.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifdef HAVE_IMLIB2
#include <Imlib2.h>
#endif

/* ------------------------------------------------------------------ */
/* Tunables                                                            */
/* ------------------------------------------------------------------ */

#define PANEL_H        40   /* bottom panel height in px              */
#define TITLE_H        28   /* frame title bar height in px           */
#define BORDER_W       1    /* frame border width in px               */
#define GRIP           18   /* bottom-right resize grip size in px    */
#define MIN_W          140  /* minimum client width                   */
#define MIN_H          90   /* minimum client height                  */
#define MENU_W         228  /* start menu width in px                 */
#define MENU_ITEM_H    31   /* start menu item height in px           */
#define TASKBTN_MAXW   184  /* maximum task button width in px        */
#define STARTBTN_W     92   /* start button width in px               */
#define TRAY_ICON_SZ   (PANEL_H - 8)  /* docked tray icon size (32)   */
#define TRAY_PAD       4    /* gap between tray icons in px           */
#define VOL_POPUP_W    252  /* volume popup width in px               */
#define VOL_POPUP_H    46   /* volume popup height in px              */
#define DESK_W         116  /* desktop icon column width in px        */
#define DESK_CELL_H    92   /* desktop icon cell (icon+label) height  */
#define DESK_ICON_SZ   48   /* desktop icon glyph box in px           */
#define DESK_TOP_PAD   14   /* gap above the first desktop icon in px */
#define DESK_DBLCLICK_MS 500 /* double-click window for icons (ms)   */

#define ICON_DIR       "/usr/share/34os/icons"

#define WALLPAPER_DIR  "/usr/share/34os/wallpapers"
#define WALLPAPER_DEFAULT WALLPAPER_DIR "/steam-locomotive.png"

/* Flat palette: charcoal tones + white line art only. */
#define COL_PANEL_BG   "#262626"
#define COL_PANEL_LINE "#4a4a4a"
#define COL_TITLE_ON   "#383838"  /* focused title bar   */
#define COL_TITLE_OFF  "#232323"  /* unfocused title bar */
#define COL_FRAME_LINE "#5a5a5a"
#define COL_MENU_BG    "#2b2b2b"
#define COL_MENU_HOVER "#3d3d3d"
#define COL_TASK_ON    "#3d3d3d"
#define COL_TASK_OFF   "#2b2b2b"
#define COL_TEXT       "#ececec"
#define COL_TEXT_DIM   "#9a9a9a"
#define COL_DESKTOP    "#1d1d1d"  /* fallback desktop colour */

/* ------------------------------------------------------------------ */
/* Types                                                               */
/* ------------------------------------------------------------------ */

typedef struct Client {
    Window win;          /* the application's window              */
    Window frame;        /* our frame window (title bar + border) */
    int x, y;            /* frame position (root coordinates)     */
    int w, h;            /* client size (frame is bigger)         */
    int saved_x, saved_y, saved_w, saved_h; /* pre-maximise/fullscreen */
    int min_w, min_h;    /* from WM_NORMAL_HINTS, 0 = unset       */
    Bool iconic;         /* minimised                             */
    int ignore_unmap;    /* UnmapNotify count from our own reparent */
    Bool maximized;
    Bool fullscreen;
    Bool is_dialog;
    Bool skip_taskbar;   /* _NET_WM_STATE_SKIP_TASKBAR/PAGER      */
    char *title;         /* owned copy of the window title        */
    struct Client *next;
} Client;

/* Start menu actions. Placeholder actions are kept as separate
 * functions below so the unfinished behaviour is easy to find. */
enum Action {
    ACT_NONE = 0,
    ACT_BROWSER, ACT_FILES, ACT_TERMINAL, ACT_WRITER, ACT_CALC,
    ACT_SUB_WALLPAPER, ACT_WALLPAPER_DIR,
    ACT_WP_LOCO, ACT_WP_MOON, ACT_WP_LIGHT,
    ACT_SUB_KYOKAN, ACT_HOTSPOT_ON, ACT_HOTSPOT_OFF,
    ACT_WORKSPACES, ACT_SETTINGS, ACT_INSTALLER,
    ACT_TO_CLI, ACT_REBOOT, ACT_POWEROFF
};

typedef struct {
    const char *label;
    enum Action action;
    Bool has_submenu;
} MenuItem;

/* ------------------------------------------------------------------ */
/* Globals                                                             */
/* ------------------------------------------------------------------ */

static Display *dpy;
static int scr;
static Window root;
static int sw, sh;                 /* screen size                  */

static XftFont *font;              /* regular UI font              */
static XftFont *font_big;          /* start button / clock         */
static XftColor col_text, col_dim;
static unsigned long px_panel_bg, px_panel_line, px_title_on,
    px_title_off, px_frame_line, px_menu_bg, px_menu_hover,
    px_task_on, px_task_off, px_desktop, px_text;

static Window panel;               /* our panel window             */
static Window desk_win;            /* desktop icon column window   */
static int desk_selected = -1;     /* selected desktop icon (-1 none) */
static int desk_last_idx = -1;     /* last clicked icon (double click) */
static unsigned long desk_last_time = 0; /* its ButtonPress time (ms) */
static Cursor cur_arrow;           /* XC_left_ptr, set on root/panel/frames */
static Window menu_win;            /* start menu window (0=closed) */
static Window submenu_win;         /* submenu window (0=closed)    */
static Window vol_win;             /* volume popup window (0=closed) */
static int menu_hover = -1;        /* hovered main-menu index      */
static int submenu_hover = -1;     /* hovered submenu index        */
static int submenu_parent = -1;    /* main-menu index owning submenu */

static Client *clients = NULL;     /* managed windows              */
static Client *focused = NULL;

static Bool running = True;
static void on_sigterm(int sig) { (void)sig; running = False; }

/* Drag state (move / resize), all in root coordinates. */
static struct {
    Client *c;
    int mode;                      /* 0 none, 1 move, 2 resize     */
    int start_x, start_y;
    int orig_x, orig_y, orig_w, orig_h;
} drag = { NULL, 0, 0, 0, 0, 0, 0, 0 };

/* Atoms */
static Atom xa_wm_protocols, xa_wm_delete, xa_wm_state, xa_wm_transient;
static Atom xa_net_supported, xa_net_client_list, xa_net_active_window,
    xa_net_wm_name, xa_net_wm_state, xa_net_wm_state_fullscreen,
    xa_net_wm_state_max_horz, xa_net_wm_state_max_vert,
    xa_net_wm_state_skip_taskbar, xa_net_wm_state_skip_pager,
    xa_net_wm_window_type, xa_net_wm_window_type_dialog,
    xa_net_wm_window_type_desktop,
    xa_net_wm_window_type_dock, xa_net_close_window,
    xa_net_number_of_desktops, xa_net_current_desktop, xa_net_wm_desktop,
    xa_net_frame_extents, xa_net_wm_strut_partial, xa_xrootpmap_id;
static Atom xa_net_system_tray_s0, xa_net_system_tray_opcode,
    xa_net_system_tray_orientation, xa_net_system_tray_visual,
    xa_manager, xa_xembed, xa_xembed_info;

/* ------------------------------------------------------------------ */
/* Small helpers                                                       */
/* ------------------------------------------------------------------ */

/* Ignore X errors: a client can vanish at any time and racing it
 * must never take the WM down. Errors are logged to stderr only. */
static int xerror(Display *d, XErrorEvent *e)
{
    char buf[128];
    XGetErrorText(d, e->error_code, buf, sizeof buf);
    fprintf(stderr, "34os-wm: X error (ignored): %s\n", buf);
    return 0;
}

static unsigned long color_pixel(const char *hex)
{
    XColor c;
    Colormap cm = DefaultColormap(dpy, scr);
    if (!XParseColor(dpy, cm, hex, &c) || !XAllocColor(dpy, cm, &c))
        return BlackPixel(dpy, scr);
    return c.pixel;
}

static void xft_color(const char *hex, XftColor *out)
{
    XftColorAllocName(dpy, DefaultVisual(dpy, scr),
                      DefaultColormap(dpy, scr), hex, out);
}

/* Pixel width of a UTF-8 string in the given font. */
static int text_w(XftFont *f, const char *s)
{
    XGlyphInfo ext;
    if (!s) return 0;
    XftTextExtentsUtf8(dpy, f, (const FcChar8 *)s, strlen(s), &ext);
    return ext.xOff;
}

/* Draw UTF-8 text; (x, y) is the baseline origin. Caller frees draw. */
static void draw_text(Drawable d, XftFont *f, const XftColor *col,
                      int x, int y, const char *s)
{
    XftDraw *draw;
    if (!s) return;
    draw = XftDrawCreate(dpy, d, DefaultVisual(dpy, scr),
                         DefaultColormap(dpy, scr));
    XftDrawStringUtf8(draw, col, f, x, y, (const FcChar8 *)s, strlen(s));
    XftDrawDestroy(draw);
}

/* Draw text clipped to maxw px, appending nothing (hard clip). */
static void draw_text_clip(Drawable d, XftFont *f, const XftColor *col,
                           int x, int y, int maxw, const char *s)
{
    /* Cheap clip: shorten the string until it fits. Titles are
     * short in practice; a byte-wise walk that respects UTF-8
     * continuation bytes is good enough here. */
    char buf[256];
    size_t len;
    if (!s) return;
    snprintf(buf, sizeof buf, "%s", s);
    len = strlen(buf);
    while (len > 0 && text_w(f, buf) > maxw) {
        len--;
        while (len > 0 && (buf[len] & 0xC0) == 0x80) len--;
        buf[len] = '\0';
    }
    draw_text(d, f, col, x, y, buf);
}

/* Launch a program detached from the WM (double-fork, no zombie). */
static void spawn(const char *const argv[])
{
    pid_t pid = fork();
    if (pid == 0) {
        if (fork() == 0) {
            setsid();
            execvp(argv[0], (char *const *)argv);
            _exit(127);
        }
        _exit(0);
    }
    if (pid > 0) waitpid(pid, NULL, 0);
}

/* v2.1f: Print key takes a screenshot with scrot, the same file
 * name the Fluxbox session uses. The %% escapes leave the
 * strftime pattern (%Y%m%d-%H%M%S) for scrot itself to expand. */
static void take_screenshot(void)
{
    const char *home = getenv("HOME");
    char path[512];
    const char *const cmd[] = { "/usr/bin/scrot", path, NULL };
    snprintf(path, sizeof path, "%s/Pictures/screenshot-%%Y%%m%%d-%%H%%M%%S.png",
             home ? home : "/home/user");
    spawn(cmd);
}

/* Read a small text file fully; returns malloc'd string or NULL. */
static char *read_small_file(const char *path)
{
    FILE *fp = fopen(path, "r");
    char buf[128];
    if (!fp) return NULL;
    if (!fgets(buf, sizeof buf, fp)) { fclose(fp); return NULL; }
    fclose(fp);
    buf[strcspn(buf, "\n")] = '\0';
    return strdup(buf);
}

/* ------------------------------------------------------------------ */
/* Indicators (polled from /sys and amixer; text + line art level)     */
/* ------------------------------------------------------------------ */

/* Battery charge 0-100, or -1 when there is no battery (desktop/AC). */
static int read_battery(void)
{
    DIR *dir = opendir("/sys/class/power_supply");
    struct dirent *de;
    int result = -1;
    if (!dir) return -1;
    while ((de = readdir(dir)) != NULL) {
        char path[512], *type, *cap;
        snprintf(path, sizeof path, "/sys/class/power_supply/%s/type",
                 de->d_name);
        type = read_small_file(path);
        if (type && strcmp(type, "Battery") == 0) {
            snprintf(path, sizeof path,
                     "/sys/class/power_supply/%s/capacity", de->d_name);
            cap = read_small_file(path);
            if (cap) { result = atoi(cap); free(cap); }
            free(type);
            break;
        }
        free(type);
    }
    closedir(dir);
    return result;
}

/* Network state: 1 = a non-loopback interface is up, 0 = none, and
 * *is_wifi is set when the up interface looks like a wireless one. */
static int read_network(int *is_wifi)
{
    DIR *dir = opendir("/sys/class/net");
    struct dirent *de;
    int up = 0;
    *is_wifi = 0;
    if (!dir) return 0;
    while ((de = readdir(dir)) != NULL) {
        char path[512], *state;
        if (strcmp(de->d_name, "lo") == 0 || de->d_name[0] == '.')
            continue;
        snprintf(path, sizeof path, "/sys/class/net/%s/operstate",
                 de->d_name);
        state = read_small_file(path);
        if (state && strcmp(state, "up") == 0) {
            up = 1;
            if (de->d_name[0] == 'w') *is_wifi = 1;
            free(state);
            break;
        }
        free(state);
    }
    closedir(dir);
    return up;
}

/* --- NetworkManager state: hotspot （共感通信） + Wi-Fi SSID ------ */

/* Results of the last nmcli poll (see read_nm_state). While
 * ind_nm_valid is 0 the panel falls back to the /sys-based state
 * from read_network() and the hotspot indicator is not shown. */
static int  ind_hotspot  = -1;  /* -1 unknown, 0 = off, 1 = on     */
static int  ind_nm_valid = 0;   /* nmcli answered at the last poll */
static int  ind_nm_wired = 0;   /* an ethernet connection is up    */
static char ind_ssid[64] = "";  /* active Wi-Fi SSID (client mode) */

/* Is this the connection name `nmcli device wifi hotspot` creates?
 * ("Hotspot", or numbered variants "Hotspot 1" / "Hotspot-2".) */
static int is_hotspot_name(const char *name)
{
    const char *p;
    if (strcmp(name, "Hotspot") == 0) return 1;
    if (strncmp(name, "Hotspot", 7) != 0) return 0;
    p = name + 7;
    if (*p != ' ' && *p != '-') return 0;
    p++;
    if (!*p) return 0;
    for (; *p; p++)
        if (*p < '0' || *p > '9') return 0;
    return 1;
}

/* Copy an nmcli -t field into dst, undoing the \: and \\ escapes.
 * The copy never splits a UTF-8 sequence at the cut point, so a
 * long Japanese SSID truncates cleanly instead of drawing tofu. */
static void nm_copy(char *dst, size_t dsz, const char *src)
{
    size_t n = 0, i, cont;
    const char *p;
    for (p = src; *p && n + 1 < dsz; p++) {
        char c = *p;
        if (c == '\\' && (p[1] == ':' || p[1] == '\\')) c = *++p;
        dst[n++] = c;
    }
    dst[n] = '\0';
    if (n == 0) return;
    i = n;
    cont = 0;
    while (i > 0 && (dst[i - 1] & 0xC0) == 0x80) { i--; cont++; }
    if (i > 0 && (dst[i - 1] & 0x80)) {
        unsigned char lead = (unsigned char)dst[i - 1];
        int expect = (lead >= 0xF0) ? 4 : (lead >= 0xE0) ? 3 : 2;
        if ((int)cont + 1 < expect) dst[i - 1] = '\0';
    }
}

/* Poll NetworkManager for the hotspot state and the Wi-Fi SSID.
 * The live session runs with a restricted PATH, so nmcli is called
 * by its absolute path; if that fails outright (e.g. a test host
 * with no NetworkManager), a PATH lookup is tried once, which also
 * lets the test suite substitute a fake nmcli. On total failure
 * ind_nm_valid is cleared and the panel falls back gracefully.
 *
 * Success is detected with a sentinel line ("... && echo OK"):
 * main() sets SIGCHLD to SIG_IGN, so pclose() cannot report the
 * child's exit status (it returns -1), and an empty connection
 * list is a valid result that must not look like a failure. */
static void read_nm_state(void)
{
    static const char *cmds[] = {
        "/usr/bin/nmcli -t -f NAME,TYPE connection show --active"
        " 2>/dev/null && echo __34OS_NM_OK__",
        "nmcli -t -f NAME,TYPE connection show --active"
        " 2>/dev/null && echo __34OS_NM_OK__",
    };
    size_t ci;
    for (ci = 0; ci < sizeof cmds / sizeof cmds[0]; ci++) {
        FILE *fp = popen(cmds[ci], "r");
        char line[256];
        char ssid[sizeof ind_ssid] = "";
        int hotspot = 0, wired = 0, ok = 0;
        if (!fp) continue;
        while (fgets(line, sizeof line, fp)) {
            char name[sizeof ind_ssid];
            char *colon;
            const char *type;
            line[strcspn(line, "\n")] = '\0';
            if (strcmp(line, "__34OS_NM_OK__") == 0) { ok = 1; continue; }
            colon = strrchr(line, ':');
            if (!colon) continue;
            *colon = '\0';
            type = colon + 1;
            nm_copy(name, sizeof name, line);
            if (strcmp(type, "802-11-wireless") == 0) {
                if (is_hotspot_name(name)) hotspot = 1;
                else if (!ssid[0]) strcpy(ssid, name);
            } else if (strcmp(type, "802-3-ethernet") == 0) {
                wired = 1;
            }
        }
        pclose(fp);
        if (ok) {
            ind_hotspot = hotspot;
            ind_nm_wired = wired;
            strcpy(ind_ssid, ssid);
            ind_nm_valid = 1;
            return;
        }
    }
    ind_nm_valid = 0;
    ind_hotspot = -1;
    ind_ssid[0] = '\0';
}

/* Volume 0-100 from amixer, or -1 when unavailable. When muted is
 * non-NULL it receives the [on]/[off] switch state of the same
 * control line. Polled at most once every few seconds by the panel
 * refresh logic. */
static int read_volume_ex(int *muted)
{
    FILE *fp = popen("amixer get Master 2>/dev/null", "r");
    char buf[512];
    int vol = -1;
    if (muted) *muted = 0;
    if (!fp) return -1;
    while (fgets(buf, sizeof buf, fp)) {
        char *pct = strchr(buf, '[');
        if (pct && strchr(pct, '%')) {
            vol = atoi(pct + 1);
            if (muted && strstr(pct, "[off]")) *muted = 1;
            break;
        }
    }
    pclose(fp);
    return vol;
}

static int read_volume(void)
{
    return read_volume_ex(NULL);
}

/* "11月23日（月）" style date + "15:52" time, from local time (the
 * OS pins the timezone to Asia/Tokyo, so local time is JST). The
 * wording matches the v2.1 UI prototype's panel clock. */
static void format_clock(char *date_out, size_t dsz,
                         char *time_out, size_t tsz)
{
    static const char *wday[] = { "日", "月", "火", "水", "木", "金", "土" };
    time_t t = time(NULL);
    struct tm tmv;
    localtime_r(&t, &tmv);
    snprintf(date_out, dsz, "%d月%d日（%s）", tmv.tm_mon + 1, tmv.tm_mday,
             wday[tmv.tm_wday]);
    snprintf(time_out, tsz, "%02d:%02d", tmv.tm_hour, tmv.tm_min);
}

/* ------------------------------------------------------------------ */
/* Wallpaper                                                           */
/* ------------------------------------------------------------------ */

/* Defined with the desktop icon column below. The column uses a
 * ParentRelative background, so a wallpaper change must repaint it
 * for the new wallpaper to show through behind the icons. */
static void draw_desktop(void);

/* Show the wallpaper on the root window. With Imlib2 the PNG is
 * scaled to fill the screen; without it the desktop is plain
 * charcoal (the build for the real image enables Imlib2). */
static char current_wallpaper[128] = "steam-locomotive.png";
static time_t wallpaper_mtime = 0;

static void wallpaper_pref_path(char *out, size_t sz)
{
    const char *home = getenv("HOME");
    snprintf(out, sz, "%s/.34os-wallpaper", home ? home : "/home/user");
}

/* Read ~/.34os-wallpaper (written by the settings app and by
 * the wallpaper menu); returns True when it changed. */
static Bool read_wallpaper_pref(void)
{
    char path[512], name[128];
    struct stat st;
    wallpaper_pref_path(path, sizeof path);
    if (stat(path, &st) != 0 || st.st_mtime == wallpaper_mtime)
        return False;
    wallpaper_mtime = st.st_mtime;
    FILE *f = fopen(path, "r");
    if (!f || !fgets(name, sizeof name, f)) {
        if (f) fclose(f);
        return False;
    }
    fclose(f);
    name[strcspn(name, "\r\n")] = '\0';
    if (!*name || strchr(name, '/') ||
        strcmp(name, current_wallpaper) == 0)
        return False;
    snprintf(current_wallpaper, sizeof current_wallpaper, "%s", name);
    return True;
}

static void set_wallpaper(const char *path)
{
    const char *base = strrchr(path, '/');
    if (base)
        snprintf(current_wallpaper, sizeof current_wallpaper,
                 "%s", base + 1);
#ifdef HAVE_IMLIB2
    Imlib_Image img = imlib_load_image(path);
    if (img) {
        Pixmap pm;
        imlib_context_set_image(img);
        /* Imlib2 needs the X context (display/visual/colormap) set
         * before rendering to a drawable; without it the render
         * dereferences a NULL display and segfaults. */
        imlib_context_set_display(dpy);
        imlib_context_set_visual(DefaultVisual(dpy, scr));
        imlib_context_set_colormap(DefaultColormap(dpy, scr));
        pm = XCreatePixmap(dpy, root, sw, sh, DefaultDepth(dpy, scr));
        imlib_context_set_drawable(pm);
        imlib_render_image_on_drawable_at_size(0, 0, sw, sh);
        XSetWindowBackgroundPixmap(dpy, root, pm);
        XChangeProperty(dpy, root, xa_xrootpmap_id, XA_PIXMAP, 32,
                        PropModeReplace, (unsigned char *)&pm, 1);
        XClearWindow(dpy, root);
        imlib_free_image();
        if (desk_win) draw_desktop();
        return;
    }
    fprintf(stderr, "34os-wm: wallpaper not found: %s\n", path);
#endif
    (void)path;
    XSetWindowBackground(dpy, root, px_desktop);
    XClearWindow(dpy, root);
    if (desk_win) draw_desktop();
}

/* ------------------------------------------------------------------ */
/* Menu definitions and actions                                        */
/* ------------------------------------------------------------------ */

static const MenuItem main_menu_all[] = {
    { "Firefox",      ACT_BROWSER,       False },
    { "書庫",         ACT_FILES,         False },
    { "ターミナル",   ACT_TERMINAL,      False },
    { "タイプライター", ACT_WRITER,      False },
    { "電卓",         ACT_CALC,          False },
    { "壁紙",         ACT_SUB_WALLPAPER, True  },
    { "壁紙フォルダ", ACT_WALLPAPER_DIR, False },
    { "共感通信",     ACT_SUB_KYOKAN,    True  },
    { "作業場",       ACT_WORKSPACES,    False },
    { "設定",         ACT_SETTINGS,      False },
    { "インストーラー", ACT_INSTALLER,     False },
    { "CLIに戻る",    ACT_TO_CLI,        False },
    { "再起動",       ACT_REBOOT,        False },
    { "シャットダウン", ACT_POWEROFF,    False },
};
#define MAIN_MENU_ALL_COUNT (sizeof main_menu_all / sizeof main_menu_all[0])
/* Filtered at startup by init_launchers() (defined with the
 * desktop icon column below): entries whose program is not
 * installed are dropped. */
static MenuItem main_menu[MAIN_MENU_ALL_COUNT];
static int main_menu_count = 0;

static const MenuItem wallpaper_menu[] = {
    { "加速する動輪", ACT_WP_LOCO,  False },
    { "月影",         ACT_WP_MOON,  False },
    { "道標",         ACT_WP_LIGHT, False },
};
#define WALLPAPER_MENU_COUNT (sizeof wallpaper_menu / sizeof wallpaper_menu[0])

static const MenuItem kyokan_menu[] = {
    { "スタート", ACT_HOTSPOT_ON,  False },
    { "ストップ", ACT_HOTSPOT_OFF, False },
};
#define KYOKAN_MENU_COUNT (sizeof kyokan_menu / sizeof kyokan_menu[0])

static const MenuItem *submenu_items(int parent, int *count)
{
    if (main_menu[parent].action == ACT_SUB_WALLPAPER) {
        *count = WALLPAPER_MENU_COUNT;
        return wallpaper_menu;
    }
    *count = KYOKAN_MENU_COUNT;
    return kyokan_menu;
}

/* --- Placeholder actions: behaviour not decided yet. -------------- */

/* 作業場 (workspaces): v2.1 ships with a single workspace, so this
 * is a no-op placeholder until multi-workspace support lands. */
static void action_workspaces(void)
{
    /* TODO(v2.1+): workspace switcher. Single workspace for now. */
}

/* 設定 (settings): native X11 settings window, no terminal
 * needed so it also works in the GUI-only form. */
static void action_settings(void)
{
    const char *const cmd[] = { "/usr/local/bin/34os-settings", NULL };
    spawn(cmd);
}

/* CLIに戻る: leaving the WM ends the X session; the session script
 * then returns to the CLI login, which is exactly what gocli does
 * under Fluxbox (it kills the WM). So quitting is the real action. */
static void action_to_cli(void)
{
    running = False;
}

/* --- Real actions -------------------------------------------------- */

static void run_action(enum Action a)
{
    const char *home = getenv("HOME");
    char pics[512];
    switch (a) {
    case ACT_BROWSER: {
        const char *const cmd[] = { "/usr/local/bin/browser", NULL };
        spawn(cmd); break; }
    case ACT_FILES: {
        const char *const cmd[] = { "/usr/bin/pcmanfm", NULL };
        spawn(cmd); break; }
    case ACT_TERMINAL: {
        const char *const cmd[] = { "/usr/bin/sakura", NULL };
        spawn(cmd); break; }
    case ACT_WRITER: {
        const char *const cmd[] = { "/usr/local/bin/34os-typewriter", NULL };
        spawn(cmd); break; }
    case ACT_CALC: {
        const char *const cmd[] = { "/usr/bin/galculator", NULL };
        spawn(cmd); break; }
    case ACT_INSTALLER: {
        /* install34 is a whiptail TUI; run it in sakura with sudo
         * (the live user has passwordless sudo). */
        const char *const cmd[] = { "/usr/bin/sakura", "-e",
            "sudo", "/usr/local/bin/install34", NULL };
        spawn(cmd); break; }
    case ACT_WALLPAPER_DIR: {
        snprintf(pics, sizeof pics, "%s/Pictures", home ? home : "/home/user");
        const char *const cmd[] = { "/usr/bin/pcmanfm", pics, NULL };
        spawn(cmd); break; }
    case ACT_WP_LOCO:
    case ACT_WP_MOON:
    case ACT_WP_LIGHT: {
        const char *name = a == ACT_WP_LOCO ? "steam-locomotive.png"
                         : a == ACT_WP_MOON ? "mountain-moon.png"
                                            : "lighthouse.png";
        char path[512], pref[512];
        snprintf(path, sizeof path, "%s/%s", WALLPAPER_DIR, name);
        set_wallpaper(path);
        wallpaper_pref_path(pref, sizeof pref);
        FILE *f = fopen(pref, "w");
        if (f) { fprintf(f, "%s\n", name); fclose(f); }
        struct stat st;
        if (stat(pref, &st) == 0)
            wallpaper_mtime = st.st_mtime;
        break; }
    case ACT_HOTSPOT_ON: {
        const char *const cmd[] = { "/usr/local/bin/34os-hotspot", "on", NULL };
        spawn(cmd); break; }
    case ACT_HOTSPOT_OFF: {
        const char *const cmd[] = { "/usr/local/bin/34os-hotspot", "off", NULL };
        spawn(cmd); break; }
    case ACT_WORKSPACES: action_workspaces(); break;
    case ACT_SETTINGS:    action_settings();    break;
    case ACT_TO_CLI:      action_to_cli();      break;
    case ACT_REBOOT: {
        const char *const cmd[] = { "sudo", "-n", "/usr/bin/systemctl",
                                    "reboot", NULL };
        spawn(cmd); break; }
    case ACT_POWEROFF: {
        const char *const cmd[] = { "sudo", "-n", "/usr/bin/systemctl",
                                    "poweroff", NULL };
        spawn(cmd); break; }
    default: break;
    }
}

/* Defined under Client management; the icon column's click
 * handling drops the client focus, like a click on bare desktop. */
static void focus_client(Client *c);

/* ------------------------------------------------------------------ */
/* Desktop icon column                                                 */
/*                                                                     */
/* Astro's own desktop icons, as in the UI prototype: a column of    */
/* launchers down the left edge of the screen. A narrow              */
/* override-redirect window with a ParentRelative background lets    */
/* the wallpaper show through; each cell carries a white line-art    */
/* pictogram and the start menu's Japanese label under it. The       */
/* pictograms are project-drawn PNGs (v21/icons/, generated by       */
/* v21/make-icons.py; no icon theme is used), loaded through         */
/* Imlib2 when it is built in. When a PNG cannot be loaded the       */
/* same motif is drawn with X primitives instead, so the column      */
/* works in every build flavour. Single click selects, double        */
/* click launches via run_action().                                  */
/* ------------------------------------------------------------------ */

enum { GLYPH_BROWSER, GLYPH_FILES, GLYPH_TERMINAL, GLYPH_WRITER,
       GLYPH_CALC, GLYPH_INSTALLER, GLYPH_SETTINGS };

typedef struct {
    const char *label;       /* same wording as the start menu */
    const char *icon;        /* PNG file name inside ICON_DIR  */
    enum Action action;      /* launched on double click       */
    int glyph;               /* primitive fallback motif       */
} DeskItem;

static const DeskItem desk_items_all[] = {
    { "Firefox",        "firefox.png",  ACT_BROWSER,  GLYPH_BROWSER  },
    { "書庫",           "files.png",    ACT_FILES,    GLYPH_FILES    },
    { "ターミナル",     "terminal.png", ACT_TERMINAL, GLYPH_TERMINAL },
    { "タイプライター", "writer.png",   ACT_WRITER,   GLYPH_WRITER   },
    { "電卓",           "calc.png",     ACT_CALC,     GLYPH_CALC     },
    { "設定",           "settings.png",  ACT_SETTINGS,  GLYPH_SETTINGS  },
    { "インストーラー", "installer.png", ACT_INSTALLER, GLYPH_INSTALLER },
};
#define DESK_ALL_COUNT ((int)(sizeof desk_items_all / sizeof desk_items_all[0]))

/* Launchers whose program is not installed are hidden, so a form
 * that removed an app (GUI-only install purges sakura) does not
 * leave dead icons/menu entries behind. The filtered lists are
 * built once at startup by init_launchers(); everything below
 * (desktop column, start menu) uses only the filtered lists. */
static DeskItem desk_items[DESK_ALL_COUNT];
static int desk_count = 0;

static Bool action_available(enum Action a)
{
    switch (a) {
    case ACT_BROWSER:      return access("/usr/local/bin/browser", X_OK) == 0;
    case ACT_FILES:
    case ACT_WALLPAPER_DIR:return access("/usr/bin/pcmanfm", X_OK) == 0;
    case ACT_TERMINAL:     return access("/usr/bin/sakura", X_OK) == 0;
    case ACT_WRITER:       return access("/usr/local/bin/34os-typewriter", X_OK) == 0;
    case ACT_CALC:         return access("/usr/bin/galculator", X_OK) == 0;
    case ACT_SETTINGS:     return access("/usr/local/bin/34os-settings", X_OK) == 0;
    case ACT_INSTALLER:    /* runs install34 inside sakura */
        return access("/usr/bin/sakura", X_OK) == 0
            && access("/usr/local/bin/install34", X_OK) == 0;
    default:               return True;
    }
}

static void init_launchers(void)
{
    size_t i;
    main_menu_count = 0;
    for (i = 0; i < MAIN_MENU_ALL_COUNT; i++)
        if (action_available(main_menu_all[i].action))
            main_menu[main_menu_count++] = main_menu_all[i];
    desk_count = 0;
    for (i = 0; i < (size_t)DESK_ALL_COUNT; i++)
        if (action_available(desk_items_all[i].action))
            desk_items[desk_count++] = desk_items_all[i];
}

#ifdef HAVE_IMLIB2
static Pixmap desk_pix[sizeof desk_items_all / sizeof desk_items_all[0]];
static Pixmap desk_mask[sizeof desk_items_all / sizeof desk_items_all[0]];
#endif

/* Load the icon PNGs and render each into a DESK_ICON_SZ pixmap +
 * alpha mask, once. The directory defaults to ICON_DIR and can be
 * overridden with the 34OS_ICON_DIR environment variable (the test
 * suite points it at the source tree). A missing or unreadable PNG
 * leaves a 0 pixmap; draw_desktop() then uses the primitive glyph. */
static void load_desk_icons(void)
{
#ifdef HAVE_IMLIB2
    const char *dir = getenv("34OS_ICON_DIR");
    int i;
    if (!dir || !*dir) dir = ICON_DIR;
    imlib_context_set_display(dpy);
    imlib_context_set_visual(DefaultVisual(dpy, scr));
    imlib_context_set_colormap(DefaultColormap(dpy, scr));
    for (i = 0; i < desk_count; i++) {
        char path[512];
        Imlib_Image img;
        desk_pix[i] = 0;
        desk_mask[i] = 0;
        snprintf(path, sizeof path, "%s/%s", dir, desk_items[i].icon);
        img = imlib_load_image(path);
        if (!img) {
            fprintf(stderr, "34os-wm: desktop icon not found: %s\n",
                    path);
            continue;
        }
        imlib_context_set_image(img);
        imlib_render_pixmaps_for_whole_image_at_size(
            &desk_pix[i], &desk_mask[i], DESK_ICON_SZ, DESK_ICON_SZ);
        imlib_free_image();
    }
#endif
}

/* Primitive fallback motifs, drawn in the DESK_ICON_SZ box at
 * (x, y) with 1px lines in the text colour — the same idiom as the
 * frame buttons and the volume popup's speaker glyph. Simplified
 * versions of the PNG pictograms. */
static void draw_glyph(int glyph, int x, int y)
{
    GC gc = DefaultGC(dpy, scr);
    XSetForeground(dpy, gc, px_text);
    switch (glyph) {
    case GLYPH_BROWSER:     /* globe: circle, equator, meridian */
        XDrawArc(dpy, desk_win, gc, x + 6, y + 6, 36, 36, 0, 360 * 64);
        XDrawLine(dpy, desk_win, gc, x + 6, y + 24, x + 42, y + 24);
        XDrawArc(dpy, desk_win, gc, x + 17, y + 6, 14, 36, 0, 360 * 64);
        break;
    case GLYPH_FILES: {     /* folder outline + mouth line */
        XPoint pts[7];
        pts[0].x = (short)(x + 6);  pts[0].y = (short)(y + 34);
        pts[1].x = (short)(x + 6);  pts[1].y = (short)(y + 14);
        pts[2].x = (short)(x + 20); pts[2].y = (short)(y + 14);
        pts[3].x = (short)(x + 24); pts[3].y = (short)(y + 19);
        pts[4].x = (short)(x + 42); pts[4].y = (short)(y + 19);
        pts[5].x = (short)(x + 42); pts[5].y = (short)(y + 34);
        pts[6].x = (short)(x + 6);  pts[6].y = (short)(y + 34);
        XDrawLines(dpy, desk_win, gc, pts, 7, CoordModeOrigin);
        XDrawLine(dpy, desk_win, gc, x + 6, y + 23, x + 42, y + 23);
        break; }
    case GLYPH_TERMINAL:    /* screen + ">_" */
        XDrawRectangle(dpy, desk_win, gc, x + 5, y + 8, 38, 32);
        XDrawLine(dpy, desk_win, gc, x + 5, y + 16, x + 43, y + 16);
        XDrawLine(dpy, desk_win, gc, x + 12, y + 21, x + 19, y + 26);
        XDrawLine(dpy, desk_win, gc, x + 19, y + 26, x + 12, y + 31);
        XDrawLine(dpy, desk_win, gc, x + 23, y + 31, x + 31, y + 31);
        break;
    case GLYPH_WRITER: {    /* document with folded corner + lines */
        XPoint pts[6];
        pts[0].x = (short)(x + 13); pts[0].y = (short)(y + 5);
        pts[1].x = (short)(x + 29); pts[1].y = (short)(y + 5);
        pts[2].x = (short)(x + 35); pts[2].y = (short)(y + 11);
        pts[3].x = (short)(x + 35); pts[3].y = (short)(y + 43);
        pts[4].x = (short)(x + 13); pts[4].y = (short)(y + 43);
        pts[5].x = (short)(x + 13); pts[5].y = (short)(y + 5);
        XDrawLines(dpy, desk_win, gc, pts, 6, CoordModeOrigin);
        XDrawLine(dpy, desk_win, gc, x + 29, y + 5, x + 29, y + 11);
        XDrawLine(dpy, desk_win, gc, x + 29, y + 11, x + 35, y + 11);
        XDrawLine(dpy, desk_win, gc, x + 18, y + 20, x + 30, y + 20);
        XDrawLine(dpy, desk_win, gc, x + 18, y + 27, x + 30, y + 27);
        XDrawLine(dpy, desk_win, gc, x + 18, y + 34, x + 26, y + 34);
        break; }
    case GLYPH_CALC: {      /* body, display, 3x3 keys */
        int kx, ky;
        XDrawRectangle(dpy, desk_win, gc, x + 11, y + 5, 26, 38);
        XDrawRectangle(dpy, desk_win, gc, x + 16, y + 10, 16, 7);
        for (ky = 0; ky < 3; ky++)
            for (kx = 0; kx < 3; kx++)
                XFillRectangle(dpy, desk_win, gc,
                               x + 17 + kx * 6, y + 23 + ky * 6, 3, 3);
        break; }
    case GLYPH_INSTALLER: { /* down arrow into a tray */
        XDrawLine(dpy, desk_win, gc, x + 24, y + 5, x + 24, y + 28);
        XDrawLine(dpy, desk_win, gc, x + 14, y + 19, x + 24, y + 29);
        XDrawLine(dpy, desk_win, gc, x + 34, y + 19, x + 24, y + 29);
        XDrawLine(dpy, desk_win, gc, x + 7, y + 34, x + 7, y + 42);
        XDrawLine(dpy, desk_win, gc, x + 7, y + 42, x + 41, y + 42);
        XDrawLine(dpy, desk_win, gc, x + 41, y + 42, x + 41, y + 34);
        break; }
    case GLYPH_SETTINGS: {  /* gear: ring, hub, 8 spokes */
        static const int spokes[8][4] = {
            {24,4,24,12},{24,36,24,44},{4,24,12,24},{36,24,44,24},
            {10,10,16,16},{32,32,38,38},{38,10,32,16},{16,32,10,38} };
        int i;
        for (i = 0; i < 8; i++)
            XDrawLine(dpy, desk_win, gc, x + spokes[i][0], y + spokes[i][1],
                      x + spokes[i][2], y + spokes[i][3]);
        XDrawArc(dpy, desk_win, gc, x + 10, y + 10, 28, 28, 0, 360 * 64);
        XDrawArc(dpy, desk_win, gc, x + 19, y + 19, 10, 10, 0, 360 * 64);
        break; }
    default:
        break;
    }
}

static void draw_desktop(void)
{
    GC gc = DefaultGC(dpy, scr);
    int i;
    if (!desk_win) return;
    /* Repaint the ParentRelative background (the wallpaper). */
    XClearWindow(dpy, desk_win);
    for (i = 0; i < desk_count; i++) {
        int cy = DESK_TOP_PAD + i * DESK_CELL_H;
        int ix = (DESK_W - DESK_ICON_SZ) / 2;
        const char *label = desk_items[i].label;
        if (i == desk_selected) {
            XSetForeground(dpy, gc, px_task_on);
            XFillRectangle(dpy, desk_win, gc, 4, cy - 6,
                           DESK_W - 8, DESK_CELL_H - 8);
            XSetForeground(dpy, gc, px_panel_line);
            XDrawRectangle(dpy, desk_win, gc, 4, cy - 6,
                           DESK_W - 8, DESK_CELL_H - 8);
        }
#ifdef HAVE_IMLIB2
        if (desk_pix[i]) {
            if (desk_mask[i]) {
                XSetClipMask(dpy, gc, desk_mask[i]);
                XSetClipOrigin(dpy, gc, ix, cy);
            }
            XCopyArea(dpy, desk_pix[i], desk_win, gc, 0, 0,
                      DESK_ICON_SZ, DESK_ICON_SZ, ix, cy);
            if (desk_mask[i]) {
                XSetClipMask(dpy, gc, None);
                XSetClipOrigin(dpy, gc, 0, 0);
            }
        } else
#endif
            draw_glyph(desk_items[i].glyph, ix, cy);
        {
            /* Centred under the icon; a label wider than the
             * column (タイプライター at some font sizes) is
             * clipped instead of running off the left edge. */
            int lx = (DESK_W - text_w(font, label)) / 2;
            if (lx < 4) lx = 4;
            draw_text_clip(desk_win, font, &col_text, lx,
                           cy + DESK_ICON_SZ + 6 + font->ascent,
                           DESK_W - lx - 4, label);
        }
    }
    XFlush(dpy);
}

static void create_desktop(void)
{
    XSetWindowAttributes attr;
    int h = DESK_TOP_PAD + desk_count * DESK_CELL_H + 8;
    if (h > sh - PANEL_H) h = sh - PANEL_H;
    attr.override_redirect = True;
    attr.background_pixmap = ParentRelative;
    attr.event_mask = ExposureMask | ButtonPressMask;
    desk_win = XCreateWindow(dpy, root, 0, 0, DESK_W, (unsigned)h, 0,
                             CopyFromParent, InputOutput, CopyFromParent,
                             CWOverrideRedirect | CWBackPixmap
                             | CWEventMask, &attr);
    XDefineCursor(dpy, desk_win, cur_arrow);
    load_desk_icons();
    XMapWindow(dpy, desk_win);
    draw_desktop();
}

/* A click on the icon column: a single click selects the icon and
 * gives the desktop the focus; a second click on the same icon
 * within DESK_DBLCLICK_MS launches it. A click outside every cell
 * clears the selection. y is in desk-window coordinates. */
static void desk_click(int y, unsigned long when)
{
    int idx = -1;
    if (y >= DESK_TOP_PAD - 6)
        idx = (y - (DESK_TOP_PAD - 6)) / DESK_CELL_H;
    if (idx < 0 || idx >= desk_count) idx = -1;
    if (idx >= 0 && idx == desk_last_idx
        && when - desk_last_time <= DESK_DBLCLICK_MS) {
        enum Action a = desk_items[idx].action;
        desk_last_idx = -1;
        desk_selected = idx;
        draw_desktop();
        run_action(a);
        return;
    }
    desk_selected = idx;
    desk_last_idx = idx;
    desk_last_time = when;
    focus_client(NULL);
    draw_desktop();
}

/* ------------------------------------------------------------------ */
/* Client management                                                   */
/* ------------------------------------------------------------------ */

static Client *find_client(Window w)
{
    Client *c;
    for (c = clients; c; c = c->next)
        if (c->win == w || c->frame == w) return c;
    return NULL;
}

static int frame_w(const Client *c) { return c->w + 2 * BORDER_W; }
static int frame_h(const Client *c)
{
    return c->h + TITLE_H + BORDER_W + (c->fullscreen ? -TITLE_H - BORDER_W : 0);
}

/* Keep the frame and the client window in sync with c->x/y/w/h. */
static void apply_geometry(Client *c)
{
    if (c->fullscreen) {
        XMoveResizeWindow(dpy, c->frame, 0, 0, sw, sh);
        XMoveResizeWindow(dpy, c->win, 0, 0, sw, sh);
        return;
    }
    XMoveResizeWindow(dpy, c->frame, c->x, c->y, frame_w(c), frame_h(c));
    XMoveResizeWindow(dpy, c->win, BORDER_W, TITLE_H, c->w, c->h);
}

/* Tell the client where its frame edges are (EWMH). */
static void set_frame_extents(Client *c)
{
    unsigned long ext[4];
    ext[0] = BORDER_W;                 /* left   */
    ext[1] = BORDER_W;                 /* right  */
    ext[2] = TITLE_H;                  /* top    */
    ext[3] = BORDER_W;                 /* bottom */
    XChangeProperty(dpy, c->win, xa_net_frame_extents, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)ext, 4);
}

/* WM_STATE: 1 = normal, 3 = iconic. Some clients watch this. */
static void set_wm_state(Client *c, long state)
{
    unsigned long data[2];
    data[0] = (unsigned long)state;
    data[1] = None;
    XChangeProperty(dpy, c->win, xa_wm_state, xa_wm_state, 32,
                    PropModeReplace, (unsigned char *)data, 2);
}

static void update_client_list(void)
{
    Window *wins = NULL;
    Client *c;
    int n = 0, i = 0;
    for (c = clients; c; c = c->next) n++;
    if (n) {
        wins = malloc(sizeof(Window) * n);
        for (c = clients; c; c = c->next) wins[i++] = c->win;
    }
    XChangeProperty(dpy, root, xa_net_client_list, XA_WINDOW, 32,
                    PropModeReplace, (unsigned char *)wins, n);
    free(wins);
}

/* Fetch the title, preferring _NET_WM_NAME (UTF-8) over WM_NAME. */
static void update_title(Client *c)
{
    XTextProperty tp;
    char **list = NULL;
    int n = 0;
    free(c->title);
    c->title = NULL;
    if (XGetTextProperty(dpy, c->win, &tp, xa_net_wm_name) && tp.value) {
        c->title = strdup((char *)tp.value);
        XFree(tp.value);
    } else if (XGetWMName(dpy, c->win, &tp) && tp.value) {
        if (XmbTextPropertyToTextList(dpy, &tp, &list, &n) >= Success
            && n > 0 && list[0]) {
            c->title = strdup(list[0]);
            XFreeStringList(list);
        } else {
            c->title = strdup((char *)tp.value);
        }
        XFree(tp.value);
    }
    if (!c->title) c->title = strdup("(無題)");
}

/* Draw the frame: title bar, buttons, resize grip. Flat lines only. */
static void draw_frame(Client *c)
{
    int fw = c->fullscreen ? sw : frame_w(c);
    int fh = c->fullscreen ? sh : frame_h(c);
    Bool active = (c == focused);
    GC gc = DefaultGC(dpy, scr);
    int bx;

    if (c->fullscreen) return;   /* no decorations in fullscreen */

    /* Title bar background + bottom rule. */
    XSetForeground(dpy, gc, active ? px_title_on : px_title_off);
    XFillRectangle(dpy, c->frame, gc, 0, 0, fw, TITLE_H);
    XSetForeground(dpy, gc, px_frame_line);
    XDrawLine(dpy, c->frame, gc, 0, TITLE_H, fw, TITLE_H);

    /* Title text, left-aligned, clipped before the buttons. */
    draw_text_clip(c->frame, font, active ? &col_text : &col_dim,
                   10, TITLE_H - 9, fw - 10 - 3 * 26, c->title);

    /* Buttons at the right end of the title bar, drawn as line
     * glyphs: minimize (line), maximize (square), close (cross).
     * Order on screen: [min] [max] [close]. */
    bx = fw - 3 * 26;
    XSetForeground(dpy, gc, px_frame_line);
    XDrawLine(dpy, c->frame, gc, bx + 8, TITLE_H / 2 + 4,
              bx + 18, TITLE_H / 2 + 4);                       /* min */
    bx += 26;
    XDrawRectangle(dpy, c->frame, gc, bx + 8, TITLE_H / 2 - 5, 10, 10);
    if (c->maximized)  /* restore glyph: offset second square */
        XDrawRectangle(dpy, c->frame, gc, bx + 11, TITLE_H / 2 - 8, 10, 10);
    bx += 26;
    XDrawLine(dpy, c->frame, gc, bx + 8, TITLE_H / 2 - 5,
              bx + 18, TITLE_H / 2 + 5);                       /* close \ */
    XDrawLine(dpy, c->frame, gc, bx + 8, TITLE_H / 2 + 5,
              bx + 18, TITLE_H / 2 - 5);                       /* close / */

    /* Resize grip: three short diagonal lines, bottom-right. */
    XDrawLine(dpy, c->frame, gc, fw - 5, fh - 1, fw - 1, fh - 5);
    XDrawLine(dpy, c->frame, gc, fw - 10, fh - 1, fw - 1, fh - 10);
    XDrawLine(dpy, c->frame, gc, fw - 15, fh - 1, fw - 1, fh - 15);
}

static void focus_client(Client *c)
{
    Client *old = focused;
    /* v2.1f: raising a frame must not bury the panel under it.
     * Fullscreen windows stay above the panel on purpose. */
    if (focused == c) {
        if (c) {
            XRaiseWindow(dpy, c->frame);
            if (!c->fullscreen) XRaiseWindow(dpy, panel);
        }
        return;
    }
    focused = c;
    if (old) draw_frame(old);
    if (c) {
        XRaiseWindow(dpy, c->frame);
        if (!c->fullscreen) XRaiseWindow(dpy, panel);
        XSetInputFocus(dpy, c->win, RevertToParent, CurrentTime);
        XChangeProperty(dpy, root, xa_net_active_window, XA_WINDOW, 32,
                        PropModeReplace, (unsigned char *)&c->win, 1);
        draw_frame(c);
    } else {
        XDeleteProperty(dpy, root, xa_net_active_window);
        XSetInputFocus(dpy, root, RevertToPointerRoot, CurrentTime);
    }
}

/* Decide whether a new window is a dialog, and find its parent. */
static Window transient_parent(Window w)
{
    Window parent = None;
    XGetTransientForHint(dpy, w, &parent);
    return parent;
}

/* True when the window's atom-list property prop contains target.
 * Used for _NET_WM_WINDOW_TYPE and _NET_WM_STATE lookups. */
static Bool prop_has_atom(Window w, Atom prop, Atom target)
{
    Atom actual;
    int format;
    unsigned long nitems, after;
    unsigned char *data = NULL;
    Bool found = False;
    if (XGetWindowProperty(dpy, w, prop, 0, 16, False,
                           XA_ATOM, &actual, &format, &nitems, &after,
                           &data) == Success && data) {
        Atom *atoms = (Atom *)data;
        unsigned long i;
        for (i = 0; i < nitems; i++)
            if (atoms[i] == target) found = True;
        XFree(data);
    }
    return found;
}

/* True when the window carries an _XEMBED_INFO property. Such a
 * window is a tray icon waiting to be embedded; it must never be
 * managed as a client, no matter how it shows up. */
static Bool has_xembed_info(Window w)
{
    Atom actual;
    int format;
    unsigned long nitems, after;
    unsigned char *data = NULL;
    Bool present = False;
    if (XGetWindowProperty(dpy, w, xa_xembed_info, 0, 0, False,
                           AnyPropertyType, &actual, &format, &nitems,
                           &after, &data) == Success && actual != None)
        present = True;
    if (data) XFree(data);
    return present;
}

/* ------------------------------------------------------------------ */
/* Desktop windows (_NET_WM_WINDOW_TYPE_DESKTOP)                       */
/*                                                                     */
/* PCManFM's desktop window (the one carrying the desktop icons) is   */
/* not a client: no frame, no task button, never iconified, kept at   */
/* the bottom of the stack. We only track it so we can stop tracking  */
/* it when it goes away.                                              */
/* ------------------------------------------------------------------ */

typedef struct DesktopWin {
    Window win;
    struct DesktopWin *next;
} DesktopWin;

static DesktopWin *desktops = NULL;

static Bool find_desktop(Window w)
{
    DesktopWin *d;
    for (d = desktops; d; d = d->next)
        if (d->win == w) return True;
    return False;
}

static Bool remove_desktop(Window w)
{
    DesktopWin **pp;
    for (pp = &desktops; *pp; pp = &(*pp)->next) {
        if ((*pp)->win == w) {
            DesktopWin *dead = *pp;
            *pp = dead->next;
            free(dead);
            return True;
        }
    }
    return False;
}

static void manage_desktop(Window w)
{
    DesktopWin *d;
    if (!find_desktop(w)) {
        d = malloc(sizeof *d);
        d->win = w;
        d->next = desktops;
        desktops = d;
        XSelectInput(dpy, w, StructureNotifyMask);
    }
    XMapWindow(dpy, w);
    XLowerWindow(dpy, w);
}

/* Start managing a window: build its frame and reparent it. */
static void manage(Window w)
{
    XWindowAttributes attr;
    XSizeHints hints;
    long supplied = 0;
    Client *c, *parent_c = NULL;
    Window tp;
    unsigned long border_color;

    if (w == panel || w == desk_win || w == menu_win || w == submenu_win
        || w == vol_win) {
        XMapWindow(dpy, w);
        return;
    }
    if (find_client(w)) return;
    if (!XGetWindowAttributes(dpy, w, &attr)) return;
    if (attr.override_redirect) return;

    /* Tray icons are not clients. Applets create their icon window
     * (with _XEMBED_INFO) before any tray exists and keep it
     * unmapped; it becomes visible only through tray_dock() once
     * its SYSTEM_TRAY_REQUEST_DOCK arrives. Framing it here would
     * pin a stray task button to the panel forever, because
     * tray_dock() refuses windows that are already clients. */
    if (has_xembed_info(w)) return;

    /* Desktop windows (PCManFM's icon layer) get no frame at all. */
    if (prop_has_atom(w, xa_net_wm_window_type,
                      xa_net_wm_window_type_desktop)) {
        manage_desktop(w);
        return;
    }

    c = calloc(1, sizeof *c);
    c->win = w;
    c->w = attr.width > 0 ? attr.width : 480;
    c->h = attr.height > 0 ? attr.height : 320;
    c->x = attr.x;
    c->y = attr.y;

    if (XGetWMNormalHints(dpy, w, &hints, &supplied)
        && (hints.flags & PMinSize)) {
        c->min_w = hints.min_width;
        c->min_h = hints.min_height;
    }

    tp = transient_parent(w);
    c->is_dialog = prop_has_atom(w, xa_net_wm_window_type,
                                 xa_net_wm_window_type_dialog)
                   || tp != None;
    c->skip_taskbar = prop_has_atom(w, xa_net_wm_state,
                                    xa_net_wm_state_skip_taskbar)
                      || prop_has_atom(w, xa_net_wm_state,
                                       xa_net_wm_state_skip_pager);
    if (tp != None) parent_c = find_client(tp);

    /* Dialogs open centred over their parent (or the screen). */
    if (c->is_dialog) {
        if (parent_c) {
            c->x = parent_c->x + (frame_w(parent_c) - frame_w(c)) / 2;
            c->y = parent_c->y + (frame_h(parent_c) - frame_h(c)) / 2;
        } else {
            c->x = (sw - frame_w(c)) / 2;
            c->y = (sh - PANEL_H - frame_h(c)) / 2;
        }
    }
    /* v2.1f: cap a new window's height to the work area, so a tall
     * client can never start out running under the panel.
     * Fullscreen and maximised windows manage their own geometry. */
    if (!c->fullscreen && !c->maximized) {
        int max_h = sh - PANEL_H - TITLE_H - BORDER_W;
        if (max_h < 1) max_h = 1;
        if (c->h > max_h) c->h = max_h;
    }
    /* Keep the frame on the screen and above the panel. */
    if (c->x < 0) c->x = 0;
    if (c->y < 0) c->y = 0;
    if (c->y + frame_h(c) > sh - PANEL_H) c->y = sh - PANEL_H - frame_h(c);
    if (c->y < 0) c->y = 0;

    border_color = px_frame_line;
    c->frame = XCreateSimpleWindow(dpy, root, c->x, c->y,
                                   frame_w(c), frame_h(c), BORDER_W,
                                   border_color, px_title_off);
    XSelectInput(dpy, c->frame,
                 ExposureMask | ButtonPressMask | ButtonReleaseMask
                 | PointerMotionMask | SubstructureRedirectMask
                 | SubstructureNotifyMask);
    XDefineCursor(dpy, c->frame, cur_arrow);
    XSelectInput(dpy, w,
                 EnterWindowMask | PropertyChangeMask | FocusChangeMask
                 | StructureNotifyMask);
    /* Click-to-focus: swallow the click, focus, then replay it. */
    XGrabButton(dpy, Button1, AnyModifier, w, False,
                ButtonPressMask, GrabModeSync, GrabModeAsync, None, None);

    XAddToSaveSet(dpy, w);
    /* Adopting an already-mapped window (startup scan / 1 s tick):
     * XReparentWindow unmaps and remaps it, which queues an
     * UnmapNotify for w. We selected StructureNotifyMask on w
     * above, so without this guard handle_unmap_notify() mistakes
     * our own reparent for a withdrawal and unmanages the window
     * straight back to the root -- the automatic live-USB warning
     * gxmessage, mapped before the WM finished starting, was
     * adopted and dropped every tick and never showed framed
     * (QEMU v2.1j/v2.1k). A window that arrives via MapRequest is
     * still unmapped here and generates no such event. */
    if (attr.map_state == IsViewable)
        c->ignore_unmap = 1;
    XReparentWindow(dpy, w, c->frame, BORDER_W, TITLE_H);
    XMapWindow(dpy, c->frame);
    XMapWindow(dpy, w);

    c->next = clients;
    clients = c;
    update_title(c);
    set_frame_extents(c);
    set_wm_state(c, 1);
    XChangeProperty(dpy, w, xa_net_wm_desktop, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)&(unsigned long){0}, 1);
    update_client_list();
    draw_frame(c);
    focus_client(c);
    XRaiseWindow(dpy, panel);
}

/* Stop managing a window (it was destroyed or withdrawn). */
static void unmanage(Client *c, Bool reparent_back)
{
    Client **pp;
    for (pp = &clients; *pp && *pp != c; pp = &(*pp)->next) ;
    if (*pp) *pp = c->next;
    if (reparent_back) {
        XReparentWindow(dpy, c->win, root, c->x, c->y);
        XRemoveFromSaveSet(dpy, c->win);
    }
    XDestroyWindow(dpy, c->frame);
    if (focused == c) {
        focused = NULL;
        focus_client(clients);  /* fall back to the newest window */
    }
    free(c->title);
    free(c);
    update_client_list();
}

/* --- Window state changes ------------------------------------------ */

static void iconify(Client *c)
{
    c->iconic = True;
    set_wm_state(c, 3);
    XUnmapWindow(dpy, c->win);
    XUnmapWindow(dpy, c->frame);
    if (focused == c) { focused = NULL; focus_client(NULL); }
}

static void deiconify(Client *c)
{
    c->iconic = False;
    set_wm_state(c, 1);
    XMapWindow(dpy, c->win);
    XMapWindow(dpy, c->frame);
    focus_client(c);
}

static void set_maximized(Client *c, Bool on)
{
    if (c->fullscreen || c->maximized == on) return;
    if (on) {
        c->saved_x = c->x; c->saved_y = c->y;
        c->saved_w = c->w; c->saved_h = c->h;
        c->x = 0; c->y = 0;
        c->w = sw - 2 * BORDER_W;
        c->h = sh - PANEL_H - TITLE_H - BORDER_W;
        c->maximized = True;
    } else {
        c->x = c->saved_x; c->y = c->saved_y;
        c->w = c->saved_w; c->h = c->saved_h;
        c->maximized = False;
    }
    apply_geometry(c);
    draw_frame(c);
}

static void set_fullscreen(Client *c, Bool on)
{
    if (c->fullscreen == on) return;
    if (on) {
        if (!c->maximized) {
            c->saved_x = c->x; c->saved_y = c->y;
            c->saved_w = c->w; c->saved_h = c->h;
        }
        c->fullscreen = True;
        apply_geometry(c);
        XRaiseWindow(dpy, c->frame);   /* above the panel */
    } else {
        c->fullscreen = False;
        if (!c->maximized) {
            c->x = c->saved_x; c->y = c->saved_y;
            c->w = c->saved_w; c->h = c->saved_h;
        }
        apply_geometry(c);
        XRaiseWindow(dpy, panel);
    }
    draw_frame(c);
}

/* Ask a client to close (WM_DELETE_WINDOW), kill it if it refuses
 * to declare the protocol. */
static void close_client(Client *c)
{
    Atom *protocols = NULL;
    int n = 0, i;
    Bool has_delete = False;
    if (XGetWMProtocols(dpy, c->win, &protocols, &n)) {
        for (i = 0; i < n; i++)
            if (protocols[i] == xa_wm_delete) has_delete = True;
        XFree(protocols);
    }
    if (has_delete) {
        XEvent ev;
        memset(&ev, 0, sizeof ev);
        ev.type = ClientMessage;
        ev.xclient.window = c->win;
        ev.xclient.message_type = xa_wm_protocols;
        ev.xclient.format = 32;
        ev.xclient.data.l[0] = (long)xa_wm_delete;
        ev.xclient.data.l[1] = CurrentTime;
        XSendEvent(dpy, c->win, False, NoEventMask, &ev);
    } else {
        XKillClient(dpy, c->win);
    }
}

/* ------------------------------------------------------------------ */
/* Panel, start menu, mouse handling, event loop, main                 */
/* ------------------------------------------------------------------ */

#include <X11/keysym.h>

static void open_menu(void);
static void close_menu(void);
static void draw_panel(void);
static void open_vol_popup(void);
static void close_vol_popup(void);

/* ------------------------------------------------------------------ */
/* System tray (_NET_SYSTEM_TRAY + XEMBED)                             */
/*                                                                     */
/* The panel window itself owns the _NET_SYSTEM_TRAY_S0 selection     */
/* and docked icons are reparented straight into the panel, to the    */
/* left of the text indicators. Icons in the tray are not clients:    */
/* no frame, no task button.                                          */
/* ------------------------------------------------------------------ */

typedef struct TrayIcon {
    Window win;
    Bool mapped;             /* shown (per _XEMBED_INFO / map state) */
    int lx, ly;              /* last position we placed it at        */
    struct TrayIcon *next;
} TrayIcon;

static TrayIcon *tray_icons = NULL;

static TrayIcon *find_tray_icon(Window w)
{
    TrayIcon *t;
    for (t = tray_icons; t; t = t->next)
        if (t->win == w) return t;
    return NULL;
}

static int tray_visible_count(void)
{
    TrayIcon *t;
    int n = 0;
    for (t = tray_icons; t; t = t->next)
        if (t->mapped) n++;
    return n;
}

/* Total pixel width of the tray area (0 when nothing is docked). */
static int tray_area_width(void)
{
    int n = tray_visible_count();
    if (n == 0) return 0;
    return n * (TRAY_ICON_SZ + TRAY_PAD) - TRAY_PAD;
}

/* Place all visible icons in a row ending at right_edge (panel
 * coordinates). Icons are only moved when their slot changes, so
 * the per-second panel redraw does not spam ConfigureNotifies. */
static void layout_tray(int right_edge)
{
    TrayIcon *t;
    int x = right_edge - tray_area_width();
    for (t = tray_icons; t; t = t->next) {
        int y = (PANEL_H - TRAY_ICON_SZ) / 2;
        if (!t->mapped) continue;
        if (t->lx != x || t->ly != y) {
            XMoveResizeWindow(dpy, t->win, x, y,
                              TRAY_ICON_SZ, TRAY_ICON_SZ);
            t->lx = x;
            t->ly = y;
        }
        x += TRAY_ICON_SZ + TRAY_PAD;
    }
}

/* Read _XEMBED_INFO: returns False when the property is absent
 * (callers then assume the icon wants to be mapped). */
static Bool xembed_info_mapped(Window w)
{
    Atom actual;
    int format;
    unsigned long nitems, after;
    unsigned char *data = NULL;
    Bool mapped = True;
    if (XGetWindowProperty(dpy, w, xa_xembed_info, 0, 2, False,
                           AnyPropertyType, &actual, &format, &nitems,
                           &after, &data) == Success && data) {
        if (nitems >= 2) {
            unsigned long *info = (unsigned long *)data;
            mapped = (info[1] & 1) ? True : False;  /* XEMBED_MAPPED */
        }
        XFree(data);
    }
    return mapped;
}

static void tray_update_info(TrayIcon *t)
{
    Bool want = xembed_info_mapped(t->win);
    if (want && !t->mapped) {
        t->mapped = True;
        XMapWindow(dpy, t->win);
    } else if (!want && t->mapped) {
        t->mapped = False;
        XUnmapWindow(dpy, t->win);
    } else {
        return;
    }
    draw_panel();
}

/* Dock an icon window that sent SYSTEM_TRAY_REQUEST_DOCK. */
static void tray_dock(Window icon)
{
    TrayIcon *t;
    XEvent ev;
    Client *cl;
    if (icon == None || find_tray_icon(icon))
        return;
    /* A dock request always wins over client state: if the window
     * was somehow adopted as a client before it could dock (e.g.
     * it was mapped while no tray owned the selection), hand it
     * back to the root first and then embed it properly. */
    cl = find_client(icon);
    if (cl) unmanage(cl, True);
    t = calloc(1, sizeof *t);
    t->win = icon;
    t->lx = -1;
    t->ly = -1;
    t->mapped = xembed_info_mapped(icon);
    t->next = tray_icons;
    tray_icons = t;

    XSelectInput(dpy, icon, StructureNotifyMask | PropertyChangeMask);
    XAddToSaveSet(dpy, icon);
    XReparentWindow(dpy, icon, panel, 0, 0);

    /* XEMBED_EMBEDDED_NOTIFY: tells the icon it is docked, and in
     * which window. GtkStatusIcon waits for this before drawing. */
    memset(&ev, 0, sizeof ev);
    ev.type = ClientMessage;
    ev.xclient.window = icon;
    ev.xclient.message_type = xa_xembed;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = CurrentTime;
    ev.xclient.data.l[1] = 0;              /* XEMBED_EMBEDDED_NOTIFY */
    ev.xclient.data.l[2] = 0;              /* protocol version 0     */
    ev.xclient.data.l[3] = (long)panel;    /* the embedder window    */
    XSendEvent(dpy, icon, False, NoEventMask, &ev);

    if (t->mapped) XMapWindow(dpy, icon);
    draw_panel();
}

/* Remove an icon from the tray (it was destroyed). Returns True
 * when the window was a tray icon. */
static Bool tray_remove(Window w)
{
    TrayIcon **pp;
    for (pp = &tray_icons; *pp; pp = &(*pp)->next) {
        if ((*pp)->win == w) {
            TrayIcon *dead = *pp;
            *pp = dead->next;
            free(dead);
            return True;
        }
    }
    return False;
}

/* Claim the tray selection for the panel and broadcast MANAGER so
 * applets that are already running dock themselves. */
static void tray_init(void)
{
    unsigned long orient = 0;              /* horizontal */
    VisualID vid = XVisualIDFromVisual(DefaultVisual(dpy, scr));
    XEvent ev;

    XSetSelectionOwner(dpy, xa_net_system_tray_s0, panel, CurrentTime);
    if (XGetSelectionOwner(dpy, xa_net_system_tray_s0) != panel) {
        fprintf(stderr, "34os-wm: could not own the system tray\n");
        return;
    }
    XChangeProperty(dpy, panel, xa_net_system_tray_orientation,
                    XA_CARDINAL, 32, PropModeReplace,
                    (unsigned char *)&orient, 1);
    XChangeProperty(dpy, panel, xa_net_system_tray_visual,
                    XA_VISUALID, 32, PropModeReplace,
                    (unsigned char *)&vid, 1);

    memset(&ev, 0, sizeof ev);
    ev.type = ClientMessage;
    ev.xclient.window = root;
    ev.xclient.message_type = xa_manager;
    ev.xclient.format = 32;
    ev.xclient.data.l[0] = CurrentTime;
    ev.xclient.data.l[1] = (long)xa_net_system_tray_s0;
    ev.xclient.data.l[2] = (long)panel;
    XSendEvent(dpy, root, False, StructureNotifyMask, &ev);
}

/* ------------------------------------------------------------------ */
/* Panel                                                               */
/* ------------------------------------------------------------------ */

/* Cached indicator values, refreshed by refresh_indicators(). */
static int ind_battery = -1;       /* -1 = no battery        */
static int ind_volume  = -1;       /* -1 = unavailable       */
static int ind_net_up  = 0;
static int ind_wifi    = 0;

static void refresh_indicators(Bool force)
{
    static time_t last_vol = 0;
    static time_t last_nm = 0;
    time_t now = time(NULL);
    ind_battery = read_battery();
    ind_net_up = read_network(&ind_wifi);
    if (force || now - last_nm >= 15) {   /* nmcli is a subprocess; popen blocks the event loop, keep it rare (v2.1k) */
        read_nm_state();
        last_nm = now;
    }
    if (force || now - last_vol >= 15) {  /* amixer is a subprocess; popen blocks the event loop, keep it rare (v2.1k) */
        ind_volume = read_volume();
        last_vol = now;
    }
}

/* Task button rectangles from the last draw_panel(), for clicks. */
#define MAX_TASKBTNS 64
static struct { Client *c; int x, w; } taskbtns[MAX_TASKBTNS];
static int taskbtn_count = 0;

/* Volume indicator rectangle from the last draw_panel() (panel
 * coordinates); vol_ind_x is -1 when no volume indicator is shown. */
static int vol_ind_x = -1, vol_ind_w = 0;

static Bool client_alive(Client *c)
{
    Client *p;
    for (p = clients; p; p = p->next)
        if (p == c) return True;
    return False;
}

/* Baseline y that vertically centres font f inside a box of
 * height h whose top edge is at y0. */
static int centred_baseline(XftFont *f, int y0, int h)
{
    return y0 + (h - (f->ascent + f->descent)) / 2 + f->ascent;
}

static void draw_panel(void)
{
    GC gc = DefaultGC(dpy, scr);
    Client *c;
    char date[32], timestr[16], clockbuf[64];
    char ind[5][64];
    int ind_ws[5];
    int ind_n = 0, ind_w_total = 0, clock_w, ind_x, tasks_right;
    int vol_idx = -1, net_idx = -1, tray_tw;
    Bool net_down = False;
    int n, i, tx, avail, bw;

    if (!panel) return;

    /* Layout first: clock at the right edge, indicators to its
     * left, the tray area to the left of the indicators, and task
     * buttons in whatever room remains. */
    format_clock(date, sizeof date, timestr, sizeof timestr);
    snprintf(clockbuf, sizeof clockbuf, "%s  %s", date, timestr);
    clock_w = text_w(font_big, clockbuf);

    /* Built-in status indicators, prototype style: the panel speaks
     * for itself instead of relying on foreign tray applets. Order
     * matches the UI prototype: hotspot, network, volume, battery,
     * then the clock at the right edge. */
    if (ind_nm_valid) {
        snprintf(ind[ind_n], sizeof ind[0], "共感通信 %s",
                 ind_hotspot > 0 ? "ON" : "OFF");
        ind_n++;
    }
    net_idx = ind_n;
    if (ind_nm_valid) {
        if (ind_ssid[0])
            snprintf(ind[ind_n], sizeof ind[0], "%s", ind_ssid);
        else if (ind_nm_wired)
            snprintf(ind[ind_n], sizeof ind[0], "%s", "有線");
        else if (ind_hotspot > 0)
            snprintf(ind[ind_n], sizeof ind[0], "%s", "接続済み");
        else {
            snprintf(ind[ind_n], sizeof ind[0], "%s", "未接続");
            net_down = True;
        }
    } else if (ind_net_up) {
        snprintf(ind[ind_n], sizeof ind[0], "%s",
                 ind_wifi ? "接続済み" : "有線");
    } else {
        snprintf(ind[ind_n], sizeof ind[0], "%s", "未接続");
        net_down = True;
    }
    ind_n++;
    if (ind_volume >= 0) {
        vol_idx = ind_n;
        snprintf(ind[ind_n], sizeof ind[0], "音量 %d%%", ind_volume);
        ind_n++;
    }
    if (ind_battery >= 0) {
        snprintf(ind[ind_n], sizeof ind[0], "電池 %d%%", ind_battery);
        ind_n++;
    }
    for (i = 0; i < ind_n; i++) {
        ind_ws[i] = text_w(font, ind[i]);
        ind_w_total += ind_ws[i] + 16;
    }
    tray_tw = tray_area_width();
    ind_x = sw - 10 - clock_w - 18 - ind_w_total
            - (tray_tw ? tray_tw + 10 : 0);
    tasks_right = ind_x - 8;
    vol_ind_x = -1;
    vol_ind_w = 0;

    /* Background + top rule. */
    XSetForeground(dpy, gc, px_panel_bg);
    XFillRectangle(dpy, panel, gc, 0, 0, sw, PANEL_H);
    XSetForeground(dpy, gc, px_panel_line);
    XDrawLine(dpy, panel, gc, 0, 0, sw, 0);

    /* Start button (bottom-left). Highlighted while the menu is up. */
    XSetForeground(dpy, gc, menu_win ? px_task_on : px_task_off);
    XFillRectangle(dpy, panel, gc, 4, 5, STARTBTN_W - 8, PANEL_H - 10);
    XSetForeground(dpy, gc, px_panel_line);
    XDrawRectangle(dpy, panel, gc, 4, 5, STARTBTN_W - 8, PANEL_H - 10);
    draw_text(panel, font_big, &col_text,
              4 + (STARTBTN_W - 8 - text_w(font_big, "34OS")) / 2,
              centred_baseline(font_big, 0, PANEL_H), "34OS");

    /* Task buttons, in client-list order. Windows that asked to
     * skip the taskbar (applets, desktop helpers) get no button. */
    n = 0;
    for (c = clients; c; c = c->next)
        if (!c->skip_taskbar) n++;
    tx = STARTBTN_W + 8;
    avail = tasks_right - tx;
    taskbtn_count = 0;
    if (n > 0 && avail > 40) {
        bw = avail / n - 4;
        if (bw > TASKBTN_MAXW) bw = TASKBTN_MAXW;
        if (bw < 28) bw = 28;
        i = 0;
        for (c = clients; c && i < MAX_TASKBTNS; c = c->next) {
            int bx, wdt;
            if (c->skip_taskbar) continue;
            bx = tx + i * (bw + 4);
            wdt = bw;
            if (bx + wdt > tasks_right) wdt = tasks_right - bx;
            if (wdt < 24) break;
            i++;
            taskbtns[taskbtn_count].c = c;
            taskbtns[taskbtn_count].x = bx;
            taskbtns[taskbtn_count].w = wdt;
            taskbtn_count++;
            XSetForeground(dpy, gc,
                           (c == focused && !c->iconic)
                           ? px_task_on : px_task_off);
            XFillRectangle(dpy, panel, gc, bx, 6, wdt, PANEL_H - 12);
            XSetForeground(dpy, gc, px_panel_line);
            XDrawRectangle(dpy, panel, gc, bx, 6, wdt, PANEL_H - 12);
            draw_text_clip(panel, font, c->iconic ? &col_dim : &col_text,
                           bx + 8, centred_baseline(font, 0, PANEL_H),
                           wdt - 16, c->title);
        }
    }

    /* Tray icons sit between the task buttons and the indicators. */
    if (tray_tw) layout_tray(ind_x - 10);

    /* Indicators + clock. */
    for (i = 0; i < ind_n; i++) {
        const XftColor *col = (i == net_idx && net_down) ? &col_dim : &col_text;
        if (i == vol_idx) { vol_ind_x = ind_x; vol_ind_w = ind_ws[i]; }
        draw_text(panel, font, col, ind_x,
                  centred_baseline(font, 0, PANEL_H), ind[i]);
        ind_x += ind_ws[i] + 16;
    }
    draw_text(panel, font_big, &col_text, sw - 10 - clock_w,
              centred_baseline(font_big, 0, PANEL_H), clockbuf);
    XFlush(dpy);
}

static void panel_click(int x, int button)
{
    int i;
    if (button != Button1) return;
    if (x < STARTBTN_W) {
        if (menu_win) close_menu();
        else open_menu();
        return;
    }
    if (vol_ind_x >= 0 && x >= vol_ind_x && x < vol_ind_x + vol_ind_w) {
        if (vol_win) close_vol_popup();
        else open_vol_popup();
        return;
    }
    for (i = 0; i < taskbtn_count; i++) {
        if (x >= taskbtns[i].x && x < taskbtns[i].x + taskbtns[i].w) {
            Client *c = taskbtns[i].c;
            if (!client_alive(c)) { draw_panel(); return; }
            if (c->iconic) deiconify(c);
            else focus_client(c);
            draw_panel();
            return;
        }
    }
}

static void create_panel(void)
{
    XSetWindowAttributes attr;
    unsigned long strut_partial[12];
    unsigned long strut[4];
    Atom xa_net_wm_strut;
    int i;

    attr.override_redirect = True;
    attr.background_pixel = px_panel_bg;
    /* SubstructureNotifyMask is for the tray icons docked into the
     * panel: we hear about their map/unmap/destroy. */
    attr.event_mask = ExposureMask | ButtonPressMask
                      | SubstructureNotifyMask;
    panel = XCreateWindow(dpy, root, 0, sh - PANEL_H,
                          (unsigned)sw, PANEL_H, 1,
                          CopyFromParent, InputOutput, CopyFromParent,
                          CWOverrideRedirect | CWBackPixel | CWEventMask,
                          &attr);
    XSetWindowBorder(dpy, panel, px_panel_line);
    XDefineCursor(dpy, panel, cur_arrow);
    XChangeProperty(dpy, panel, xa_net_wm_window_type, XA_ATOM, 32,
                    PropModeReplace,
                    (unsigned char *)&xa_net_wm_window_type_dock, 1);
    for (i = 0; i < 12; i++) strut_partial[i] = 0;
    strut_partial[3] = PANEL_H;                    /* bottom        */
    strut_partial[10] = 0;                         /* bottom start  */
    strut_partial[11] = (unsigned long)(sw - 1);   /* bottom end    */
    XChangeProperty(dpy, panel, xa_net_wm_strut_partial, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)strut_partial, 12);
    xa_net_wm_strut = XInternAtom(dpy, "_NET_WM_STRUT", False);
    strut[0] = strut[1] = strut[2] = 0;
    strut[3] = PANEL_H;
    XChangeProperty(dpy, panel, xa_net_wm_strut, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)strut, 4);
    XMapWindow(dpy, panel);
}

/* ------------------------------------------------------------------ */
/* Start menu + submenus                                               */
/* ------------------------------------------------------------------ */

static int menu_y;                 /* root y of the main menu       */
static int submenu_x, submenu_y;   /* root position of the submenu  */
static int submenu_count;          /* item count of the open submenu */

static void close_submenu(void)
{
    if (submenu_win) {
        XDestroyWindow(dpy, submenu_win);
        submenu_win = 0;
    }
    submenu_parent = -1;
    submenu_hover = -1;
    submenu_count = 0;
}

static void close_menu(void)
{
    if (!menu_win) return;
    close_submenu();
    XDestroyWindow(dpy, menu_win);
    menu_win = 0;
    menu_hover = -1;
    XUngrabPointer(dpy, CurrentTime);
    XUngrabKeyboard(dpy, CurrentTime);
    draw_panel();
}

static void draw_menu(void)
{
    GC gc = DefaultGC(dpy, scr);
    int i, count = main_menu_count;
    if (!menu_win) return;
    XSetForeground(dpy, gc, px_menu_bg);
    XFillRectangle(dpy, menu_win, gc, 0, 0, MENU_W, count * MENU_ITEM_H);
    for (i = 0; i < count; i++) {
        int y0 = i * MENU_ITEM_H;
        if (i == menu_hover) {
            XSetForeground(dpy, gc, px_menu_hover);
            XFillRectangle(dpy, menu_win, gc, 0, y0, MENU_W, MENU_ITEM_H);
        }
        draw_text(menu_win, font, &col_text, 12,
                  centred_baseline(font, y0, MENU_ITEM_H),
                  main_menu[i].label);
        if (main_menu[i].has_submenu) {   /* ">" line glyph */
            int cy = y0 + MENU_ITEM_H / 2;
            XSetForeground(dpy, gc, px_frame_line);
            XDrawLine(dpy, menu_win, gc, MENU_W - 18, cy - 5,
                      MENU_W - 10, cy);
            XDrawLine(dpy, menu_win, gc, MENU_W - 10, cy,
                      MENU_W - 18, cy + 5);
        }
    }
}

static void draw_submenu(void)
{
    GC gc = DefaultGC(dpy, scr);
    const MenuItem *items;
    int count, i;
    if (!submenu_win || submenu_parent < 0) return;
    items = submenu_items(submenu_parent, &count);
    XSetForeground(dpy, gc, px_menu_bg);
    XFillRectangle(dpy, submenu_win, gc, 0, 0, MENU_W, count * MENU_ITEM_H);
    for (i = 0; i < count; i++) {
        int y0 = i * MENU_ITEM_H;
        if (i == submenu_hover) {
            XSetForeground(dpy, gc, px_menu_hover);
            XFillRectangle(dpy, submenu_win, gc, 0, y0,
                           MENU_W, MENU_ITEM_H);
        }
        draw_text(submenu_win, font, &col_text, 12,
                  centred_baseline(font, y0, MENU_ITEM_H), items[i].label);
    }
}

static void open_submenu(int parent)
{
    XSetWindowAttributes attr;
    int count, h;
    if (submenu_win && submenu_parent == parent) return;
    close_submenu();
    (void)submenu_items(parent, &count);
    submenu_count = count;
    submenu_parent = parent;
    submenu_hover = -1;
    h = count * MENU_ITEM_H;
    submenu_x = MENU_W;
    submenu_y = menu_y + parent * MENU_ITEM_H;
    if (submenu_y + h > sh - PANEL_H) submenu_y = sh - PANEL_H - h;
    if (submenu_y < 0) submenu_y = 0;
    attr.override_redirect = True;
    attr.background_pixel = px_menu_bg;
    attr.event_mask = ExposureMask;
    submenu_win = XCreateWindow(dpy, root, submenu_x, submenu_y,
                                MENU_W, (unsigned)h, 1,
                                CopyFromParent, InputOutput, CopyFromParent,
                                CWOverrideRedirect | CWBackPixel
                                | CWEventMask, &attr);
    XSetWindowBorder(dpy, submenu_win, px_frame_line);
    XMapWindow(dpy, submenu_win);
    draw_submenu();
}

static void open_menu(void)
{
    XSetWindowAttributes attr;
    int h = main_menu_count * MENU_ITEM_H;
    if (menu_win) return;
    if (vol_win) close_vol_popup();
    menu_y = sh - PANEL_H - h;
    if (menu_y < 0) menu_y = 0;
    attr.override_redirect = True;
    attr.background_pixel = px_menu_bg;
    attr.event_mask = ExposureMask;
    menu_win = XCreateWindow(dpy, root, 0, menu_y, MENU_W, (unsigned)h, 1,
                             CopyFromParent, InputOutput, CopyFromParent,
                             CWOverrideRedirect | CWBackPixel | CWEventMask,
                             &attr);
    XSetWindowBorder(dpy, menu_win, px_frame_line);
    menu_hover = -1;
    XMapWindow(dpy, menu_win);
    /* Grab pointer + keyboard so clicks outside the menu and the
     * Escape key reach us wherever the pointer is. */
    XGrabPointer(dpy, root, False,
                 ButtonPressMask | ButtonReleaseMask | PointerMotionMask,
                 GrabModeAsync, GrabModeAsync, None, cur_arrow, CurrentTime);
    XGrabKeyboard(dpy, root, False, GrabModeAsync, GrabModeAsync,
                  CurrentTime);
    draw_menu();
    draw_panel();
}

static void menu_motion(int xr, int yr)
{
    int mh = main_menu_count * MENU_ITEM_H;
    if (xr >= 0 && xr < MENU_W && yr >= menu_y && yr < menu_y + mh) {
        int idx = (yr - menu_y) / MENU_ITEM_H;
        if (idx != menu_hover) {
            menu_hover = idx;
            draw_menu();
            if (main_menu[idx].has_submenu) open_submenu(idx);
            else if (submenu_win) close_submenu();
        }
        return;
    }
    if (submenu_win && xr >= submenu_x && xr < submenu_x + MENU_W
        && yr >= submenu_y && yr < submenu_y + submenu_count * MENU_ITEM_H) {
        int idx = (yr - submenu_y) / MENU_ITEM_H;
        if (idx != submenu_hover) {
            submenu_hover = idx;
            draw_submenu();
        }
        return;
    }
    if (menu_hover != -1) { menu_hover = -1; draw_menu(); }
    if (submenu_hover != -1) { submenu_hover = -1; draw_submenu(); }
}

static void menu_click(int xr, int yr, int button)
{
    int mh = main_menu_count * MENU_ITEM_H;
    if (button != Button1) return;
    if (submenu_win && xr >= submenu_x && xr < submenu_x + MENU_W
        && yr >= submenu_y && yr < submenu_y + submenu_count * MENU_ITEM_H) {
        int idx = (yr - submenu_y) / MENU_ITEM_H;
        int count;
        const MenuItem *items = submenu_items(submenu_parent, &count);
        enum Action a;
        if (idx < 0 || idx >= count) return;
        a = items[idx].action;
        close_menu();
        run_action(a);
        return;
    }
    if (xr >= 0 && xr < MENU_W && yr >= menu_y && yr < menu_y + mh) {
        int idx = (yr - menu_y) / MENU_ITEM_H;
        if (main_menu[idx].has_submenu) {
            menu_hover = idx;
            open_submenu(idx);
            draw_menu();
            return;
        }
        {
            enum Action a = main_menu[idx].action;
            close_menu();
            run_action(a);
        }
        return;
    }
    /* Anywhere else, including the start button again: just close. */
    close_menu();
}

/* ------------------------------------------------------------------ */
/* Volume popup                                                        */
/*                                                                     */
/* Clicking the panel's volume indicator opens a small popup with a  */
/* horizontal slider (Windows 11 quick-settings style): speaker      */
/* glyph on the left, slider, percentage. Dragging sets the volume   */
/* through amixer; clicking the speaker toggles mute; clicking       */
/* anywhere outside (or Escape) closes it. Uses the same pointer/    */
/* keyboard grab approach as the start menu.                         */
/* ------------------------------------------------------------------ */

static int vol_popup_x, vol_popup_y;   /* root position of the popup */
static int vol_value = -1;             /* popup's volume, -1 unknown */
static Bool vol_muted = False;
static Bool vol_dragging = False;
static int vol_last_applied = -1;      /* last value sent to amixer  */

/* Slider track span in popup-local coordinates. */
#define VOL_SLIDER_X0 42
#define VOL_SLIDER_X1 (VOL_POPUP_W - 54)
#define VOL_SPEAKER_X1 36              /* speaker glyph area ends here */

static void draw_vol_popup(void)
{
    GC gc = DefaultGC(dpy, scr);
    int cy = VOL_POPUP_H / 2;
    int kx, v;
    char buf[16];

    if (!vol_win) return;
    XSetForeground(dpy, gc, px_menu_bg);
    XFillRectangle(dpy, vol_win, gc, 0, 0, VOL_POPUP_W, VOL_POPUP_H);

    /* Speaker glyph: a small box + wedge outline, line art only. */
    XSetForeground(dpy, gc, px_frame_line);
    XDrawRectangle(dpy, vol_win, gc, 10, cy - 3, 4, 6);
    XDrawLine(dpy, vol_win, gc, 14, cy - 3, 20, cy - 8);
    XDrawLine(dpy, vol_win, gc, 20, cy - 8, 20, cy + 8);
    XDrawLine(dpy, vol_win, gc, 20, cy + 8, 14, cy + 3);
    if (vol_muted) {                     /* cross = muted */
        XDrawLine(dpy, vol_win, gc, 25, cy - 5, 33, cy + 5);
        XDrawLine(dpy, vol_win, gc, 25, cy + 5, 33, cy - 5);
    } else {                             /* two arcs = sound waves */
        XDrawArc(dpy, vol_win, gc, 23, cy - 5, 7, 10, -60 * 64, 120 * 64);
        XDrawArc(dpy, vol_win, gc, 25, cy - 9, 11, 18, -60 * 64, 120 * 64);
    }

    /* Slider: dim track, bright filled part, square knob. */
    v = vol_value < 0 ? 0 : vol_value;
    kx = VOL_SLIDER_X0 + (VOL_SLIDER_X1 - VOL_SLIDER_X0) * v / 100;
    XSetForeground(dpy, gc, px_panel_line);
    XDrawLine(dpy, vol_win, gc, VOL_SLIDER_X0, cy, VOL_SLIDER_X1, cy);
    XSetForeground(dpy, gc, px_text);
    XDrawLine(dpy, vol_win, gc, VOL_SLIDER_X0, cy, kx, cy);
    XFillRectangle(dpy, vol_win, gc, kx - 5, cy - 5, 10, 10);
    XSetForeground(dpy, gc, px_frame_line);
    XDrawRectangle(dpy, vol_win, gc, kx - 5, cy - 5, 10, 10);

    if (vol_value >= 0)
        snprintf(buf, sizeof buf, "%d%%", vol_value);
    else
        snprintf(buf, sizeof buf, "--%%");
    draw_text(vol_win, font, vol_muted ? &col_dim : &col_text,
              VOL_SLIDER_X1 + 10, centred_baseline(font, 0, VOL_POPUP_H),
              buf);
    XFlush(dpy);
}

/* Send a volume value to amixer. While muted, setting a value also
 * unmutes (that is what users expect from a slider). */
static void apply_volume(int v)
{
    char buf[16];
    const char *const cmd_unmute[] = { "amixer", "set", "Master", buf,
                                       "unmute", NULL };
    const char *const cmd_plain[]  = { "amixer", "set", "Master", buf,
                                       NULL };
    snprintf(buf, sizeof buf, "%d%%", v);
    spawn(vol_muted ? cmd_unmute : cmd_plain);
    if (vol_muted) vol_muted = False;
    vol_last_applied = v;
    ind_volume = v;              /* keep the panel text in sync */
}

/* Set the popup's volume; amixer is only called when the value moved
 * enough, except when force is set (drag end). */
static void vol_set(int v, Bool force)
{
    if (v < 0) v = 0;
    if (v > 100) v = 100;
    vol_value = v;
    if (force || vol_last_applied < 0
        || abs(v - vol_last_applied) >= 2)
        apply_volume(v);
    draw_vol_popup();
}

static int vol_from_x(int lx)
{
    int v;
    if (lx <= VOL_SLIDER_X0) return 0;
    if (lx >= VOL_SLIDER_X1) return 100;
    v = (lx - VOL_SLIDER_X0) * 100 / (VOL_SLIDER_X1 - VOL_SLIDER_X0);
    return v;
}

static void close_vol_popup(void)
{
    if (!vol_win) return;
    XDestroyWindow(dpy, vol_win);
    vol_win = 0;
    vol_dragging = False;
    vol_last_applied = -1;
    XUngrabPointer(dpy, CurrentTime);
    XUngrabKeyboard(dpy, CurrentTime);
    /* Keep the panel's volume text in sync with what the popup just
     * applied, instead of waiting for the next amixer poll. */
    if (vol_value >= 0) ind_volume = vol_value;
    draw_panel();
}

static void open_vol_popup(void)
{
    XSetWindowAttributes attr;
    int muted = 0, cx;
    if (vol_win) return;
    if (menu_win) close_menu();
    vol_value = read_volume_ex(&muted);
    vol_muted = muted ? True : False;
    vol_last_applied = vol_value;
    vol_dragging = False;

    cx = vol_ind_x + vol_ind_w / 2;
    vol_popup_x = cx - VOL_POPUP_W / 2;
    if (vol_popup_x < 0) vol_popup_x = 0;
    if (vol_popup_x + VOL_POPUP_W > sw) vol_popup_x = sw - VOL_POPUP_W;
    vol_popup_y = sh - PANEL_H - VOL_POPUP_H;

    attr.override_redirect = True;
    attr.background_pixel = px_menu_bg;
    attr.event_mask = ExposureMask;
    vol_win = XCreateWindow(dpy, root, vol_popup_x, vol_popup_y,
                            VOL_POPUP_W, VOL_POPUP_H, 1,
                            CopyFromParent, InputOutput, CopyFromParent,
                            CWOverrideRedirect | CWBackPixel | CWEventMask,
                            &attr);
    XSetWindowBorder(dpy, vol_win, px_frame_line);
    XDefineCursor(dpy, vol_win, cur_arrow);
    XMapWindow(dpy, vol_win);
    /* Same grab approach as the start menu: outside clicks and
     * Escape reach us wherever the pointer is. */
    XGrabPointer(dpy, root, False,
                 ButtonPressMask | ButtonReleaseMask | PointerMotionMask,
                 GrabModeAsync, GrabModeAsync, None, cur_arrow, CurrentTime);
    XGrabKeyboard(dpy, root, False, GrabModeAsync, GrabModeAsync,
                  CurrentTime);
    draw_vol_popup();
}

static void vol_click(int xr, int yr, int button)
{
    int lx, ly;
    if (button != Button1) return;
    lx = xr - vol_popup_x;
    ly = yr - vol_popup_y;
    if (lx >= 0 && lx < VOL_POPUP_W && ly >= 0 && ly < VOL_POPUP_H) {
        if (lx < VOL_SPEAKER_X1) {       /* speaker: toggle mute */
            const char *const cmd[] = { "amixer", "set", "Master",
                                        "toggle", NULL };
            spawn(cmd);
            vol_muted = !vol_muted;
            draw_vol_popup();
            return;
        }
        vol_dragging = True;
        vol_set(vol_from_x(lx), False);
        return;
    }
    /* Anywhere else: close. */
    close_vol_popup();
}

static void vol_motion(int xr, int yr)
{
    int lx;
    if (!vol_dragging) return;
    lx = xr - vol_popup_x;
    (void)yr;
    if (vol_from_x(lx) != vol_value)
        vol_set(vol_from_x(lx), False);
}

/* ------------------------------------------------------------------ */
/* Mouse handling                                                      */
/* ------------------------------------------------------------------ */

/* Tell a client its current geometry in root coordinates (ICCCM
 * synthetic ConfigureNotify), so it can place dialogs correctly. */
static void send_configure(Client *c)
{
    XEvent ev;
    memset(&ev, 0, sizeof ev);
    ev.type = ConfigureNotify;
    ev.xconfigure.display = dpy;
    ev.xconfigure.event = c->win;
    ev.xconfigure.window = c->win;
    ev.xconfigure.x = c->x + BORDER_W;
    ev.xconfigure.y = c->y + TITLE_H;
    ev.xconfigure.width = c->w;
    ev.xconfigure.height = c->h;
    ev.xconfigure.border_width = 0;
    ev.xconfigure.above = None;
    ev.xconfigure.override_redirect = False;
    XSendEvent(dpy, c->win, False, StructureNotifyMask, &ev);
}

static void frame_press(Client *c, XButtonEvent *e)
{
    int fw = frame_w(c), fh = frame_h(c);
    focus_client(c);
    draw_panel();
    if (e->button != Button1 || c->fullscreen) return;
    if (e->y < TITLE_H) {
        /* Button cells, right to left: close, maximise, minimise. */
        if (e->x >= fw - 26) { close_client(c); return; }
        if (e->x >= fw - 52) { set_maximized(c, !c->maximized); return; }
        if (e->x >= fw - 78) { iconify(c); draw_panel(); return; }
        if (c->maximized) return;
        drag.mode = 1;                       /* move */
    } else if (e->x >= fw - GRIP && e->y >= fh - GRIP) {
        if (c->maximized) return;
        drag.mode = 2;                       /* resize */
    } else {
        return;
    }
    drag.c = c;
    drag.start_x = e->x_root;
    drag.start_y = e->y_root;
    drag.orig_x = c->x;
    drag.orig_y = c->y;
    drag.orig_w = c->w;
    drag.orig_h = c->h;
}

static void handle_motion(XMotionEvent *e)
{
    Client *c;
    int dx, dy, minw, minh;
    if (menu_win) { menu_motion(e->x_root, e->y_root); return; }
    if (vol_win) { vol_motion(e->x_root, e->y_root); return; }
    if (!drag.c || drag.mode == 0) return;
    c = drag.c;
    if (!client_alive(c)) { drag.c = NULL; drag.mode = 0; return; }
    dx = e->x_root - drag.start_x;
    dy = e->y_root - drag.start_y;
    if (drag.mode == 1) {
        c->x = drag.orig_x + dx;
        c->y = drag.orig_y + dy;
        if (c->y < 0) c->y = 0;
        if (c->y > sh - PANEL_H - TITLE_H) c->y = sh - PANEL_H - TITLE_H;
        if (c->x < -(frame_w(c) - 60)) c->x = -(frame_w(c) - 60);
        if (c->x > sw - 60) c->x = sw - 60;
        /* v2.1f: a dragged window is re-applied through the same
         * geometry path as a resize, so an already over-tall frame
         * is capped back above the panel instead of staying under
         * it. (XMoveWindow moved the frame only.) */
        if (!c->fullscreen && !c->maximized) {
            int max_h = sh - PANEL_H - TITLE_H - BORDER_W;
            if (max_h < 1) max_h = 1;
            if (c->h > max_h) c->h = max_h;
        }
        apply_geometry(c);
    } else if (drag.mode == 2) {
        minw = c->min_w > MIN_W ? c->min_w : MIN_W;
        minh = c->min_h > MIN_H ? c->min_h : MIN_H;
        c->w = drag.orig_w + dx;
        c->h = drag.orig_h + dy;
        if (c->w < minw) c->w = minw;
        if (c->h < minh) c->h = minh;
        /* v2.1f: dragging the grip down must not push the frame
         * under the panel. */
        if (!c->fullscreen && !c->maximized) {
            int max_h = sh - PANEL_H - TITLE_H - BORDER_W;
            if (max_h < 1) max_h = 1;
            if (c->h > max_h) c->h = max_h;
        }
        apply_geometry(c);
    }
}

static void handle_button_press(XButtonEvent *e)
{
    Client *c;
    if (menu_win) {          /* pointer is grabbed to the root window */
        menu_click(e->x_root, e->y_root, (int)e->button);
        return;
    }
    if (vol_win) {           /* same grab setup as the menu */
        vol_click(e->x_root, e->y_root, (int)e->button);
        return;
    }
    if (e->window == panel) {
        panel_click(e->x, (int)e->button);
        return;
    }
    if (e->window == desk_win) {
        if (e->button == Button1) desk_click(e->y, e->time);
        return;
    }
    if (e->window == root) {
        /* Bare desktop: drop the icon selection and the focus. */
        if (desk_selected != -1) {
            desk_selected = -1;
            desk_last_idx = -1;
            draw_desktop();
        }
        focus_client(NULL);
        return;
    }
    c = find_client(e->window);
    if (!c) return;
    if (e->window == c->win) {
        /* Passive grab from manage(): focus, then replay the click
         * so the application still sees it. */
        focus_client(c);
        XAllowEvents(dpy, ReplayPointer, e->time);
        draw_panel();
        return;
    }
    if (e->window == c->frame)
        frame_press(c, e);
}

/* ------------------------------------------------------------------ */
/* Event handlers                                                      */
/* ------------------------------------------------------------------ */

static void handle_map_request(XMapRequestEvent *e)
{
    Client *c = find_client(e->window);
    if (c) {
        if (e->window == c->win) {
            if (c->iconic) deiconify(c);
            else {
                XMapWindow(dpy, c->frame);
                XMapWindow(dpy, c->win);
            }
            draw_panel();
        }
        return;
    }
    manage(e->window);
    draw_panel();
}

static void handle_configure_request(XConfigureRequestEvent *e)
{
    Client *c = find_client(e->window);
    XWindowChanges wc;
    int minw, minh;
    if (c) {
        if (e->window != c->win) return;   /* our own frame: ignore */
        if (!c->maximized && !c->fullscreen) {
            if (e->value_mask & CWX)      c->x = e->x - BORDER_W;
            if (e->value_mask & CWY)      c->y = e->y - TITLE_H;
            if (e->value_mask & CWWidth)  c->w = e->width;
            if (e->value_mask & CWHeight) c->h = e->height;
            minw = c->min_w > MIN_W ? c->min_w : MIN_W;
            minh = c->min_h > MIN_H ? c->min_h : MIN_H;
            if (c->w < minw) c->w = minw;
            if (c->h < minh) c->h = minh;
            /* v2.1f: a client asking for a tall geometry must not
             * end up under the panel (this is how Firefox did it). */
            {
                int max_h = sh - PANEL_H - TITLE_H - BORDER_W;
                if (max_h < 1) max_h = 1;
                if (c->h > max_h) c->h = max_h;
            }
            if (c->y < 0) c->y = 0;
            apply_geometry(c);
            draw_frame(c);
        }
        send_configure(c);
        return;
    }
    wc.x = e->x;
    wc.y = e->y;
    wc.width = e->width;
    wc.height = e->height;
    wc.border_width = e->border_width;
    wc.sibling = e->above;
    wc.stack_mode = e->detail;
    XConfigureWindow(dpy, e->window, e->value_mask, &wc);
}

static void handle_unmap_notify(XUnmapEvent *e)
{
    Client *c;
    TrayIcon *t;
    /* The server reports one unmap twice to us: once with
     * event == window (StructureNotifyMask, which we select on
     * every client/desktop/tray window we track) and once with
     * event == parent (SubstructureNotifyMask on the root/frame/
     * panel). Acting on both copies breaks the reparent guard in
     * manage(): the first copy consumed ignore_unmap and the
     * second still unmanaged the adopted window. Only the
     * window's own copy is authoritative here. */
    if (e->event != e->window) return;
    if (remove_desktop(e->window)) return;   /* desktop layer went away */
    t = find_tray_icon(e->window);
    if (t) {                                 /* icon hid itself */
        if (t->mapped) { t->mapped = False; draw_panel(); }
        return;
    }
    c = find_client(e->window);
    if (!c || e->window != c->win) return;
    if (c->ignore_unmap > 0) {      /* our own reparent in manage() */
        c->ignore_unmap--;
        return;
    }
    if (c->iconic) return;          /* our own iconify() did this */
    if (drag.c == c) { drag.c = NULL; drag.mode = 0; }
    unmanage(c, True);              /* client withdrew its window */
    draw_panel();
}

static void handle_property_notify(XPropertyEvent *e)
{
    Client *c;
    TrayIcon *t = find_tray_icon(e->window);
    XSizeHints hints;
    long supplied = 0;
    if (t) {                       /* tray icon visibility changed */
        if (e->atom == xa_xembed_info) tray_update_info(t);
        return;
    }
    c = find_client(e->window);
    if (!c || e->window != c->win) return;
    if (e->atom == xa_net_wm_name || e->atom == XA_WM_NAME) {
        update_title(c);
        draw_frame(c);
        draw_panel();
    } else if (e->atom == XA_WM_NORMAL_HINTS) {
        if (XGetWMNormalHints(dpy, c->win, &hints, &supplied)
            && (hints.flags & PMinSize)) {
            c->min_w = hints.min_width;
            c->min_h = hints.min_height;
        }
    }
}

static void handle_client_message(XClientMessageEvent *e)
{
    Client *c;
    int i;
    /* System tray docking requests are addressed to the tray owner
     * window (the panel), not to a client. */
    if (e->message_type == xa_net_system_tray_opcode
        && e->window == panel) {
        if (e->data.l[1] == 0)           /* SYSTEM_TRAY_REQUEST_DOCK */
            tray_dock((Window)e->data.l[2]);
        return;
    }
    c = find_client(e->window);
    if (!c || e->window != c->win) {
        if (e->message_type == xa_net_active_window && c) {
            /* a frame window cannot be activated; ignore */
        }
        return;
    }
    if (e->message_type == xa_net_active_window) {
        if (c->iconic) deiconify(c);
        else focus_client(c);
        draw_panel();
    } else if (e->message_type == xa_net_close_window) {
        close_client(c);
    } else if (e->message_type == xa_net_wm_state) {
        long action = e->data.l[0];   /* 0 remove, 1 add, 2 toggle */
        for (i = 1; i <= 2; i++) {
            Atom a = (Atom)e->data.l[i];
            if (a == xa_net_wm_state_fullscreen) {
                Bool on = (action == 1) || (action == 2 && !c->fullscreen);
                set_fullscreen(c, on);
            } else if (a == xa_net_wm_state_max_horz
                       || a == xa_net_wm_state_max_vert) {
                Bool on = (action == 1) || (action == 2 && !c->maximized);
                set_maximized(c, on);
            } else if (a == xa_net_wm_state_skip_taskbar) {
                Bool on = (action == 1)
                          || (action == 2 && !c->skip_taskbar);
                c->skip_taskbar = on;
            }
        }
        draw_panel();
    }
}

static void dispatch(XEvent *ev)
{
    Client *c;
    switch (ev->type) {
    case MapRequest:
        handle_map_request(&ev->xmaprequest);
        break;
    case ConfigureRequest:
        handle_configure_request(&ev->xconfigurerequest);
        break;
    case UnmapNotify:
        handle_unmap_notify(&ev->xunmap);
        break;
    case DestroyNotify:
        c = find_client(ev->xdestroywindow.window);
        if (c && ev->xdestroywindow.window == c->win) {
            if (drag.c == c) { drag.c = NULL; drag.mode = 0; }
            unmanage(c, False);
            draw_panel();
        } else if (remove_desktop(ev->xdestroywindow.window)) {
            /* desktop layer destroyed; nothing to redraw */
        } else if (tray_remove(ev->xdestroywindow.window)) {
            draw_panel();          /* tray slots close up */
        }
        break;
    case MapNotify: {
        TrayIcon *t = find_tray_icon(ev->xmap.window);
        if (t && !t->mapped) {     /* tray icon showed itself */
            t->mapped = True;
            draw_panel();
        }
        break;
    }
    case PropertyNotify:
        handle_property_notify(&ev->xproperty);
        break;
    case ClientMessage:
        handle_client_message(&ev->xclient);
        break;
    case ButtonPress:
        handle_button_press(&ev->xbutton);
        break;
    case ButtonRelease:
        if (vol_dragging) {        /* final, exact volume value */
            vol_set(vol_value, True);
            vol_dragging = False;
        }
        if (drag.c) {
            if (drag.mode) send_configure(drag.c);
            drag.c = NULL;
            drag.mode = 0;
        }
        break;
    case MotionNotify:
        handle_motion(&ev->xmotion);
        break;
    case KeyPress:
        /* v2.1f: Print key takes a screenshot in the Astro session,
         * the same as in the Fluxbox session. */
        if (XLookupKeysym(&ev->xkey, 0) == XK_Print)
            take_screenshot();
        else if (XLookupKeysym(&ev->xkey, 0) == XK_Escape) {
            if (menu_win) close_menu();
            else if (vol_win) close_vol_popup();
        }
        break;
    case Expose:
        if (ev->xexpose.count != 0) break;
        if (ev->xexpose.window == panel) draw_panel();
        else if (desk_win && ev->xexpose.window == desk_win)
            draw_desktop();
        else if (vol_win && ev->xexpose.window == vol_win)
            draw_vol_popup();
        else if (menu_win && ev->xexpose.window == menu_win) draw_menu();
        else if (submenu_win && ev->xexpose.window == submenu_win)
            draw_submenu();
        else {
            c = find_client(ev->xexpose.window);
            if (c && ev->xexpose.window == c->frame) draw_frame(c);
        }
        break;
    default:
        break;
    }
}

/* Adopt root windows that are already viewable but unmanaged.
 * Only viewable windows qualify (see the startup adoption note in
 * main): withdrawn tray/helper windows must stay invisible, and
 * manage() itself refuses override-redirect and _XEMBED_INFO
 * windows. Run at startup and once a second from the event loop
 * tick (v2.1k) so a window whose MapRequest raced WM startup --
 * the automatic USB warning gxmessage was seen created but
 * unmanaged and unmapped in QEMU -- is picked up instead of
 * being lost forever. */
static void adopt_viewable_windows(void)
{
    Window tree_root, tree_parent, *kids = NULL;
    unsigned int nkids = 0, i;
    if (XQueryTree(dpy, root, &tree_root, &tree_parent, &kids, &nkids)) {
        for (i = 0; i < nkids; i++) {
            XWindowAttributes attr;
            if (!find_client(kids[i])
                && XGetWindowAttributes(dpy, kids[i], &attr)
                && attr.map_state == IsViewable
                && !attr.override_redirect)
                manage(kids[i]);
        }
        if (kids) XFree(kids);
    }
}

static void event_loop(void)
{
    while (running) {
        while (running && XPending(dpy) > 0) {
            XEvent ev;
            XNextEvent(dpy, &ev);
            dispatch(&ev);
        }
        if (!running) break;
        {
            int fd = ConnectionNumber(dpy);
            fd_set fds;
            struct timeval tv;
            FD_ZERO(&fds);
            FD_SET(fd, &fds);
            tv.tv_sec = 1;
            tv.tv_usec = 0;
            if (select(fd + 1, &fds, NULL, NULL, &tv) == 0) {
                /* 1 s tick: clock + indicators, plus adoption of
                 * any viewable window we somehow missed. */
                adopt_viewable_windows();
                if (read_wallpaper_pref()) {
                    char wp[512];
                    snprintf(wp, sizeof wp, "%s/%s", WALLPAPER_DIR,
                             current_wallpaper);
                    set_wallpaper(wp);
                }
                refresh_indicators(False);
                draw_panel();
            }
        }
    }
}

/* ------------------------------------------------------------------ */
/* main                                                                */
/* ------------------------------------------------------------------ */

/* Open a UI font. The OS is Japanese-only, so a font without
 * Japanese glyphs is useless even when fontconfig happily returns
 * it: walk the family list until one covers hiragana. On a real
 * 34OS system BIZ UDGothic is installed and matches first. */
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

int main(void)
{
    unsigned long one = 1, zero = 0;
    Atom supported[24];
    int nsup = 0;

    signal(SIGCHLD, SIG_IGN);   /* spawned children reap themselves */
    /* SIGTERM is how gocli ends the session: exit cleanly (0)
     * so .xinitrc does not mistake it for a crash. */
    signal(SIGTERM, on_sigterm);
    init_launchers();  /* hide launchers for uninstalled apps */

    dpy = XOpenDisplay(NULL);
    if (!dpy) {
        fprintf(stderr, "34os-wm: cannot open display\n");
        return 1;
    }
    scr = DefaultScreen(dpy);
    root = RootWindow(dpy, scr);
    sw = DisplayWidth(dpy, scr);
    sh = DisplayHeight(dpy, scr);
    XSetErrorHandler(xerror);

    /* Pointer cursor: without a WM-defined cursor the root window can
     * end up with an invisible pointer (found on the dynabook test:
     * Fluxbox used to provide the arrow for us). */
    cur_arrow = XCreateFontCursor(dpy, XC_left_ptr);
    XDefineCursor(dpy, root, cur_arrow);

    /* Atoms */
    xa_wm_protocols   = XInternAtom(dpy, "WM_PROTOCOLS", False);
    xa_wm_delete      = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    xa_wm_state       = XInternAtom(dpy, "WM_STATE", False);
    xa_wm_transient   = XInternAtom(dpy, "WM_TRANSIENT_FOR", False);
    xa_net_supported  = XInternAtom(dpy, "_NET_SUPPORTED", False);
    xa_net_client_list = XInternAtom(dpy, "_NET_CLIENT_LIST", False);
    xa_net_active_window = XInternAtom(dpy, "_NET_ACTIVE_WINDOW", False);
    xa_net_wm_name    = XInternAtom(dpy, "_NET_WM_NAME", False);
    xa_net_wm_state   = XInternAtom(dpy, "_NET_WM_STATE", False);
    xa_net_wm_state_fullscreen =
        XInternAtom(dpy, "_NET_WM_STATE_FULLSCREEN", False);
    xa_net_wm_state_max_horz =
        XInternAtom(dpy, "_NET_WM_STATE_MAXIMIZED_HORZ", False);
    xa_net_wm_state_max_vert =
        XInternAtom(dpy, "_NET_WM_STATE_MAXIMIZED_VERT", False);
    xa_net_wm_state_skip_taskbar =
        XInternAtom(dpy, "_NET_WM_STATE_SKIP_TASKBAR", False);
    xa_net_wm_state_skip_pager =
        XInternAtom(dpy, "_NET_WM_STATE_SKIP_PAGER", False);
    xa_net_wm_window_type =
        XInternAtom(dpy, "_NET_WM_WINDOW_TYPE", False);
    xa_net_wm_window_type_dialog =
        XInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DIALOG", False);
    xa_net_wm_window_type_desktop =
        XInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DESKTOP", False);
    xa_net_wm_window_type_dock =
        XInternAtom(dpy, "_NET_WM_WINDOW_TYPE_DOCK", False);
    xa_net_close_window = XInternAtom(dpy, "_NET_CLOSE_WINDOW", False);
    xa_net_number_of_desktops =
        XInternAtom(dpy, "_NET_NUMBER_OF_DESKTOPS", False);
    xa_net_current_desktop =
        XInternAtom(dpy, "_NET_CURRENT_DESKTOP", False);
    xa_net_wm_desktop = XInternAtom(dpy, "_NET_WM_DESKTOP", False);
    xa_net_frame_extents = XInternAtom(dpy, "_NET_FRAME_EXTENTS", False);
    xa_net_wm_strut_partial =
        XInternAtom(dpy, "_NET_WM_STRUT_PARTIAL", False);
    xa_xrootpmap_id   = XInternAtom(dpy, "_XROOTPMAP_ID", False);
    {
        char tray_name[64];
        snprintf(tray_name, sizeof tray_name, "_NET_SYSTEM_TRAY_S%d", scr);
        xa_net_system_tray_s0 = XInternAtom(dpy, tray_name, False);
    }
    xa_net_system_tray_opcode =
        XInternAtom(dpy, "_NET_SYSTEM_TRAY_OPCODE", False);
    xa_net_system_tray_orientation =
        XInternAtom(dpy, "_NET_SYSTEM_TRAY_ORIENTATION", False);
    xa_net_system_tray_visual =
        XInternAtom(dpy, "_NET_SYSTEM_TRAY_VISUAL", False);
    xa_manager        = XInternAtom(dpy, "MANAGER", False);
    xa_xembed         = XInternAtom(dpy, "_XEMBED", False);
    xa_xembed_info    = XInternAtom(dpy, "_XEMBED_INFO", False);

    /* Colours */
    px_panel_bg   = color_pixel(COL_PANEL_BG);
    px_panel_line = color_pixel(COL_PANEL_LINE);
    px_title_on   = color_pixel(COL_TITLE_ON);
    px_title_off  = color_pixel(COL_TITLE_OFF);
    px_frame_line = color_pixel(COL_FRAME_LINE);
    px_menu_bg    = color_pixel(COL_MENU_BG);
    px_menu_hover = color_pixel(COL_MENU_HOVER);
    px_task_on    = color_pixel(COL_TASK_ON);
    px_task_off   = color_pixel(COL_TASK_OFF);
    px_desktop    = color_pixel(COL_DESKTOP);
    px_text       = color_pixel(COL_TEXT);
    xft_color(COL_TEXT, &col_text);
    xft_color(COL_TEXT_DIM, &col_dim);

    /* Fonts: BIZ UDGothic first, with coverage-checked fallbacks. */
    font = open_ui_font(11, False);
    font_big = open_ui_font(12, True);
    if (!font_big) font_big = font;
    if (!font) {
        fprintf(stderr, "34os-wm: no usable UI font\n");
        return 1;
    }

    create_panel();
    tray_init();
    read_wallpaper_pref();
    {
        char wp[512];
        snprintf(wp, sizeof wp, "%s/%s", WALLPAPER_DIR,
                 current_wallpaper);
        set_wallpaper(wp);
    }
    create_desktop();

    XSelectInput(dpy, root, SubstructureRedirectMask
                 | SubstructureNotifyMask | ButtonPressMask);

    /* v2.1f: grab Print on the root so the screenshot key reaches
     * the WM in the Astro session. One grab per lock combination,
     * so Caps/Num Lock held down does not swallow the key. */
    {
        static const unsigned int lockmods[] = {
            0, LockMask, Mod2Mask, LockMask | Mod2Mask
        };
        KeyCode print_code = XKeysymToKeycode(dpy, XK_Print);
        if (print_code) {
            size_t k;
            for (k = 0; k < sizeof lockmods / sizeof lockmods[0]; k++)
                XGrabKey(dpy, print_code, lockmods[k], root, True,
                         GrabModeAsync, GrabModeAsync);
        }
    }

    /* Publish the EWMH atoms we honour. */
    supported[nsup++] = xa_net_supported;
    supported[nsup++] = xa_net_client_list;
    supported[nsup++] = xa_net_active_window;
    supported[nsup++] = xa_net_close_window;
    supported[nsup++] = xa_net_number_of_desktops;
    supported[nsup++] = xa_net_current_desktop;
    supported[nsup++] = xa_net_wm_desktop;
    supported[nsup++] = xa_net_frame_extents;
    supported[nsup++] = xa_net_wm_name;
    supported[nsup++] = xa_net_wm_state;
    supported[nsup++] = xa_net_wm_state_fullscreen;
    supported[nsup++] = xa_net_wm_state_max_horz;
    supported[nsup++] = xa_net_wm_state_max_vert;
    supported[nsup++] = xa_net_wm_state_skip_taskbar;
    supported[nsup++] = xa_net_wm_state_skip_pager;
    supported[nsup++] = xa_net_wm_window_type;
    supported[nsup++] = xa_net_wm_window_type_desktop;
    supported[nsup++] = xa_net_wm_strut_partial;
    /* _NET_SUPPORTED itself is published after the adoption scan,
     * just before event_loop() (v2.1k, see below). */
    XChangeProperty(dpy, root, xa_net_number_of_desktops, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)&one, 1);
    XChangeProperty(dpy, root, xa_net_current_desktop, XA_CARDINAL, 32,
                    PropModeReplace, (unsigned char *)&zero, 1);
    update_client_list();

    refresh_indicators(True);
    draw_panel();

    /* Adopt windows that were already mapped. Only viewable
     * windows qualify: the applets in .xinitrc start BEFORE this
     * WM and park their tray icons and helper windows on the root
     * in withdrawn (unmapped) state. Adopting those would frame
     * and forcibly map windows that must stay invisible, which is
     * exactly what turned the volumeicon / cbatticon / pcmanfm
     * helper windows into labelled task buttons on real hardware.
     * A withdrawn window that wants to appear later sends a
     * MapRequest and is managed at that point. */
    adopt_viewable_windows();
    draw_panel();

    /* v2.1k: publish _NET_SUPPORTED only now, after the adoption
     * scan, right before the event loop. notice-watch waits for
     * this property before showing the live-USB warning; when it
     * was published before the scan, the warning gxmessage could
     * map into the startup gap and end up created but unmanaged
     * and unmapped (QEMU, v2.1i/v2.1j). Publishing here means
     * "the WM is actually managing windows now". */
    XChangeProperty(dpy, root, xa_net_supported, XA_ATOM, 32,
                    PropModeReplace, (unsigned char *)supported, nsup);
    XFlush(dpy);

    event_loop();

    /* Clean exit (CLIに戻る): hand every window back to the root. */
    if (vol_win) close_vol_popup();
    if (menu_win) close_menu();
    while (clients)
        unmanage(clients, True);
    XCloseDisplay(dpy);
    return 0;
}
