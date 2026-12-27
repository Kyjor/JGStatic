#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <SDL.h>
#include <SDL_syswm.h>
#include <SDL_metal.h>
#include <bgfx/bgfx.h>
#include <bx/math.h>

#define JG_GPU_SLOTS 16

struct GpuMesh {
    bgfx::VertexBufferHandle vb;
    bgfx::TextureHandle diffuse;
    bgfx::TextureHandle normal_map;
    const void *face_ptr;
    int face_count;
    const void *diffuse_ptr;
    const void *normal_ptr;
};

static int gpu_ready = 0;
static int gpu_w = 0;
static int gpu_h = 0;
static int gpu_shadows = 0;
static int gpu_shading = 1;
static int scene_drawn = 0;
static float gpu_clear[4] = {0.07f, 0.08f, 0.11f, 1.0f};
static float gpu_view[16];
static float gpu_proj[16];
static float gpu_light_vp[16];
static float gpu_eye[4] = {0, 0, 3, 1};
static float gpu_light[4] = {1, 1, 1, 1};

static bgfx::ProgramHandle prog_scene = BGFX_INVALID_HANDLE;
static bgfx::ProgramHandle prog_depth = BGFX_INVALID_HANDLE;
static bgfx::ProgramHandle prog_overlay = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle u_model = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle u_light_vp = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle u_light_pos = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle u_eye_pos = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle u_params = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle s_diffuse = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle s_normal = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle s_shadow = BGFX_INVALID_HANDLE;
static bgfx::UniformHandle s_overlay = BGFX_INVALID_HANDLE;
static bgfx::FrameBufferHandle shadow_fb = BGFX_INVALID_HANDLE;
static bgfx::TextureHandle shadow_tex = BGFX_INVALID_HANDLE;
static bgfx::TextureHandle white_tex = BGFX_INVALID_HANDLE;
static bgfx::TextureHandle overlay_tex = BGFX_INVALID_HANDLE;
static bgfx::VertexLayout mesh_layout;
static bgfx::VertexLayout overlay_layout;
static GpuMesh meshes[JG_GPU_SLOTS];

static float pending_model[JG_GPU_SLOTS][16];
static int pending_slot[JG_GPU_SLOTS];
static int pending_count = 0;
static int floor_on = 0;
static float floor_y = -1.0f;
static float floor_half = 4.0f;
static bgfx::VertexBufferHandle floor_vb = BGFX_INVALID_HANDLE;

static void mat_to_bgfx(float *out, const double *m) {
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            out[c * 4 + r] = (float)m[r * 4 + c];
        }
    }
}

static void mat_mul(float *out, const float *a, const float *b) {
    float tmp[16];
    bx::mtxMul(tmp, a, b);
    memcpy(out, tmp, sizeof(tmp));
}

static uint8_t *read_file(const char *path, uint32_t *size) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (n <= 0) {
        fclose(f);
        return 0;
    }
    uint8_t *data = (uint8_t *)malloc((size_t)n);
    if (!data) {
        fclose(f);
        return 0;
    }
    if (fread(data, 1, (size_t)n, f) != (size_t)n) {
        free(data);
        fclose(f);
        return 0;
    }
    fclose(f);
    *size = (uint32_t)n;
    return data;
}

static bgfx::ShaderHandle load_shader(const char *name) {
    const char *dirs[] = {"../shaders/bgfx/bin/", "shaders/bgfx/bin/"};
    for (int i = 0; i < 2; i++) {
        char path[256];
        snprintf(path, sizeof(path), "%s%s", dirs[i], name);
        uint32_t size = 0;
        uint8_t *data = read_file(path, &size);
        if (!data) continue;
        const bgfx::Memory *mem = bgfx::copy(data, size);
        free(data);
        bgfx::ShaderHandle handle = bgfx::createShader(mem);
        if (bgfx::isValid(handle)) return handle;
    }
    fprintf(stderr, "bgfx shader missing: %s\n", name);
    bgfx::ShaderHandle invalid = BGFX_INVALID_HANDLE;
    return invalid;
}

static bgfx::ProgramHandle load_program(const char *vs, const char *fs) {
    bgfx::ShaderHandle v = load_shader(vs);
    bgfx::ShaderHandle f = load_shader(fs);
    if (!bgfx::isValid(v) || !bgfx::isValid(f)) {
        bgfx::ProgramHandle invalid = BGFX_INVALID_HANDLE;
        return invalid;
    }
    return bgfx::createProgram(v, f, true);
}

