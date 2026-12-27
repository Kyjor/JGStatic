# JGStatic game framework

Games are C programs. Include `jg_static.h`, implement the callbacks, and link `libjg_static`. The engine owns the loop.

## Callbacks

```c
void game_configure(void);          /* window size and title, before the window opens */
void game_load(void);
void game_update(double dt);        /* dt is seconds */
void game_late_update(void);
void game_draw(void);
void game_key_pressed(int key);
void game_key_released(int key);
void game_shutdown(void);
```

Optional callbacks have empty defaults: `game_mouse_pressed`, `game_mouse_released`, `game_mouse_moved`, `game_wheel_moved`, `game_resized`, `game_focus`, `game_collision_begin`, `game_collision_end`.

Call `game_quit()` to leave the loop. Closing the window also quits.

## Window and time

- `window_set_mode(width, height)` in `game_configure`
- `window_set_title`, `window_set_size`, `window_set_fullscreen`, `window_set_vsync`, `window_set_cursor_visible`
- `window_get_width`, `window_get_height`
- `timer_get_delta`, `timer_get_fps`, `timer_sleep`, `timer_get_time`

If `game_configure` does not set a size, the window uses the scene camera size, or 640x640.

## Graphics

Drawing goes into a software framebuffer, then the window.

- `graphics_clear`, `graphics_set_color`
- `graphics_point`, `graphics_line`, `graphics_rectangle`, `graphics_circle`, `graphics_triangle`, `graphics_polygon`
- `JG_DRAW_LINE` and `JG_DRAW_FILL` select outline or fill
- `graphics_new_image`, `graphics_draw_image`, `graphics_draw` (rotation, scale, origin, source rect)
- `image_get_width`, `image_get_height`
- `graphics_new_font`, `graphics_set_font`, `graphics_print`, `font_get_width`, `font_get_height`
- `graphics_push`, `graphics_pop`, `graphics_origin`, `graphics_translate`, `graphics_scale`, `graphics_rotate`

`triangle()` and `graphics_triangle()` fill the triangle with a barycentric inside test.

## Input

- `keyboard_is_down(key)` with `JG_KEY_LEFT`, `JG_KEY_RIGHT`, `JG_KEY_UP`, `JG_KEY_DOWN`, `JG_KEY_SPACE`, `JG_KEY_ESCAPE`, or a character such as `'a'`
- `mouse_get_x`, `mouse_get_y`, `mouse_is_down`, `mouse_get_wheel`
- `JG_MOUSE_LEFT`, `JG_MOUSE_MIDDLE`, `JG_MOUSE_RIGHT`

## Audio

```c
int sfx = audio_new_source((const uint8_t *)"assets/sounds/Jump.wav", JG_AUDIO_SOUND);
int music = audio_new_source((const uint8_t *)"assets/sounds/Music.mp3", JG_AUDIO_MUSIC);
audio_play(sfx);
audio_set_looping(music, 1);
audio_play(music);
audio_set_volume(music, 64);
audio_set_master_volume(96);
```

Also `audio_stop` and `audio_pause`. Volume is 0 to 128.

## Files

- `filesystem_exists(path)`
- `filesystem_read(path, buf, cap)` returns the byte count
- `filesystem_save_path(name)` returns `$HOME/name`
- `filesystem_write(path, data, len)`

Asset paths are relative to the working directory. The game chooses the filenames.

## Scene and physics

`load_scene` still loads the JSON scene. Entity helpers:

- `get_entity_position_x/y`, `set_entity_position`, `entity_move`
- `set_entity_velocity_x/y`, `entity_on_ground`
- `entity_is_active`, `entity_set_active`
- `camera_set_position`, `camera_move`, `camera_set_zoom`, `camera_follow`
- `physics_get_mass`, `physics_set_gravity`

AABB contacts call `game_collision_begin` and `game_collision_end` with entity indices.

## 3D renderer

The software renderer follows the tinyrenderer pipeline: barycentric interpolation, a z-buffer, look-at and perspective camera matrices, Phong shading, textures, tangent-space normal maps, shadow maps, screen-space ambient occlusion, and toon outlines. The game supplies model and texture paths.

```c
int model = model_load((const uint8_t *)"models/cube.obj");
model_set_diffuse(model, (const uint8_t *)"models/checker_diff.png");
model_set_normal_map(model, (const uint8_t *)"models/checker_nm.png");
model_set_specular_map(model, (const uint8_t *)"models/checker_spec.png");
model_set_transform(model, 0, 0, 0, 0, 0, 0, 1);
render3d_lookat(eye_x, eye_y, eye_z, 0, 0, 0, 0, 1, 0);
render3d_light(2, 3, 2);
render3d_set_shading(JG_SHADE_NORMAL);
render3d_set_shadows(1);
render3d_set_occlusion(1);
render3d_set_threads(0);
render3d_begin();
render3d_draw_floor(-1.15, 4);
render3d_draw(model);
render3d_end();
```

Shading modes are `JG_SHADE_FLAT`, `JG_SHADE_PHONG`, `JG_SHADE_TEXTURED`, `JG_SHADE_NORMAL`, and `JG_SHADE_TOON`. Missing normals and UVs are filled in on load. Faces are oriented so back-face culling matches the camera.

`render3d_set_threads(count)` sets the software raster thread count. `0` uses the machine core count. `1` keeps the rasterizer on the calling thread.

`wire_model_draw` and `wire_model_draw_filled` remain for the earlier wireframe and flat-triangle path.

`game/3dgame.c` is the viewer. Arrow keys or WASD orbit, Z/X zoom, Q/E change models, 1–5 change shading, T toggles shadows, and O toggles ambient occlusion.

`game/platformer.c` is a short 3D platformer. WASD moves, Q/E or the arrow keys turn the camera, Space jumps, and R restarts. Each platform is its own loaded model, because a model keeps one transform.

The default library rasterizes in software. A separate GPU build uses OpenGL and the same C API:

```sh
julia --project=. compile_library.jl desktop-gpu
```

Link the viewer against `lib_desktop_gpu` and name the binary `3dgame_gpu`. The software library in `lib_desktop` is unchanged.

The bgfx build is the desktop renderer meant to compile onward to the browser:

```sh
julia --project=. compile_library.jl desktop-bgfx
```

Link the viewer against `lib_desktop_bgfx` and name the binary `3dgame_bgfx`.

## Math and system

- `math_clamp`, `math_lerp`, `math_random`, `math_sqrt`
- `math_vec2_length`, `math_vec2_add`, `math_vec2_scale`, `math_vec2_normalize`
- `math_rect_overlap`
- `system_get_os`, `system_get_clipboard`, `system_set_clipboard`, `system_open_url`

## Build a 2D game

From `game/`:

```sh
gcc -o template template.c \
  -L../lib_desktop -Wl,-rpath,../lib_desktop \
  -L/opt/homebrew/lib -Wl,-rpath,/opt/homebrew/lib \
  -ljg_static -lSDL2_ttf -lSDL2_image -lSDL2_mixer -lSDL2 \
  -framework Cocoa -rdynamic
./template
```

`game/template.c` is a small 2D game. `game/game.c` is the scene platformer.

## Build the library

```sh
julia --project=. compile_library.jl desktop
```
