#include <stdio.h>
#include "../jg_static.h"
/*
 * Linux (from game/):
 *   gcc -o game game.c \
 *     -L/home/kyjor/Documents/Projects/Julia/JGStatic/lib_desktop \
 *     -Wl,-rpath,/home/kyjor/Documents/Projects/Julia/JGStatic/lib_desktop \
 *     -ljg_static -lSDL2_ttf -lSDL2_image -lSDL2_mixer -lSDL2 \
 *     -rdynamic
 *
 * macOS (from game/):
 *   gcc -o game game.c \
 *     -L/Users/kyleconel/Documents/Projects/JGStatic/lib_desktop \
 *     -Wl,-rpath,/Users/kyleconel/Documents/Projects/JGStatic/lib_desktop \
 *     -L/opt/homebrew/lib \
 *     -Wl,-rpath,/opt/homebrew/lib \
 *     -ljg_static -lSDL2_ttf -lSDL2_image -lSDL2_mixer -lSDL2 \
 *     -framework Cocoa \
 *     -rdynamic
 *
 * Windows (MSYS2 UCRT64, from game/). gcc is not on the default PowerShell PATH.
 * No rpath: run the exe from a shell where C:\msys64\ucrt64\bin is on PATH so SDL2*.dll load.
 *   $env:Path = "C:\msys64\ucrt64\bin;" + $env:Path
 *   gcc -o game.exe game.c -L../lib_desktop -ljg_static -lSDL2_ttf -lSDL2_image -lSDL2_mixer -lSDL2
 */
#ifndef JG_NO_MAIN
int main(void) {
    game_loop();

    return 0;
}
#endif

void game_configure() {
    window_set_title((const uint8_t *)"JGStatic");
}

void game_load() {
    printf("load func\n");
}

static int key_left;
static int key_right;
static int key_up;
static int key_down;
static double gravity = 9.81;
static double jump_force = 5.5;
static int jump_cooldown = 0;
static int jump_was_down = 0;

void game_update(double dt) {
    (void)dt;
    double vx = 0.0;
    double speed = 6.5;
    if (keyboard_is_down(JG_KEY_LEFT) || key_left) vx -= speed;
    if (keyboard_is_down(JG_KEY_RIGHT) || key_right) vx += speed;
    set_entity_velocity_x(2, vx);
    if ((keyboard_is_down(JG_KEY_UP) || key_up) && !jump_was_down && entity_on_ground(2))
        set_entity_velocity_y(2, -jump_force);
    jump_was_down = keyboard_is_down(JG_KEY_UP) || key_up;
    camera_follow(2, -10.0, -8.0);
}

void game_late_update(void) {
}

void game_key_pressed(int key) {
    if (key == JG_KEY_LEFT) key_left = 1;
    else if (key == JG_KEY_RIGHT) key_right = 1;
    else if (key == JG_KEY_UP) key_up = 1;
    else if (key == JG_KEY_DOWN) key_down = 1;
}

void game_draw() {

}

void game_key_released(int key) {
    if (key == JG_KEY_LEFT) key_left = 0;
    else if (key == JG_KEY_RIGHT) key_right = 0;
    else if (key == JG_KEY_UP) key_up = 0;
    else if (key == JG_KEY_DOWN) key_down = 0;
}


void game_shutdown() {
    printf("shutdown func\n");
}
