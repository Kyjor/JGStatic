#ifndef JG_STATIC_H
#define JG_STATIC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void open_window(char *name);
void delay();
void render_clear();
int game_loop(void);
void render_present();
int init();
int poll_events();
/* Scene file -> one arena. Null on failure. Pointer also stored in scene_slot. */
void *load_scene(const uint8_t *path);
uint64_t scene_slot(int32_t do_set, uint64_t value);
/* Pan the view. +x moves right, +y moves down, in world units. */
void camera_move(double dx, double dy);
void entity_move(int32_t index, double dx, double dy);
double get_entity_position_x(int32_t index);
double get_entity_position_y(int32_t index);
void set_entity_position(int32_t index, double x, double y);
void set_entity_velocity_x(int32_t index, double vx);
void set_entity_velocity_y(int32_t index, double vy);
int entity_on_ground(int32_t index);
void camera_set_position(double x, double y);
void line(int32_t ax, int32_t ay, int32_t bx, int32_t by, int32_t r, int32_t g,  int32_t b, int32_t a);
void put_pixel(int32_t x, int32_t y, int32_t r, int32_t g,  int32_t b, int32_t a);
#endif /* JG_STATIC_H */
