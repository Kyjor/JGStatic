#include <math.h>
#include <stdio.h>
#include "../jg_static.h"

#ifndef JG_NO_MAIN
int main(void) {
    game_loop();
    return 0;
}
#endif

#define PLATFORM_COUNT 10
#define PLAYER_HALF 0.32
#define GRAVITY 22.0
#define JUMP_SPEED 8.2
#define MOVE_SPEED 4.6

typedef struct {
    double x, y, z;
    double hx, hy, hz;
    int model;
} Platform;

static Platform platforms[PLATFORM_COUNT];
static int player_model = -1;
static int goal_model = -1;
static int font_id = -1;
static int jump_sfx = -1;

static double px, py, pz;
static double vx, vy, vz;
static int on_ground;
static int won;
static double spawn_x, spawn_y, spawn_z;
static double cam_yaw = 0.0;
static double goal_x, goal_y, goal_z;

static int key_left, key_right, key_forward, key_back;
static int key_cam_left, key_cam_right;
static int jump_held;
static int jump_pressed;

static const double platform_hx = 1.8;
static const double platform_hy = 0.28;
static const double platform_hz = 1.2;
static const double goal_hy = 0.7;

/* Course along +Z, with a few side steps and rising pads. */
static const double course[][3] = {
    {0.0, 0.0, 0.0},
    {0.0, 0.35, 3.3},
    {2.4, 0.7, 6.2},
    {2.4, 1.05, 9.4},
    {0.0, 1.4, 12.4},
    {-2.5, 1.75, 15.3},
    {-2.5, 2.15, 18.5},
    {0.0, 2.5, 21.5},
    {2.2, 2.9, 24.6},
    {0.0, 3.3, 28.0},
};

static int try_path(char *out, int cap, const char *a, const char *b) {
    snprintf(out, (size_t)cap, "%s", a);
    if (filesystem_exists((const uint8_t *)out)) return 1;
    snprintf(out, (size_t)cap, "%s", b);
    return filesystem_exists((const uint8_t *)out);
}

static int load_model_file(const char *name) {
    char path[256];
    char local_path[256];
    snprintf(path, sizeof(path), "../models/%s", name);
    snprintf(local_path, sizeof(local_path), "models/%s", name);
    if (!try_path(path, (int)sizeof(path), path, local_path)) {
        printf("missing model %s\n", name);
        return -1;
    }
    return model_load((const uint8_t *)path);
}

static void bind_checker(int id) {
    char path[256];
    char local_path[256];
    snprintf(path, sizeof(path), "../models/checker_diff.png");
    snprintf(local_path, sizeof(local_path), "models/checker_diff.png");
    try_path(path, (int)sizeof(path), path, local_path);
    model_set_diffuse(id, (const uint8_t *)path);
    snprintf(path, sizeof(path), "../models/checker_nm.png");
    snprintf(local_path, sizeof(local_path), "models/checker_nm.png");
    try_path(path, (int)sizeof(path), path, local_path);
    model_set_normal_map(id, (const uint8_t *)path);
    snprintf(path, sizeof(path), "../models/checker_spec.png");
    snprintf(local_path, sizeof(local_path), "models/checker_spec.png");
    try_path(path, (int)sizeof(path), path, local_path);
    model_set_specular_map(id, (const uint8_t *)path);
}

static void respawn(void) {
    px = spawn_x;
    py = spawn_y;
    pz = spawn_z;
    vx = 0.0;
    vy = 0.0;
    vz = 0.0;
    on_ground = 1;
}

static int overlaps_platform(const Platform *p, double x, double y, double z) {
    if (fabs(x - p->x) > p->hx + PLAYER_HALF) return 0;
    if (fabs(y - p->y) > p->hy + PLAYER_HALF) return 0;
    if (fabs(z - p->z) > p->hz + PLAYER_HALF) return 0;
    return 1;
}

