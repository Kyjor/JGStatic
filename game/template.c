#include <stdio.h>
#include "../jg_static.h"

/*
 * 2D game template. From game/:
 *   gcc -o template template.c \
 *     -L../lib_desktop -Wl,-rpath,../lib_desktop \
 *     -L/opt/homebrew/lib -Wl,-rpath,/opt/homebrew/lib \
 *     -ljg_static -lSDL2_ttf -lSDL2_image -lSDL2_mixer -lSDL2 \
 *     -framework Cocoa -rdynamic
 */

static int image_id = -1;
static int font_id = -1;
static int jump_id = -1;
static double player_x = 80.0;
static double player_y = 220.0;
static int score = 0;

void game_configure(void) {
    window_set_mode(800, 480);
    window_set_title((const uint8_t *)"JGStatic template");
}

void game_load(void) {
    image_id = graphics_new_image((const uint8_t *)"assets/images/tile_0001.png");
    font_id = graphics_new_font((const uint8_t *)"assets/fonts/FiraCode-Regular.ttf", 20);
    if (font_id >= 0) graphics_set_font(font_id);
    jump_id = audio_new_source((const uint8_t *)"assets/sounds/Jump.wav", JG_AUDIO_SOUND);
}

void game_update(double dt) {
    double speed = 180.0;
    if (keyboard_is_down(JG_KEY_LEFT) || keyboard_is_down('a')) player_x -= speed * dt;
    if (keyboard_is_down(JG_KEY_RIGHT) || keyboard_is_down('d')) player_x += speed * dt;
    if (keyboard_is_down(JG_KEY_UP) || keyboard_is_down('w')) player_y -= speed * dt;
    if (keyboard_is_down(JG_KEY_DOWN) || keyboard_is_down('s')) player_y += speed * dt;
    player_x = math_clamp(player_x, 0.0, (double)graphics_get_width() - 32.0);
    player_y = math_clamp(player_y, 0.0, (double)graphics_get_height() - 32.0);
    if (keyboard_is_down(JG_KEY_ESCAPE)) game_quit();
}

void game_late_update(void) {}

void game_key_pressed(int key) {
    if (key == JG_KEY_SPACE && jump_id >= 0) {
        audio_play(jump_id);
        score += 1;
    }
}

void game_key_released(int key) {
    (void)key;
}

void game_mouse_pressed(int button, int x, int y) {
    if (button == JG_MOUSE_LEFT) {
        player_x = (double)x;
        player_y = (double)y;
    }
}

void game_draw(void) {
    graphics_clear(24, 28, 40, 255);
    graphics_set_color(80, 180, 255, 255);
    graphics_rectangle(JG_DRAW_FILL, (int)player_x, (int)player_y, 32, 32);
    graphics_set_color(255, 220, 80, 255);
    graphics_circle(JG_DRAW_LINE, mouse_get_x(), mouse_get_y(), 12);
    if (image_id >= 0) graphics_draw_image(image_id, 16, 16);
    graphics_set_color(255, 255, 255, 255);
    graphics_print((const uint8_t *)"WASD move, click place, space score, esc quit", 16, 440);
}

void game_shutdown(void) {
    printf("score %d\n", score);
}

#ifndef JG_NO_MAIN
int main(void) {
    game_loop();
    return 0;
}
#endif
