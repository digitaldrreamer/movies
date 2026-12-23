#ifndef NOCTURNE_MEDIA_H
#define NOCTURNE_MEDIA_H
typedef struct NCPlayer NCPlayer;
typedef void (*NCRedraw)(void *);
typedef void *(*NCGLResolver)(void *, const char *);
NCPlayer *nc_player_create(const char *library_path);
void nc_player_destroy(NCPlayer *player);
int nc_player_attach_gl(NCPlayer *player, NCGLResolver resolver, void *context);
void nc_player_set_redraw(NCPlayer *player, NCRedraw callback, void *context);
void nc_player_draw(NCPlayer *player, int width, int height);
void nc_player_draw_fbo(NCPlayer *player, int fbo, int width, int height);
void nc_player_detach_gl(NCPlayer *player);
int nc_player_command(NCPlayer *player, const char * const *args);
int nc_player_set_double(NCPlayer *player, const char *name, double value);
int nc_player_set_flag(NCPlayer *player, const char *name, int value);
double nc_player_get_double(NCPlayer *player, const char *name);
int nc_player_get_flag(NCPlayer *player, const char *name);
char *nc_player_copy_string(NCPlayer *player, const char *name);
void nc_player_free_string(NCPlayer *player, char *value);
#endif