static bgfx::TextureHandle upload_surface(void *surface_ptr) {
    SDL_Surface *surface = (SDL_Surface *)surface_ptr;
    if (!surface || !surface->pixels || surface->w <= 0 || surface->h <= 0) {
        bgfx::TextureHandle invalid = BGFX_INVALID_HANDLE;
        return invalid;
    }
    const bgfx::Memory *mem = bgfx::copy(surface->pixels, (uint32_t)(surface->pitch * surface->h));
    return bgfx::createTexture2D((uint16_t)surface->w, (uint16_t)surface->h, false, 1, bgfx::TextureFormat::BGRA8, 0, mem);
}

extern "C" int jg_gpu_init(void *window_ptr) {
    SDL_Window *window = (SDL_Window *)window_ptr;
    SDL_SysWMinfo info;
    SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(window, &info)) {
        fprintf(stderr, "bgfx window: %s\n", SDL_GetError());
        return -1;
    }

    int w = 800;
    int h = 600;
    SDL_GetWindowSize(window, &w, &h);
    gpu_w = w;
    gpu_h = h;

    SDL_MetalView metal_view = SDL_Metal_CreateView(window);
    if (metal_view == 0) {
        fprintf(stderr, "bgfx metal view: %s\n", SDL_GetError());
        return -1;
    }
    bgfx::Init init;
    init.type = bgfx::RendererType::Count;
    init.swapChain.nwh = SDL_Metal_GetLayer(metal_view);
    init.swapChain.width = (uint32_t)w;
    init.swapChain.height = (uint32_t)h;
    init.reset = BGFX_RESET_NONE;
    if (!bgfx::init(init)) {
        fprintf(stderr, "bgfx init failed\n");
        return -1;
    }

    mesh_layout.begin()
        .add(bgfx::Attrib::Position, 3, bgfx::AttribType::Float)
        .add(bgfx::Attrib::Normal, 3, bgfx::AttribType::Float)
        .add(bgfx::Attrib::TexCoord0, 2, bgfx::AttribType::Float)
        .end();
    overlay_layout.begin()
        .add(bgfx::Attrib::Position, 2, bgfx::AttribType::Float)
        .add(bgfx::Attrib::TexCoord0, 2, bgfx::AttribType::Float)
        .end();

    prog_scene = load_program("vs_scene.bin", "fs_scene.bin");
    prog_depth = load_program("vs_depth.bin", "fs_depth.bin");
    prog_overlay = load_program("vs_overlay.bin", "fs_overlay.bin");
    if (!bgfx::isValid(prog_scene) || !bgfx::isValid(prog_depth) || !bgfx::isValid(prog_overlay)) {
        return -1;
    }

    u_model = bgfx::createUniform("u_modelMtx", bgfx::UniformType::Mat4);
    u_light_vp = bgfx::createUniform("u_lightVP", bgfx::UniformType::Mat4);
    u_light_pos = bgfx::createUniform("u_lightPos", bgfx::UniformType::Vec4);
    u_eye_pos = bgfx::createUniform("u_eyePos", bgfx::UniformType::Vec4);
    u_params = bgfx::createUniform("u_params", bgfx::UniformType::Vec4);
    s_diffuse = bgfx::createUniform("s_diffuse", bgfx::UniformType::Sampler);
    s_normal = bgfx::createUniform("s_normal", bgfx::UniformType::Sampler);
    s_shadow = bgfx::createUniform("s_shadow", bgfx::UniformType::Sampler);
    s_overlay = bgfx::createUniform("s_overlay", bgfx::UniformType::Sampler);

    const uint32_t white = 0xffffffff;
    white_tex = bgfx::createTexture2D(1, 1, false, 1, bgfx::TextureFormat::RGBA8, 0, bgfx::copy(&white, sizeof(white)));
    shadow_tex = bgfx::createTexture2D(1024, 1024, false, 1, bgfx::TextureFormat::RGBA8, BGFX_TEXTURE_RT | BGFX_SAMPLER_U_CLAMP | BGFX_SAMPLER_V_CLAMP);
    shadow_fb = bgfx::createFrameBuffer(1, &shadow_tex, true);
    overlay_tex = bgfx::createTexture2D(1, 1, false, 1, bgfx::TextureFormat::BGRA8);

    memset(meshes, 0, sizeof(meshes));
    for (int i = 0; i < JG_GPU_SLOTS; i++) {
        meshes[i].vb = BGFX_INVALID_HANDLE;
        meshes[i].diffuse = BGFX_INVALID_HANDLE;
        meshes[i].normal_map = BGFX_INVALID_HANDLE;
    }
    gpu_ready = 1;
    return 0;
}