static void resolve_platforms(void) {
    int i;
    for (i = 0; i < PLATFORM_COUNT; i++) {
        Platform *p = &platforms[i];
        double dx, dy, dz, ox, oy, oz;
        if (!overlaps_platform(p, px, py, pz)) continue;
        dx = px - p->x;
        dy = py - p->y;
        dz = pz - p->z;
        ox = (p->hx + PLAYER_HALF) - fabs(dx);
        oy = (p->hy + PLAYER_HALF) - fabs(dy);
        oz = (p->hz + PLAYER_HALF) - fabs(dz);
        if (oy <= ox && oy <= oz) {
            if (dy > 0.0) {
                py += oy;
                if (vy < 0.0) vy = 0.0;
                on_ground = 1;
            } else {
                py -= oy;
                if (vy > 0.0) vy = 0.0;
            }
        } else if (ox <= oz) {
            px += dx > 0.0 ? ox : -ox;
            vx = 0.0;
        } else {
            pz += dz > 0.0 ? oz : -oz;
            vz = 0.0;
        }
    }
}

void game_configure(void) {
    window_set_mode(800, 600);
    window_set_title((const uint8_t *)"JGStatic 3D platformer");
}

void game_load(void) {
    int i;

    render3d_set_threads(0);
    render3d_set_shading(JG_SHADE_TEXTURED);
    render3d_set_shadows(1);
    render3d_set_occlusion(0);

    for (i = 0; i < PLATFORM_COUNT; i++) {
        platforms[i].x = course[i][0];
        platforms[i].y = course[i][1];
        platforms[i].z = course[i][2];
        platforms[i].hx = platform_hx;
        platforms[i].hy = platform_hy;
        platforms[i].hz = platform_hz;
        platforms[i].model = load_model_file("platform.obj");
        if (platforms[i].model >= 0) {
            bind_checker(platforms[i].model);
            model_set_transform(platforms[i].model, platforms[i].x, platforms[i].y, platforms[i].z, 0, 0, 0, 1);
        }
    }

    player_model = load_model_file("cube.obj");
    if (player_model >= 0) bind_checker(player_model);

    goal_model = load_model_file("goal.obj");
    if (goal_model >= 0) bind_checker(goal_model);

    goal_x = course[PLATFORM_COUNT - 1][0];
    goal_y = course[PLATFORM_COUNT - 1][1] + platform_hy + goal_hy;
    goal_z = course[PLATFORM_COUNT - 1][2];
    if (goal_model >= 0) {
        model_set_transform(goal_model, goal_x, goal_y, goal_z, 0, 0, 0, 1);
    }

    spawn_x = course[0][0];
    spawn_y = course[0][1] + platform_hy + PLAYER_HALF;
    spawn_z = course[0][2];
    respawn();

    font_id = graphics_new_font((const uint8_t *)"assets/fonts/FiraCode-Regular.ttf", 18);
    if (font_id < 0) font_id = graphics_new_font((const uint8_t *)"/assets/fonts/FiraCode-Regular.ttf", 18);
    if (font_id < 0) font_id = graphics_new_font((const uint8_t *)"../game/assets/fonts/FiraCode-Regular.ttf", 18);
    jump_sfx = audio_new_source((const uint8_t *)"assets/sounds/Jump.wav", JG_AUDIO_SOUND);
    if (jump_sfx < 0) {
        jump_sfx = audio_new_source((const uint8_t *)"../game/assets/sounds/Jump.wav", JG_AUDIO_SOUND);
    }

    printf("platformer ready: %d pads\n", PLATFORM_COUNT);
}

