/* 34os-typewriter: simple text editor for 34OS.
 * GTK3 so fcitx5+mozc Japanese input works through the GTK IM
 * module (GTK_IM_MODULE=fcitx is set in .xinitrc). Plain text
 * only: open, save, character count. 34 charcoal / 34 gold,
 * BIZ UDGothic, square corners, no decoration. */
#include <gtk/gtk.h>
#include <string.h>

static GtkWidget *window;
static GtkWidget *textview;
static GtkWidget *status;
static char *current_path = NULL;
static gboolean modified = FALSE;

static void update_status(void)
{
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    gint chars = gtk_text_buffer_get_char_count(buf);
    gint lines = gtk_text_buffer_get_line_count(buf);
    char *msg = g_strdup_printf("%s%s  %d文字  %d行",
                                current_path ? current_path : "無題",
                                modified ? " *" : "", chars, lines);
    gtk_label_set_text(GTK_LABEL(status), msg);
    g_free(msg);
    char *title = g_strdup_printf("タイプライター - %s%s",
                                  current_path ? current_path : "無題",
                                  modified ? " *" : "");
    gtk_window_set_title(GTK_WINDOW(window), title);
    g_free(title);
}

static void on_changed(GtkTextBuffer *buf, gpointer data)
{
    (void)buf; (void)data;
    modified = TRUE;
    update_status();
}

static gboolean save_to(const char *path)
{
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    GtkTextIter start, end;
    gtk_text_buffer_get_bounds(buf, &start, &end);
    char *text = gtk_text_buffer_get_text(buf, &start, &end, FALSE);
    GError *err = NULL;
    gboolean ok = g_file_set_contents(path, text, -1, &err);
    if (!ok) {
        GtkWidget *d = gtk_message_dialog_new(
            GTK_WINDOW(window), GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR,
            GTK_BUTTONS_OK, "保存できませんでした: %s",
            err ? err->message : "不明なエラー");
        gtk_dialog_run(GTK_DIALOG(d));
        gtk_widget_destroy(d);
        if (err) g_error_free(err);
    } else {
        g_free(current_path);
        current_path = g_strdup(path);
        modified = FALSE;
        update_status();
    }
    g_free(text);
    return ok;
}

static void on_save(GtkWidget *w, gpointer data)
{
    (void)w; (void)data;
    if (current_path) {
        save_to(current_path);
        return;
    }
    GtkWidget *d = gtk_file_chooser_dialog_new(
        "保存", GTK_WINDOW(window), GTK_FILE_CHOOSER_ACTION_SAVE,
        "キャンセル", GTK_RESPONSE_CANCEL,
        "保存", GTK_RESPONSE_ACCEPT, NULL);
    gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(d), TRUE);
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(d), "無題.txt");
    if (gtk_dialog_run(GTK_DIALOG(d)) == GTK_RESPONSE_ACCEPT) {
        char *path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(d));
        save_to(path);
        g_free(path);
    }
    gtk_widget_destroy(d);
}

static gboolean confirm_discard(void)
{
    if (!modified)
        return TRUE;
    GtkWidget *d = gtk_message_dialog_new(
        GTK_WINDOW(window), GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION,
        GTK_BUTTONS_NONE, "保存していない変更があります。破棄しますか？");
    gtk_dialog_add_buttons(GTK_DIALOG(d), "キャンセル", GTK_RESPONSE_CANCEL,
                           "破棄する", GTK_RESPONSE_OK, NULL);
    gint r = gtk_dialog_run(GTK_DIALOG(d));
    gtk_widget_destroy(d);
    return r == GTK_RESPONSE_OK;
}

static void load_file(const char *path)
{
    char *text = NULL;
    gsize len = 0;
    GError *err = NULL;
    if (!g_file_get_contents(path, &text, &len, &err)) {
        GtkWidget *d = gtk_message_dialog_new(
            GTK_WINDOW(window), GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR,
            GTK_BUTTONS_OK, "開けませんでした: %s",
            err ? err->message : "不明なエラー");
        gtk_dialog_run(GTK_DIALOG(d));
        gtk_widget_destroy(d);
        if (err) g_error_free(err);
        return;
    }
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    g_signal_handlers_block_by_func(buf, on_changed, NULL);
    gtk_text_buffer_set_text(buf, text, (gint)len);
    g_signal_handlers_unblock_by_func(buf, on_changed, NULL);
    g_free(text);
    g_free(current_path);
    current_path = g_strdup(path);
    modified = FALSE;
    update_status();
}

static void on_open(GtkWidget *w, gpointer data)
{
    (void)w; (void)data;
    if (!confirm_discard())
        return;
    GtkWidget *d = gtk_file_chooser_dialog_new(
        "開く", GTK_WINDOW(window), GTK_FILE_CHOOSER_ACTION_OPEN,
        "キャンセル", GTK_RESPONSE_CANCEL,
        "開く", GTK_RESPONSE_ACCEPT, NULL);
    if (gtk_dialog_run(GTK_DIALOG(d)) == GTK_RESPONSE_ACCEPT) {
        char *path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(d));
        load_file(path);
        g_free(path);
    }
    gtk_widget_destroy(d);
}