extern "C" void jg_gpu_set_clear(double r, double g, double b, double a) {
    gpu_clear[0] = (float)r;
    gpu_clear[1] = (float)g;
    gpu_clear[2] = (float)b;
    gpu_clear[3] = (float)a;
}

extern "C" void jg_gpu_set_camera(const double *view, const double *proj, double ex, double ey, double ez) {
    mat_to_bgfx(gpu_view, view);
    mat_to_bgfx(gpu_proj, proj);
    gpu_eye[0] = (float)ex;
    gpu_eye[1] = (float)ey;
    gpu_eye[2] = (float)ez;
}

extern "C" void jg_gpu_set_light(double x, double y, double z, const double *light_view, const double *light_proj) {
    float lv[16];
    float lp[16];
    gpu_light[0] = (float)x;
    gpu_light[1] = (float)y;
    gpu_light[2] = (float)z;
    mat_to_bgfx(lv, light_view);
    mat_to_bgfx(lp, light_proj);
    mat_mul(gpu_light_vp, lp, lv);
}

extern "C" void jg_gpu_begin(int width, int height, int shadows, int occlusion, int shading) {
    (void)occlusion;
    if (!gpu_ready) return;
    if (width > 0 && height > 0 && (width != gpu_w || height != gpu_h)) {
        gpu_w = width;
        gpu_h = height;
        bgfx::SwapChain swap;
        swap.nwh = NULL;
        swap.width = (uint32_t)gpu_w;
        swap.height = (uint32_t)gpu_h;
        bgfx::reset(BGFX_RESET_NONE, &swap);
    }
    gpu_shadows = shadows;
    gpu_shading = shading;
    scene_drawn = 0;
}

extern "C" int jg_gpu_upload_mesh(int slot, const double *vertices, int vertex_count, const void *face_ptr, int face_count) {
    if (slot < 0 || slot >= JG_GPU_SLOTS || !vertices || vertex_count <= 0) return 0;
    GpuMesh *mesh = &meshes[slot];
    if (mesh->face_ptr == face_ptr && mesh->face_count == face_count && bgfx::isValid(mesh->vb)) return 1;
    if (bgfx::isValid(mesh->vb)) bgfx::destroy(mesh->vb);
    float *packed = (float *)malloc((size_t)vertex_count * 8 * sizeof(float));
    if (!packed) return 0;
    for (int i = 0; i < vertex_count * 8; i++) packed[i] = (float)vertices[i];
    const bgfx::Memory *mem = bgfx::copy(packed, (uint32_t)vertex_count * 8 * (uint32_t)sizeof(float));
    free(packed);
    mesh->vb = bgfx::createVertexBuffer(mem, mesh_layout);
    mesh->face_ptr = face_ptr;
    mesh->face_count = face_count;
    return bgfx::isValid(mesh->vb) ? 1 : 0;
}

extern "C" void jg_gpu_set_mesh_textures(int slot, void *diffuse, void *normal_map, void *specular) {
    (void)specular;
    if (slot < 0 || slot >= JG_GPU_SLOTS) return;
    GpuMesh *mesh = &meshes[slot];
    if (mesh->diffuse_ptr != diffuse) {
        if (bgfx::isValid(mesh->diffuse)) bgfx::destroy(mesh->diffuse);
        mesh->diffuse = upload_surface(diffuse);
        mesh->diffuse_ptr = diffuse;
    }
    if (mesh->normal_ptr != normal_map) {
        if (bgfx::isValid(mesh->normal_map)) bgfx::destroy(mesh->normal_map);
        mesh->normal_map = upload_surface(normal_map);
        mesh->normal_ptr = normal_map;
    }
}

extern "C" void jg_gpu_queue_model(int slot, const double *model) {
    if (pending_count >= JG_GPU_SLOTS || slot < 0 || slot >= JG_GPU_SLOTS) return;
    mat_to_bgfx(pending_model[pending_count], model);
    pending_slot[pending_count] = slot;
    pending_count += 1;
}

extern "C" void jg_gpu_queue_floor(double y, double half) {
    floor_on = 1;
    floor_y = (float)y;
    floor_half = (float)half;
}