void game_update(double dt) {
    double forward_x, forward_z, right_x, right_z;
    double wish_x = 0.0;
    double wish_z = 0.0;
    double len;

    if (dt <= 0.0) return;
    if (dt > 0.05) dt = 0.05;

    if (key_cam_left) cam_yaw -= dt * 1.8;
    if (key_cam_right) cam_yaw += dt * 1.8;

    forward_x = sin(cam_yaw);
    forward_z = cos(cam_yaw);
    right_x = cos(cam_yaw);
    right_z = -sin(cam_yaw);

    if (key_forward) {
        wish_x += forward_x;
        wish_z += forward_z;
    }
    if (key_back) {
        wish_x -= forward_x;
        wish_z -= forward_z;
    }
    if (key_left) {
        wish_x -= right_x;
        wish_z -= right_z;
    }
    if (key_right) {
        wish_x += right_x;
        wish_z += right_z;
    }

    len = sqrt(wish_x * wish_x + wish_z * wish_z);
    if (len > 0.0) {
        wish_x = wish_x / len * MOVE_SPEED;
        wish_z = wish_z / len * MOVE_SPEED;
    }
    vx = wish_x;
    vz = wish_z;

    if (jump_pressed && on_ground && !won) {
        vy = JUMP_SPEED;
        on_ground = 0;
        if (jump_sfx >= 0) audio_play(jump_sfx);
    }
    jump_pressed = 0;

    if (!won) {
        vy -= GRAVITY * dt;
        on_ground = 0;
        px += vx * dt;
        pz += vz * dt;
        py += vy * dt;
        resolve_platforms();
    }

    if (py < -6.0) respawn();

    if (!won) {
        double dx = px - goal_x;
        double dy = py - goal_y;
        double dz = pz - goal_z;
        if (dx * dx + dy * dy + dz * dz < 1.1 * 1.1) {
            won = 1;
            vx = vy = vz = 0.0;
            printf("goal reached\n");
        }
    }

    if (player_model >= 0) {
        double yaw = atan2(vx, vz);
        model_set_transform(player_model, px, py, pz, yaw, 0, 0, PLAYER_HALF);
    }
}

void game_late_update(void) {
}

void game_draw(void) {
    int i;
    double eye_x, eye_y, eye_z;
    double look_x, look_y, look_z;

    graphics_clear(18, 22, 32, 255);

    look_x = px;
    look_y = py + 0.4;
    look_z = pz;
    eye_x = px - sin(cam_yaw) * 6.2;
    eye_y = py + 2.6;
    eye_z = pz - cos(cam_yaw) * 6.2;
    render3d_lookat(eye_x, eye_y, eye_z, look_x, look_y, look_z, 0, 1, 0);
    render3d_light(px + 3.0, py + 6.0, pz + 2.0);
    render3d_begin();
    for (i = 0; i < PLATFORM_COUNT; i++) {
        if (platforms[i].model >= 0) render3d_draw(platforms[i].model);
    }
    if (player_model >= 0) render3d_draw(player_model);
    if (goal_model >= 0) render3d_draw(goal_model);
    render3d_end();

    if (font_id >= 0) {
        graphics_set_font(font_id);
        graphics_set_color(240, 240, 240, 255);
        if (won) {
            graphics_print((const uint8_t *)"Goal reached", 16, 16);
        } else {
            graphics_print((const uint8_t *)"WASD move   Q/E camera   Space jump", 16, 16);
            graphics_print((const uint8_t *)"Reach the marker", 16, 40);
        }
    }
}

void game_key_pressed(int key) {
    if (key == 'a') key_left = 1;
    else if (key == 'd') key_right = 1;
    else if (key == 'w' || key == JG_KEY_UP) key_forward = 1;
    else if (key == 's' || key == JG_KEY_DOWN) key_back = 1;
    else if (key == JG_KEY_LEFT || key == 'q') key_cam_left = 1;
    else if (key == JG_KEY_RIGHT || key == 'e') key_cam_right = 1;
    else if (key == JG_KEY_SPACE) {
        if (!jump_held) jump_pressed = 1;
        jump_held = 1;
    } else if (key == 'r') {
        won = 0;
        respawn();
    }
}

void game_key_released(int key) {
    if (key == 'a') key_left = 0;
    else if (key == 'd') key_right = 0;
    else if (key == 'w' || key == JG_KEY_UP) key_forward = 0;
    else if (key == 's' || key == JG_KEY_DOWN) key_back = 0;
    else if (key == JG_KEY_LEFT || key == 'q') key_cam_left = 0;
    else if (key == JG_KEY_RIGHT || key == 'e') key_cam_right = 0;
    else if (key == JG_KEY_SPACE) jump_held = 0;
}

void game_shutdown(void) {
    printf("platformer shutdown\n");
}
