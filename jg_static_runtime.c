#include <stdint.h>
#include <stdio.h>
#include <pthread.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <unistd.h>
#endif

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

/* Software raster bands. Worker threads call back into the Julia renderer. */
extern void render3d_raster_band(int32_t band);
extern void render3d_post_band(int32_t band);

#define JG_MAX_THREADS 16

static pthread_t jg_workers[JG_MAX_THREADS];
static int jg_worker_ids[JG_MAX_THREADS];
static int jg_pool_threads = 1;
static int jg_worker_count = 0;
static pthread_mutex_t jg_pool_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t jg_pool_work = PTHREAD_COND_INITIALIZER;
static pthread_cond_t jg_pool_done = PTHREAD_COND_INITIALIZER;
static int jg_pool_generation = 0;
static int jg_pool_finished = 0;
static int jg_pool_stop = 0;
static int jg_pool_kind = 0;
static int jg_pool_bands = 0;

static int jg_cpu_count(void) {
#ifdef __EMSCRIPTEN__
    return 1;
#elif defined(_WIN32)
    SYSTEM_INFO info;
    GetSystemInfo(&info);
    if (info.dwNumberOfProcessors < 1) return 1;
    return (int)info.dwNumberOfProcessors;
#else
    long n = sysconf(_SC_NPROCESSORS_ONLN);
    if (n < 1) return 1;
    return (int)n;
#endif
}

static void jg_run_band(int kind, int band) {
    if (kind == 0) render3d_raster_band(band);
    else render3d_post_band(band);
}

static void *jg_worker_main(void *arg) {
    int id = *(int *)arg;
    int seen = 0;
    while (1) {
        pthread_mutex_lock(&jg_pool_mu);
        while (!jg_pool_stop && jg_pool_generation == seen) {
            pthread_cond_wait(&jg_pool_work, &jg_pool_mu);
        }
        if (jg_pool_stop) {
            pthread_mutex_unlock(&jg_pool_mu);
            return 0;
        }
        seen = jg_pool_generation;
        int kind = jg_pool_kind;
        int bands = jg_pool_bands;
        pthread_mutex_unlock(&jg_pool_mu);

        if (id < bands) jg_run_band(kind, id);

        pthread_mutex_lock(&jg_pool_mu);
        jg_pool_finished += 1;
        if (jg_pool_finished >= jg_worker_count) pthread_cond_signal(&jg_pool_done);
        pthread_mutex_unlock(&jg_pool_mu);
    }
}

static void jg_pool_stop_workers(void) {
    if (jg_worker_count <= 0) return;
    pthread_mutex_lock(&jg_pool_mu);
    jg_pool_stop = 1;
    pthread_cond_broadcast(&jg_pool_work);
    pthread_mutex_unlock(&jg_pool_mu);
    for (int i = 0; i < jg_worker_count; i++) {
        pthread_join(jg_workers[i], 0);
    }
    jg_worker_count = 0;
    jg_pool_stop = 0;
}

void jg_threads_set(int32_t count) {
    int n = count;
    if (n <= 0) n = jg_cpu_count();
    if (n > JG_MAX_THREADS) n = JG_MAX_THREADS;
    if (n < 1) n = 1;
    if (n == jg_pool_threads && (n == 1 || jg_worker_count == n - 1)) return;
    jg_pool_stop_workers();
    jg_pool_threads = n;
    for (int i = 1; i < n; i++) {
        jg_worker_ids[i] = i;
        pthread_create(&jg_workers[i - 1], 0, jg_worker_main, &jg_worker_ids[i]);
        jg_worker_count += 1;
    }
}

int32_t jg_threads_count(void) {
    return jg_pool_threads;
}

void jg_threads_run(int32_t kind, int32_t bands) {
    if (bands < 1) bands = 1;
    if (jg_pool_threads <= 1 || bands <= 1 || jg_worker_count <= 0) {
        for (int i = 0; i < bands; i++) jg_run_band(kind, i);
        return;
    }
    pthread_mutex_lock(&jg_pool_mu);
    jg_pool_kind = kind;
    jg_pool_bands = bands;
    jg_pool_finished = 0;
    jg_pool_generation += 1;
    pthread_cond_broadcast(&jg_pool_work);
    pthread_mutex_unlock(&jg_pool_mu);

    jg_run_band(kind, 0);

    pthread_mutex_lock(&jg_pool_mu);
    while (jg_pool_finished < jg_worker_count) {
        pthread_cond_wait(&jg_pool_done, &jg_pool_mu);
    }
    pthread_mutex_unlock(&jg_pool_mu);
}

#ifdef __EMSCRIPTEN__
#include <emscripten.h>
void jg_web_set_canvas_size(int w, int h) {
    EM_ASM({
        var canvas = Module['canvas'];
        if (!canvas) return;
        canvas.width = $0;
        canvas.height = $1;
        canvas.style.width = $0 + 'px';
        canvas.style.height = $1 + 'px';
    }, w, h);
}
#endif