static void ensure_floor(void) {
    float h = floor_half;
    float y = floor_y;
    float v[] = {
        -h, y, -h, 0, 1, 0, 0, 0,
         h, y, -h, 0, 1, 0, 1, 0,
         h, y,  h, 0, 1, 0, 1, 1,
        -h, y, -h, 0, 1, 0, 0, 0,
         h, y,  h, 0, 1, 0, 1, 1,
        -h, y,  h, 0, 1, 0, 0, 1,
    };
    if (bgfx::isValid(floor_vb)) bgfx::destroy(floor_vb);
    floor_vb = bgfx::createVertexBuffer(bgfx::copy(v, sizeof(v)), mesh_layout);
}

static void submit_mesh(bgfx::ViewId view, int slot, const float *model, int depth_only) {
    GpuMesh *mesh = &meshes[slot];
    if (!bgfx::isValid(mesh->vb)) return;
    bgfx::setTransform(model);
    bgfx::setVertexBuffer(0, mesh->vb);
    if (depth_only) {
        bgfx::setState(BGFX_STATE_WRITE_RGB | BGFX_STATE_WRITE_A | BGFX_STATE_WRITE_Z | BGFX_STATE_DEPTH_TEST_LESS | BGFX_STATE_CULL_CW);
        bgfx::submit(view, prog_depth);
        return;
    }
    float params[4] = {(float)gpu_shading, gpu_shadows ? 1.0f : 0.0f, bgfx::isValid(mesh->diffuse) ? 1.0f : 0.0f, bgfx::isValid(mesh->normal_map) ? 1.0f : 0.0f};
    bgfx::setUniform(u_model, model);
    bgfx::setUniform(u_light_vp, gpu_light_vp);
    bgfx::setUniform(u_light_pos, gpu_light);
    bgfx::setUniform(u_eye_pos, gpu_eye);
    bgfx::setUniform(u_params, params);
    bgfx::setTexture(0, s_diffuse, bgfx::isValid(mesh->diffuse) ? mesh->diffuse : white_tex);
    bgfx::setTexture(1, s_normal, bgfx::isValid(mesh->normal_map) ? mesh->normal_map : white_tex);
    bgfx::setTexture(2, s_shadow, shadow_tex);
    bgfx::setState(BGFX_STATE_WRITE_RGB | BGFX_STATE_WRITE_A | BGFX_STATE_WRITE_Z | BGFX_STATE_DEPTH_TEST_LESS | BGFX_STATE_CULL_CW);
    bgfx::submit(view, prog_scene);
}

extern "C" void jg_gpu_end(void) {
    if (!gpu_ready) return;
    uint32_t clear = ((uint32_t)(gpu_clear[0] * 255.0f) << 24)
        | ((uint32_t)(gpu_clear[1] * 255.0f) << 16)
        | ((uint32_t)(gpu_clear[2] * 255.0f) << 8)
        | 0xff;

    if (gpu_shadows) {
        bgfx::setViewFrameBuffer(0, shadow_fb);
        bgfx::setViewRect(0, 0, 0, 1024, 1024);
        bgfx::setViewClear(0, BGFX_CLEAR_COLOR | BGFX_CLEAR_DEPTH, 0xffffffff, 1.0f, 0);
        bgfx::setViewTransform(0, gpu_view, gpu_proj);
        float light_view[16];
        float light_proj[16];
        /* gpu_light_vp is proj*view. Split is unnecessary for depth: set identity view and light vp as proj. */
        bx::mtxIdentity(light_view);
        memcpy(light_proj, gpu_light_vp, sizeof(light_proj));
        bgfx::setViewTransform(0, light_view, light_proj);
        bgfx::touch(0);
        for (int i = 0; i < pending_count; i++) submit_mesh(0, pending_slot[i], pending_model[i], 1);
        if (floor_on) {
            ensure_floor();
            float ident[16];
            bx::mtxIdentity(ident);
            bgfx::setTransform(ident);
            bgfx::setVertexBuffer(0, floor_vb);
            bgfx::setState(BGFX_STATE_WRITE_RGB | BGFX_STATE_WRITE_A | BGFX_STATE_WRITE_Z | BGFX_STATE_DEPTH_TEST_LESS);
            bgfx::submit(0, prog_depth);
        }
    }

    bgfx::setViewFrameBuffer(1, BGFX_INVALID_HANDLE);
    bgfx::setViewRect(1, 0, 0, (uint16_t)gpu_w, (uint16_t)gpu_h);
    bgfx::setViewClear(1, BGFX_CLEAR_COLOR | BGFX_CLEAR_DEPTH, clear, 1.0f, 0);
    bgfx::setViewTransform(1, gpu_view, gpu_proj);
    bgfx::touch(1);
    for (int i = 0; i < pending_count; i++) submit_mesh(1, pending_slot[i], pending_model[i], 0);
    if (floor_on) {
        ensure_floor();
        float ident[16];
        bx::mtxIdentity(ident);
        float params[4] = {1.0f, gpu_shadows ? 1.0f : 0.0f, 0.0f, 0.0f};
        bgfx::setTransform(ident);
        bgfx::setVertexBuffer(0, floor_vb);
        bgfx::setUniform(u_model, ident);
        bgfx::setUniform(u_light_vp, gpu_light_vp);
        bgfx::setUniform(u_light_pos, gpu_light);
        bgfx::setUniform(u_eye_pos, gpu_eye);
        bgfx::setUniform(u_params, params);
        bgfx::setTexture(0, s_diffuse, white_tex);
        bgfx::setTexture(1, s_normal, white_tex);
        bgfx::setTexture(2, s_shadow, shadow_tex);
        bgfx::setState(BGFX_STATE_WRITE_RGB | BGFX_STATE_WRITE_A | BGFX_STATE_WRITE_Z | BGFX_STATE_DEPTH_TEST_LESS);
        bgfx::submit(1, prog_scene);
    }

    pending_count = 0;
    floor_on = 0;
    scene_drawn = 1;
}

