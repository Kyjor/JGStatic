#ifndef JG_STATIC_H
#define JG_STATIC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Key constants match SDL2 keycodes. */
#define JG_KEY_RIGHT 1073741903
#define JG_KEY_LEFT 1073741904
#define JG_KEY_DOWN 1073741905
#define JG_KEY_UP 1073741906
#define JG_KEY_SPACE 32
#define JG_KEY_ESCAPE 27

#define JG_MOUSE_LEFT 1
#define JG_MOUSE_MIDDLE 2
#define JG_MOUSE_RIGHT 3

#define JG_DRAW_LINE 0
#define JG_DRAW_FILL 1

#define JG_AUDIO_SOUND 0
#define JG_AUDIO_MUSIC 1

void open_window(char *name);
void delay();
void render_clear();
int game_loop(void);
void render_present();
int init();
int poll_events();
void *load_scene(const uint8_t *path);
uint64_t scene_slot(int32_t do_set, uint64_t value);
void camera_move(double dx, double dy);
void entity_move(int32_t index, double dx, double dy);
double get_entity_position_x(int32_t index);
double get_entity_position_y(int32_t index);
void set_entity_position(int32_t index, double x, double y);
void set_entity_velocity_x(int32_t index, double vx);
void set_entity_velocity_y(int32_t index, double vy);
int entity_on_ground(int32_t index);
void camera_set_position(double x, double y);
void line(int32_t ax, int32_t ay, int32_t bx, int32_t by, int32_t r, int32_t g, int32_t b, int32_t a);
void put_pixel(int32_t x, int32_t y, int32_t r, int32_t g, int32_t b, int32_t a);
void triangle(int32_t ax, int32_t ay, int32_t bx, int32_t by, int32_t cx, int32_t cy, int32_t r, int32_t g, int32_t b, int32_t a);
int32_t wire_model_load_obj(const uint8_t *path);
int32_t wire_model_ensure_default(void);
int32_t wire_model_vertex_count(void);
int32_t wire_model_edge_count(void);
double wire_model_vertex_x(int32_t index);
double wire_model_vertex_y(int32_t index);
double wire_model_vertex_z(int32_t index);
int32_t wire_model_edge_a(int32_t index);
int32_t wire_model_edge_b(int32_t index);
int32_t wire_model_draw(double yaw, double pitch, double view_distance, double view_scale);
int32_t wire_model_draw_filled(double yaw, double pitch, double view_distance, double view_scale);

#define JG_SHADE_FLAT 0
#define JG_SHADE_PHONG 1
#define JG_SHADE_TEXTURED 2
#define JG_SHADE_NORMAL 3
#define JG_SHADE_TOON 4

int32_t model_load(const uint8_t *path);
void model_unload(int32_t id);
int32_t model_set_diffuse(int32_t id, const uint8_t *path);
int32_t model_set_normal_map(int32_t id, const uint8_t *path);
int32_t model_set_specular_map(int32_t id, const uint8_t *path);
void model_set_transform(int32_t id, double x, double y, double z, double yaw, double pitch, double roll, double scale);
int32_t model_face_count(int32_t id);
void render3d_lookat(double eye_x, double eye_y, double eye_z, double center_x, double center_y, double center_z, double up_x, double up_y, double up_z);
void render3d_light(double x, double y, double z);
void render3d_set_shading(int32_t mode);
void render3d_set_shadows(int32_t on);
void render3d_set_occlusion(int32_t on);
void render3d_begin(void);
void render3d_draw(int32_t id);
void render3d_draw_floor(double y, double half_size);
void render3d_end(void);
void render3d_set_threads(int32_t count);

