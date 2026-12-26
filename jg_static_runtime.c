#include <stdint.h>

/* Julia Union{T,Nothing} stores a non-zero sentinel for nothing (not address 0).
   Capture once from Julia via static_set_julia_nothing. */
static void *jg_julia_nothing = 0;
/* Type tag of boxed Ptr{Nothing}. Union{Mutable,Ptr{Nothing}}(C_NULL) boxes a
   fresh object each time (not a singleton), so compare typeof instead. */
static void *jg_ptr_nothing_type = 0;

#include <SDL.h>
#include <SDL_ttf.h>

/* Optional game callbacks. A game that defines one of these replaces the default. */
__attribute__((weak)) void game_configure(void) {}
__attribute__((weak)) void game_mouse_pressed(int button, int x, int y) { (void)button; (void)x; (void)y; }
__attribute__((weak)) void game_mouse_released(int button, int x, int y) { (void)button; (void)x; (void)y; }
__attribute__((weak)) void game_mouse_moved(int x, int y) { (void)x; (void)y; }
__attribute__((weak)) void game_wheel_moved(int x, int y) { (void)x; (void)y; }
__attribute__((weak)) void game_collision_begin(int a, int b) { (void)a; (void)b; }
__attribute__((weak)) void game_collision_end(int a, int b) { (void)a; (void)b; }
__attribute__((weak)) void game_resized(int width, int height) { (void)width; (void)height; }
__attribute__((weak)) void game_focus(int focused) { (void)focused; }

void *jg_ttf_render(void *font, const char *text, uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    SDL_Color color;
    color.r = r;
    color.g = g;
    color.b = b;
    color.a = a;
    if (font == 0 || text == 0) return 0;
    return TTF_RenderUTF8_Blended((TTF_Font *)font, text, color);
}

int jg_ttf_size(void *font, const char *text, int *w, int *h) {
    if (font == 0 || text == 0) return -1;
    return TTF_SizeUTF8((TTF_Font *)font, text, w, h);
}
