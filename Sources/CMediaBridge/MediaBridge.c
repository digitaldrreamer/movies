#include "NocturneMedia.h"
#include <dlfcn.h>
#include <stdlib.h>

typedef struct { int type; void *data; } RenderParam;
typedef struct { NCGLResolver get_proc_address; void *get_proc_address_ctx; } GLInit;
typedef struct { int fbo, w, h, internal_format; } GLFBO;

struct NCPlayer {
    void *library, *handle, *render;
    void *(*create)(void);
    int (*set_option_string)(void *, const char *, const char *);
    int (*initialize)(void *);
    void (*terminate_destroy)(void *);
    int (*command)(void *, const char * const *);
    int (*set_property)(void *, const char *, int, void *);
    int (*get_property)(void *, const char *, int, void *);
    char *(*get_property_string)(void *, const char *);
    void (*free_value)(void *);
    int (*render_create)(void **, void *, RenderParam *);
    void (*render_free)(void *);
    int (*render_frame)(void *, RenderParam *);
    void (*render_set_update_callback)(void *, NCRedraw, void *);
};

NCPlayer *nc_player_create(const char *path) {
    void *library = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!library) return NULL;
    NCPlayer *p = calloc(1, sizeof(NCPlayer));
    if (!p) { dlclose(library); return NULL; }
    p->library = library;
#define LOAD(field, name) do { *(void **)(&p->field) = dlsym(library, name); if (!p->field) goto fail; } while (0)
    LOAD(create, "mpv_create");
    LOAD(set_option_string, "mpv_set_option_string");
    LOAD(initialize, "mpv_initialize");
    LOAD(terminate_destroy, "mpv_terminate_destroy");
    LOAD(command, "mpv_command");
    LOAD(set_property, "mpv_set_property");
    LOAD(get_property, "mpv_get_property");
    LOAD(get_property_string, "mpv_get_property_string");
    LOAD(free_value, "mpv_free");
    LOAD(render_create, "mpv_render_context_create");
    LOAD(render_free, "mpv_render_context_free");
    LOAD(render_frame, "mpv_render_context_render");
    LOAD(render_set_update_callback, "mpv_render_context_set_update_callback");
#undef LOAD
    p->handle = p->create();
    if (!p->handle) goto fail;
    p->set_option_string(p->handle, "config", "no");
    p->set_option_string(p->handle, "vo", "libmpv");
    p->set_option_string(p->handle, "hwdec", "auto-safe");
    p->set_option_string(p->handle, "terminal", "no");
    p->set_option_string(p->handle, "input-default-bindings", "no");
    p->set_option_string(p->handle, "input-vo-keyboard", "no");
    p->set_option_string(p->handle, "keep-open", "yes");
    p->set_option_string(p->handle, "idle", "yes");
    p->set_option_string(p->handle, "osc", "no");
    if (p->initialize(p->handle) < 0) goto fail;
    return p;
fail:
    if (p->handle && p->terminate_destroy) p->terminate_destroy(p->handle);
    dlclose(library); free(p); return NULL;
}
void nc_player_detach_gl(NCPlayer *p) {
    if (p && p->render) { p->render_set_update_callback(p->render, NULL, NULL); p->render_free(p->render); p->render = NULL; }
}
void nc_player_destroy(NCPlayer *p) {
    if (!p) return;
    nc_player_detach_gl(p);
    if (p->handle) p->terminate_destroy(p->handle);
    dlclose(p->library); free(p);
}
int nc_player_attach_gl(NCPlayer *p, NCGLResolver resolver, void *context) {
    if (!p || p->render) return p && p->render ? 0 : -1;
    GLInit init = { resolver, context };
    RenderParam params[] = {{1, "opengl"}, {2, &init}, {0, NULL}};
    return p->render_create(&p->render, p->handle, params);
}
void nc_player_set_redraw(NCPlayer *p, NCRedraw callback, void *context) {
    if (p && p->render) p->render_set_update_callback(p->render, callback, context);
}
void nc_player_draw(NCPlayer *p, int width, int height) {
    nc_player_draw_fbo(p, 0, width, height);
}
void nc_player_draw_fbo(NCPlayer *p, int target, int width, int height) {
    if (!p || !p->render || width < 1 || height < 1) return;
    GLFBO fbo = {target, width, height, 0};
    int flip = 1;
    RenderParam params[] = {{3, &fbo}, {4, &flip}, {0, NULL}};
    p->render_frame(p->render, params);
}
int nc_player_command(NCPlayer *p, const char * const *args) { return p ? p->command(p->handle, args) : -1; }
int nc_player_set_double(NCPlayer *p, const char *name, double value) { return p ? p->set_property(p->handle, name, 5, &value) : -1; }
int nc_player_set_flag(NCPlayer *p, const char *name, int value) { return p ? p->set_property(p->handle, name, 3, &value) : -1; }
double nc_player_get_double(NCPlayer *p, const char *name) {
    double value = 0;
    if (p) p->get_property(p->handle, name, 5, &value);
    return value;
}
int nc_player_get_flag(NCPlayer *p, const char *name) {
    int value = 0;
    if (p) p->get_property(p->handle, name, 3, &value);
    return value;
}
char *nc_player_copy_string(NCPlayer *p, const char *name) { return p ? p->get_property_string(p->handle, name) : NULL; }
void nc_player_free_string(NCPlayer *p, char *value) { if (p && value) p->free_value(value); }
