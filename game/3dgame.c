#include <math.h>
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
 *   gcc -o 3dgame 3dgame.c \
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
 *   gcc -o 3dgame.exe 3dgame.c -L../lib_desktop -ljg_static -lSDL2_ttf -lSDL2_image -lSDL2_mixer -lSDL2
 */
#ifndef JG_NO_MAIN
int main(void) {
    game_loop();

    return 0;
}
#endif

void game_configure() {
    window_set_mode(800, 600);
    window_set_title((const uint8_t *)"JGStatic 3D viewer");
}

static void load_model_index(int index);

void game_load() {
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
static double yaw = 0.6;
static double pitch = 0.35;
static double view_distance = 5.5;
static int pending_model_step = 0;
static int active_model = 0;
static int model_id = -1;
static int shading = JG_SHADE_NORMAL;
static int shadows = 1;
static int occlusion = 1;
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
static const double model_scales[] = {
    1.0,
    0.7,
    1.1,
};
static const double model_offsets[] = {
    0.0,
    -1.2,
    0.0,
};

static int bind_texture(const char *name, int (*setter)(int32_t, const uint8_t *)) {
    char path[256];
    snprintf(path, sizeof(path), "../models/%s", name);
    if (setter(model_id, (const uint8_t *)path)) return 1;
    snprintf(path, sizeof(path), "models/%s", name);
    return setter(model_id, (const uint8_t *)path);
}

static void load_model_index(int index) {
    if (index < 0) index = model_count - 1;
    if (index >= model_count) index = 0;
    if (model_id >= 0) model_unload(model_id);
    active_model = index;
    model_id = -1;
    char path[256];
    snprintf(path, sizeof(path), "../models/%s", model_files[active_model]);
    FILE *f = fopen(path, "rb");
    if (!f) {
        snprintf(path, sizeof(path), "models/%s", model_files[active_model]);
        f = fopen(path, "rb");
    }
    if (f) fclose(f);
    model_id = model_load((const uint8_t *)path);
    if (model_id >= 0) {
        bind_texture("checker_diff.png", model_set_diffuse);
        bind_texture("checker_nm.png", model_set_normal_map);
        bind_texture("checker_spec.png", model_set_specular_map);
        model_set_transform(model_id, 0, model_offsets[active_model], 0, 0, 0, 0, model_scales[active_model]);
        printf("model loaded: %s (%d faces)\n", model_names[active_model], model_face_count(model_id));
    } else {
        printf("model load failed for %s\n", model_names[active_model]);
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
    if (key == JG_KEY_LEFT || key == 'a') key_left = 1;
    else if (key == JG_KEY_RIGHT || key == 'd') key_right = 1;
    else if (key == JG_KEY_UP || key == 'w') key_up = 1;
    else if (key == JG_KEY_DOWN || key == 's') key_down = 1;
    else if (key == 'z') key_zoom_in = 1;
    else if (key == 'x') key_zoom_out = 1;
    else if (key == 'q') key_prev_model = 1;
    else if (key == 'e') key_next_model = 1;
    else if (key == '1') shading = JG_SHADE_FLAT;
    else if (key == '2') shading = JG_SHADE_PHONG;
    else if (key == '3') shading = JG_SHADE_TEXTURED;
    else if (key == '4') shading = JG_SHADE_NORMAL;
    else if (key == '5') shading = JG_SHADE_TOON;
    else if (key == 't') shadows = !shadows;
    else if (key == 'o') occlusion = !occlusion;
}

void game_draw() {
    graphics_clear(18, 20, 28, 255);
    if (model_id < 0) return;

    double eye_x = view_distance * sin(yaw) * cos(pitch);
    double eye_y = view_distance * sin(pitch) + 0.4;
    double eye_z = view_distance * cos(yaw) * cos(pitch);
    render3d_lookat(eye_x, eye_y, eye_z, 0, 0, 0, 0, 1, 0);
    render3d_light(2.4, 3.2, 2.0);
    render3d_set_shading(shading);
    render3d_set_shadows(shadows);
    render3d_set_occlusion(occlusion);
    render3d_begin();
    render3d_draw_floor(-1.15, 4.0);
    render3d_draw(model_id);
    render3d_end();
}

void game_key_released(int key) {
    if (key == JG_KEY_LEFT || key == 'a') key_left = 0;
    else if (key == JG_KEY_RIGHT || key == 'd') key_right = 0;
    else if (key == JG_KEY_UP || key == 'w') key_up = 0;
    else if (key == JG_KEY_DOWN || key == 's') key_down = 0;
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
