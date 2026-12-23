#define GL_SILENCE_DEPRECATION
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>
#include "../Sources/CMediaBridge/include/NocturneMedia.h"

static void *gl_library;
static void *resolve(void *context, const char *name) { return dlsym(gl_library, name); }
int main(int argc, char **argv) {
    if (argc != 4) { fprintf(stderr, "Usage: check-native-player libmpv video output.ppm\n"); return 2; }
    CGLPixelFormatAttribute attributes[] = { kCGLPFAOpenGLProfile, (CGLPixelFormatAttribute) kCGLOGLPVersion_3_2_Core, kCGLPFAAccelerated, 0 };
    CGLPixelFormatObj format; GLint count; CGLContextObj context;
    if (CGLChoosePixelFormat(attributes, &format, &count) || CGLCreateContext(format, NULL, &context)) return 3;
    CGLDestroyPixelFormat(format); CGLSetCurrentContext(context);
    GLuint texture, fbo;
    glGenTextures(1, &texture); glBindTexture(GL_TEXTURE_2D, texture);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 640, 360, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glGenFramebuffers(1, &fbo); glBindFramebuffer(GL_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) return 4;
    gl_library = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_LAZY);
    NCPlayer *player = nc_player_create(argv[1]);
    if (!player || nc_player_attach_gl(player, resolve, NULL) < 0) { fprintf(stderr, "Native render initialization failed\n"); return 5; }
    const char *mute[] = {"set", "mute", "yes", NULL}; nc_player_command(player, mute);
    const char *auth = getenv("NOCTURNE_TEST_HTTP_AUTH");
    if (auth) {
        char *header = malloc(strlen(auth) + 32); sprintf(header, "Authorization: %s", auth);
        const char *set_headers[] = {"set", "http-header-fields", header, NULL};
        nc_player_command(player, set_headers); free(header);
    }
    const char *load[] = {"loadfile", argv[2], "replace", NULL}; nc_player_command(player, load);
    for (int i = 0; i < 200 && nc_player_get_double(player, "time-pos") < 1; i++) {
        nc_player_draw_fbo(player, fbo, 640, 360); glFinish(); usleep(20000);
    }
    double duration = nc_player_get_double(player, "duration"), position = nc_player_get_double(player, "time-pos");
    if (duration < 59 || position < 0.5) { fprintf(stderr, "Decode failed: duration=%f position=%f\n", duration, position); return 6; }
    nc_player_set_flag(player, "pause", 1);
    const char *seek[] = {"seek", "30", "absolute+exact", NULL}; nc_player_command(player, seek);
    for (int i = 0; i < 100; i++) { nc_player_draw_fbo(player, fbo, 640, 360); glFinish(); usleep(10000); }
    double seeked = nc_player_get_double(player, "time-pos");
    if (seeked < 29 || seeked > 31) { fprintf(stderr, "Seek failed: %f\n", seeked); return 7; }
    unsigned char *pixels = malloc(640 * 360 * 3);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo); glReadPixels(0, 0, 640, 360, GL_RGB, GL_UNSIGNED_BYTE, pixels);
    long varied = 0;
    for (int i = 0; i < 640 * 360; i++) if (pixels[i*3] != pixels[i*3+1] || pixels[i*3+1] != pixels[i*3+2]) varied++;
    if (varied < 10000) { fprintf(stderr, "Rendered frame lacks expected color data\n"); return 8; }
    FILE *file = fopen(argv[3], "wb"); fprintf(file, "P6\n640 360\n255\n");
    for (int row = 359; row >= 0; row--) fwrite(pixels + row*640*3, 1, 640*3, file);
    fclose(file); free(pixels);
    nc_player_detach_gl(player); nc_player_destroy(player);
    glDeleteFramebuffers(1, &fbo); glDeleteTextures(1, &texture); CGLDestroyContext(context);
    printf("PASS native mpv: decode %.0fs video, advance to %.2fs, pause, seek to %.2fs, render %ld colored pixels\n", duration, position, seeked, varied);
    return 0;
}