void game_quit(void);
int32_t keyboard_is_down(int32_t key);
void window_set_mode(int32_t width, int32_t height);
void window_set_size(int32_t width, int32_t height);
void window_set_title(const uint8_t *title);
void window_set_fullscreen(int32_t on);
void window_set_vsync(int32_t on);
void window_set_cursor_visible(int32_t on);
int32_t window_get_width(void);
int32_t window_get_height(void);
double timer_get_delta(void);
int32_t timer_get_fps(void);
void timer_sleep(int32_t ms);
double timer_get_time(void);

int32_t mouse_get_x(void);
int32_t mouse_get_y(void);
int32_t mouse_is_down(int32_t button);
int32_t mouse_get_wheel(void);

void graphics_set_color(int32_t r, int32_t g, int32_t b, int32_t a);
void graphics_clear(int32_t r, int32_t g, int32_t b, int32_t a);
void graphics_point(int32_t x, int32_t y);
void graphics_line(int32_t x1, int32_t y1, int32_t x2, int32_t y2);
void graphics_rectangle(int32_t mode, int32_t x, int32_t y, int32_t w, int32_t h);
void graphics_circle(int32_t mode, int32_t x, int32_t y, int32_t radius);
void graphics_triangle(int32_t x1, int32_t y1, int32_t x2, int32_t y2, int32_t x3, int32_t y3);
void graphics_polygon(int32_t mode, const int32_t *xs, const int32_t *ys, int32_t count);
void graphics_push(void);
void graphics_pop(void);
void graphics_origin(void);
void graphics_translate(double x, double y);
void graphics_scale(double sx, double sy);
void graphics_rotate(double radians);
int32_t graphics_get_width(void);
int32_t graphics_get_height(void);
int32_t graphics_new_image(const uint8_t *path);
void graphics_draw_image(int32_t id, int32_t x, int32_t y);
void graphics_draw(int32_t id, int32_t x, int32_t y, double rot, double sx, double sy, double ox, double oy, int32_t qx, int32_t qy, int32_t qw, int32_t qh);
int32_t image_get_width(int32_t id);
int32_t image_get_height(int32_t id);
int32_t graphics_new_font(const uint8_t *path, int32_t size);
void graphics_set_font(int32_t id);
void graphics_print(const uint8_t *text, int32_t x, int32_t y);
int32_t font_get_width(const uint8_t *text);
int32_t font_get_height(void);

int32_t audio_new_source(const uint8_t *path, int32_t kind);
void audio_play(int32_t id);
void audio_stop(int32_t id);
void audio_pause(int32_t id);
void audio_set_volume(int32_t id, int32_t volume);
void audio_set_looping(int32_t id, int32_t loop);
void audio_set_master_volume(int32_t volume);

int32_t filesystem_exists(const uint8_t *path);
int32_t filesystem_read(const uint8_t *path, uint8_t *buf, int32_t cap);
int32_t filesystem_write(const uint8_t *path, const uint8_t *data, int32_t len);
uint8_t *filesystem_save_path(const uint8_t *name);

double math_clamp(double x, double lo, double hi);
double math_lerp(double a, double b, double t);
double math_random(void);
double math_sqrt(double x);
double math_vec2_length(double x, double y);
void math_vec2_add(double ax, double ay, double bx, double by, double *ox, double *oy);
void math_vec2_scale(double x, double y, double s, double *ox, double *oy);
void math_vec2_normalize(double x, double y, double *ox, double *oy);
int32_t math_rect_overlap(double ax, double ay, double aw, double ah, double bx, double by, double bw, double bh);

const uint8_t *system_get_os(void);
void system_set_clipboard(const uint8_t *text);
const uint8_t *system_get_clipboard(void);
void system_open_url(const uint8_t *url);

int32_t entity_is_active(int32_t index);
void entity_set_active(int32_t index, int32_t active);
void camera_set_zoom(double zoom);
void camera_follow(int32_t index, double ox, double oy);
double physics_get_mass(int32_t index);
void physics_set_gravity(int32_t index, int32_t on);

#ifdef __cplusplus
}
#endif

#endif /* JG_STATIC_H */
