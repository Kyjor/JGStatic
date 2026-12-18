#include <stdio.h>
#include "../jg_static.h"
/*
 * Linux (from game/):
 *   gcc -o game game.c \
 *     -L/home/kyjor/Documents/Projects/Julia/JGStatic/lib_desktop \
 *     -Wl,-rpath,/home/kyjor/Documents/Projects/Julia/JGStatic/lib_desktop \
 *     -ljg_static -lSDL2_image -lSDL2_mixer -lSDL2 \
 *     -rdynamic
 *
 * macOS (from game/):
 *   gcc -o game game.c \
 *     -L/Users/kyleconel/Documents/Projects/JGStatic/lib_desktop \
 *     -Wl,-rpath,/Users/kyleconel/Documents/Projects/JGStatic/lib_desktop \
 *     -L/opt/homebrew/lib \
 *     -Wl,-rpath,/opt/homebrew/lib \
 *     -ljg_static -lSDL2_image -lSDL2_mixer -lSDL2 \
 *     -framework Cocoa \
 *     -rdynamic
 *
 * Windows (MSYS2 UCRT64, from game/). gcc is not on the default PowerShell PATH.
 * No rpath: run the exe from a shell where C:\msys64\ucrt64\bin is on PATH so SDL2*.dll load.
 *   $env:Path = "C:\msys64\ucrt64\bin;" + $env:Path
 *   gcc -o game.exe game.c -L../lib_desktop -ljg_static -lSDL2_image -lSDL2_mixer -lSDL2
 */
#ifndef JG_NO_MAIN
int main(void) {
    game_loop();

    return 0;
}
#endif

void game_configure() {
    printf("configure func\n");
}

static void load_model_index(int index);

void game_load() {
    printf("load func\n");
    wire_model_ensure_default();
    load_model_index(0);
}

static int key_left;
static int key_right;
static int key_up;
static int key_down;
static int key_zoom_in;
static int key_zoom_out;
static int key_prev_model;
static int key_next_model;
static double yaw = 0.0;
static double pitch = 0.0;
static double view_distance = 4.0;
static double view_scale = 40.0;
static int pending_model_step = 0;
static int active_model = 0;
static double total_dt = 0.0;
static long frame_count = 0;
static const int model_count = 3;
static const char *model_names[] = {
    "cube",
    "teapot",
    "cat",
};
static const char *model_files[] = {
    "cube.obj",
    "teapot.obj",
    "cat.obj",
};

static int try_load_model(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    fclose(f);
    return wire_model_load_obj((const uint8_t *)path) != 0;
}

static int load_model_path(const char *file) {
    char path[256];
    snprintf(path, sizeof(path), "../models/%s", file);
    if (try_load_model(path)) return 1;
    snprintf(path, sizeof(path), "models/%s", file);
    return try_load_model(path);
}

static void load_model_index(int index) {
    if (index < 0) index = model_count - 1;
    if (index >= model_count) index = 0;
    active_model = index;
    if (load_model_path(model_files[active_model])) {
        printf("model loaded: %s\n", model_names[active_model]);
    } else {
        printf("model load failed for %s, using fallback\n", model_names[active_model]);
    }
}

void game_update(double dt) {
    if (dt > 0.0) {
        total_dt += dt;
        frame_count += 1;
    }
    if (key_left) yaw -= dt * 1.8;
    if (key_right) yaw += dt * 1.8;
    if (key_up) pitch += dt * 1.3;
    if (key_down) pitch -= dt * 1.3;
    if (key_zoom_in) view_distance -= dt * 2.5;
    if (key_zoom_out) view_distance += dt * 2.5;

    if (pitch > 1.2) pitch = 1.2;
    if (pitch < -1.2) pitch = -1.2;
    if (view_distance < 0.5) view_distance = 0.5;
    if (view_distance > 40.0) view_distance = 40.0;

    if (key_prev_model && !pending_model_step) {
        pending_model_step = -1;
    } else if (key_next_model && !pending_model_step) {
        pending_model_step = 1;
    }
    if (pending_model_step != 0) {
        load_model_index(active_model + pending_model_step);
        pending_model_step = 0;
    }
}

void game_late_update(void) {
}

void game_key_pressed(int key) {
    if (key == 1073741904 || key == 'a') key_left = 1;
    else if (key == 1073741903 || key == 'd') key_right = 1;
    else if (key == 1073741906 || key == 'w') key_up = 1;
    else if (key == 1073741905 || key == 's') key_down = 1;
    else if (key == 'z') key_zoom_in = 1;
    else if (key == 'x') key_zoom_out = 1;
    else if (key == 'q') key_prev_model = 1;
    else if (key == 'e') key_next_model = 1;
}

void game_draw() {
    wire_model_ensure_default();
    if (wire_model_vertex_count() <= 0 || wire_model_edge_count() <= 0) return;

    /*
    int ax =  7, ay =  3;
    int bx = 12, by = 37;
    int cx = 62, cy = 53;

    line(ax, ay, bx, by, 255, 128,  64, 255);
    line(cx, cy, bx, by,   0, 255,   0, 255);
    line(cx, cy, ax, ay,   0, 200, 255, 255);
    line(ax, ay, cx, cy,   0,   0, 255, 255);

    put_pixel(ax, ay, 255, 255, 255, 255);
    put_pixel(bx, by, 255, 255, 255, 255);
    put_pixel(cx, cy, 255, 255, 255, 255);
    */

    triangle(  7, 45, 35, 100, 45,  60, 255, 0, 0, 255);
    triangle(120, 35, 90,   5, 45, 110, 255, 255, 255, 255);
    triangle(115, 83, 80,  90, 85, 120, 0, 255, 0, 255);
    //wire_model_draw(yaw, pitch, view_distance, view_scale);
}

void game_key_released(int key) {
    if (key == 1073741904 || key == 'a') key_left = 0;
    else if (key == 1073741903 || key == 'd') key_right = 0;
    else if (key == 1073741906 || key == 'w') key_up = 0;
    else if (key == 1073741905 || key == 's') key_down = 0;
    else if (key == 'z') key_zoom_in = 0;
    else if (key == 'x') key_zoom_out = 0;
    else if (key == 'q') key_prev_model = 0;
    else if (key == 'e') key_next_model = 0;
}


void game_shutdown() {
    if (frame_count > 0 && total_dt > 0.0) {
        double avg_fps = (double)frame_count / total_dt;
        double avg_ms = (total_dt / (double)frame_count) * 1000.0;
        printf("average: %.2f ms (%.1f fps) over %ld frames\n", avg_ms, avg_fps, frame_count);
    }
    printf("shutdown func\n");
}