static void on_new(GtkWidget *w, gpointer data)
{
    (void)w; (void)data;
    if (!confirm_discard())
        return;
    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    g_signal_handlers_block_by_func(buf, on_changed, NULL);
    gtk_text_buffer_set_text(buf, "", 0);
    g_signal_handlers_unblock_by_func(buf, on_changed, NULL);
    g_free(current_path);
    current_path = NULL;
    modified = FALSE;
    update_status();
}

static gboolean on_delete(GtkWidget *w, GdkEvent *ev, gpointer data)
{
    (void)w; (void)ev; (void)data;
    return !confirm_discard();
}

static gboolean on_key(GtkWidget *w, GdkEventKey *ev, gpointer data)
{
    (void)w; (void)data;
    if (ev->state & GDK_CONTROL_MASK) {
        switch (gdk_keyval_to_lower(ev->keyval)) {
        case 's': on_save(NULL, NULL); return TRUE;
        case 'o': on_open(NULL, NULL); return TRUE;
        case 'n': on_new(NULL, NULL); return TRUE;
        case 'q':
            if (confirm_discard())
                gtk_main_quit();
            return TRUE;
        }
    }
    return FALSE;
}

int main(int argc, char **argv)
{
    gtk_init(&argc, &argv);

    GtkCssProvider *css = gtk_css_provider_new();
    gtk_css_provider_load_from_data(css,
        "* { background-image: none; }"
        "window { background-color: #343434; color: #ffffff; }"
        "button { background-color: #343434; color: #ffffff;"
        "  border: 1px solid #d9a834; border-radius: 0; box-shadow: none;"
        "  padding: 4px 14px; font-family: 'BIZ UDGothic'; }"
        "button label { color: #ffffff; }"
        "button:hover { background-color: #d9a834; color: #343434; }"
        "button:hover label { color: #343434; }"
        "textview { background-color: #ffffff; color: #1a1a1a;"
        "  font-family: 'BIZ UDGothic'; font-size: 14pt; }"
        "textview text { background-color: #ffffff; color: #1a1a1a; }"
        "label { color: #ffffff; font-family: 'BIZ UDGothic'; }",
        -1, NULL);
    gtk_style_context_add_provider_for_screen(
        gdk_screen_get_default(), GTK_STYLE_PROVIDER(css),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);

    window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_default_size(GTK_WINDOW(window), 820, 600);
    g_signal_connect(window, "delete-event", G_CALLBACK(on_delete), NULL);
    g_signal_connect(window, "destroy", G_CALLBACK(gtk_main_quit), NULL);
    g_signal_connect(window, "key-press-event", G_CALLBACK(on_key), NULL);

    GtkWidget *vbox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_container_add(GTK_CONTAINER(window), vbox);

    GtkWidget *toolbar = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    gtk_container_set_border_width(GTK_CONTAINER(toolbar), 6);
    const struct { const char *label; GCallback cb; } buttons[] = {
        { "新規", G_CALLBACK(on_new) },
        { "開く", G_CALLBACK(on_open) },
        { "保存", G_CALLBACK(on_save) },
    };
    for (size_t i = 0; i < G_N_ELEMENTS(buttons); i++) {
        GtkWidget *b = gtk_button_new_with_label(buttons[i].label);
        g_signal_connect(b, "clicked", buttons[i].cb, NULL);
        gtk_box_pack_start(GTK_BOX(toolbar), b, FALSE, FALSE, 0);
    }
    gtk_box_pack_start(GTK_BOX(vbox), toolbar, FALSE, FALSE, 0);

    GtkWidget *scroll = gtk_scrolled_window_new(NULL, NULL);
    gtk_scrolled_window_set_policy(GTK_SCROLLED_WINDOW(scroll),
                                   GTK_POLICY_AUTOMATIC,
                                   GTK_POLICY_AUTOMATIC);
    textview = gtk_text_view_new();
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(textview), GTK_WRAP_WORD_CHAR);
    gtk_text_view_set_left_margin(GTK_TEXT_VIEW(textview), 12);
    gtk_text_view_set_right_margin(GTK_TEXT_VIEW(textview), 12);
    gtk_text_view_set_top_margin(GTK_TEXT_VIEW(textview), 10);
    gtk_container_add(GTK_CONTAINER(scroll), textview);
    gtk_box_pack_start(GTK_BOX(vbox), scroll, TRUE, TRUE, 0);

    status = gtk_label_new("");
    gtk_widget_set_halign(status, GTK_ALIGN_START);
    gtk_widget_set_margin_start(status, 8);
    gtk_widget_set_margin_top(status, 4);
    gtk_widget_set_margin_bottom(status, 4);
    gtk_box_pack_start(GTK_BOX(vbox), status, FALSE, FALSE, 0);

    GtkTextBuffer *buf = gtk_text_view_get_buffer(GTK_TEXT_VIEW(textview));
    g_signal_connect(buf, "changed", G_CALLBACK(on_changed), NULL);

    if (argc > 1)
        load_file(argv[1]);
    update_status();
    gtk_widget_show_all(window);
    gtk_widget_grab_focus(textview);
    gtk_main();
    return 0;
}