extern "C" void jg_gpu_present(const void *pixels, int width, int height) {
    if (!gpu_ready) return;
    if (!scene_drawn) {
        bgfx::setViewRect(1, 0, 0, (uint16_t)gpu_w, (uint16_t)gpu_h);
        bgfx::setViewClear(1, BGFX_CLEAR_COLOR | BGFX_CLEAR_DEPTH, 0xff1c1412, 1.0f, 0);
        bgfx::touch(1);
    }
    if (pixels && width > 0 && height > 0) {
        if (bgfx::isValid(overlay_tex)) bgfx::destroy(overlay_tex);
        overlay_tex = bgfx::createTexture2D((uint16_t)width, (uint16_t)height, false, 1, bgfx::TextureFormat::BGRA8);
        bgfx::updateTexture2D(overlay_tex, 0, 0, 0, 0, (uint16_t)width, (uint16_t)height, bgfx::copy(pixels, (uint32_t)(width * height * 4)));

        bgfx::TransientVertexBuffer tvb;
        if (bgfx::getAvailTransientVertexBuffer(6, overlay_layout) < 6) {
            fprintf(stderr, "bgfx overlay buffer unavailable\n");
        } else {
            bgfx::allocTransientVertexBuffer(&tvb, 6, overlay_layout);
            float *v = (float *)tvb.data;
            float quad[] = {
                -1, -1, 0, 1,
                 1, -1, 1, 1,
                 1,  1, 1, 0,
                -1, -1, 0, 1,
                 1,  1, 1, 0,
                -1,  1, 0, 0,
            };
            memcpy(v, quad, sizeof(quad));
            float ident[16];
            bx::mtxIdentity(ident);
            bgfx::setViewRect(2, 0, 0, (uint16_t)gpu_w, (uint16_t)gpu_h);
            bgfx::setViewClear(2, BGFX_CLEAR_NONE, 0, 1.0f, 0);
            bgfx::setViewTransform(2, ident, ident);
            bgfx::setState(BGFX_STATE_WRITE_RGB | BGFX_STATE_WRITE_A | BGFX_STATE_BLEND_ALPHA);
            bgfx::setTexture(0, s_overlay, overlay_tex);
            bgfx::setVertexBuffer(0, &tvb);
            bgfx::submit(2, prog_overlay);
        }
    }
    bgfx::frame();
    scene_drawn = 0;
}

extern "C" void jg_gpu_release_mesh(int slot) {
    if (slot < 0 || slot >= JG_GPU_SLOTS) return;
    if (bgfx::isValid(meshes[slot].vb)) bgfx::destroy(meshes[slot].vb);
    if (bgfx::isValid(meshes[slot].diffuse)) bgfx::destroy(meshes[slot].diffuse);
    if (bgfx::isValid(meshes[slot].normal_map)) bgfx::destroy(meshes[slot].normal_map);
    memset(&meshes[slot], 0, sizeof(meshes[slot]));
    meshes[slot].vb = BGFX_INVALID_HANDLE;
    meshes[slot].diffuse = BGFX_INVALID_HANDLE;
    meshes[slot].normal_map = BGFX_INVALID_HANDLE;
}
