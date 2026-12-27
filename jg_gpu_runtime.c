#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __APPLE__
#define GL_SILENCE_DEPRECATION
#include <OpenGL/gl3.h>
#else
#include <GL/gl.h>
#endif

#include <SDL.h>

#define JG_GPU_SLOTS 16

typedef struct {
    GLuint vao;
    GLuint vbo;
    GLsizei vertex_count;
    GLuint diffuse;
    GLuint normal_map;
    GLuint specular;
    const void *face_ptr;
    int face_count;
    const void *diffuse_ptr;
    const void *normal_ptr;
    const void *specular_ptr;
} GpuMesh;

static SDL_Window *gpu_window = 0;
static SDL_GLContext gpu_context = 0;
static int gpu_w = 0;
static int gpu_h = 0;
static int gpu_ready = 0;
static int gpu_shadows = 0;
static int gpu_occlusion = 0;
static int gpu_shading = 1;
static float gpu_clear[4] = {0.07f, 0.08f, 0.11f, 1.0f};
static float gpu_eye[3] = {0, 0, 3};
static float gpu_light[3] = {1, 1, 1};
static float gpu_view[16];
static float gpu_proj[16];
static float gpu_light_vp[16];

static GLuint prog_scene = 0;
static GLuint prog_depth = 0;
static GLuint prog_post = 0;
static GLuint prog_overlay = 0;
static GLuint shadow_fbo = 0;
static GLuint shadow_tex = 0;
static GLuint scene_fbo = 0;
static GLuint scene_color = 0;
static GLuint scene_depth = 0;
static GLuint overlay_tex = 0;
static GLuint quad_vao = 0;
static GLuint quad_vbo = 0;
static GLuint floor_vao = 0;
static GLuint floor_vbo = 0;
static GpuMesh meshes[JG_GPU_SLOTS];

static const char *scene_vs =
    "#version 330 core\n"
    "layout(location=0) in vec3 aPos;\n"
    "layout(location=1) in vec3 aNrm;\n"
    "layout(location=2) in vec2 aUV;\n"
    "uniform mat4 uMVP;\n"
    "uniform mat4 uModel;\n"
    "uniform mat4 uLightVP;\n"
    "out vec3 vWorld;\n"
    "out vec3 vNrm;\n"
    "out vec2 vUV;\n"
    "out vec4 vLight;\n"
    "void main(){\n"
    "  vec4 world = uModel * vec4(aPos,1.0);\n"
    "  vWorld = world.xyz;\n"
    "  vNrm = mat3(uModel) * aNrm;\n"
    "  vUV = aUV;\n"
    "  vLight = uLightVP * world;\n"
    "  gl_Position = uMVP * vec4(aPos,1.0);\n"
    "}\n";

static const char *scene_fs =
    "#version 330 core\n"
    "in vec3 vWorld;\n"
    "in vec3 vNrm;\n"
    "in vec2 vUV;\n"
    "in vec4 vLight;\n"
    "uniform sampler2D uDiffuse;\n"
    "uniform sampler2D uNormal;\n"
    "uniform sampler2D uSpecular;\n"
    "uniform sampler2D uShadow;\n"
    "uniform int uHasDiffuse;\n"
    "uniform int uHasNormal;\n"
    "uniform int uHasSpecular;\n"
    "uniform int uShading;\n"
    "uniform int uShadows;\n"
    "uniform vec3 uLight;\n"
    "uniform vec3 uEye;\n"
    "out vec4 frag;\n"
    "void main(){\n"
    "  vec3 n = normalize(vNrm);\n"
    "  vec3 albedo = vec3(0.78);\n"
    "  if(uHasDiffuse==1 && uShading>=2) albedo = texture(uDiffuse, vUV).rgb;\n"
    "  if(uHasNormal==1 && uShading==3){\n"
    "    vec3 mapn = texture(uNormal, vUV).xyz * 2.0 - 1.0;\n"
    "    vec3 q1 = dFdx(vWorld);\n"
    "    vec3 q2 = dFdy(vWorld);\n"
    "    vec2 st1 = dFdx(vUV);\n"
    "    vec2 st2 = dFdy(vUV);\n"
    "    vec3 t = normalize(q1 * st2.t - q2 * st1.t);\n"
    "    vec3 b = normalize(-q1 * st2.s + q2 * st1.s);\n"
    "    n = normalize(mat3(t,b,n) * mapn);\n"
    "  }\n"
    "  vec3 l = normalize(uLight - vWorld);\n"
    "  vec3 v = normalize(uEye - vWorld);\n"
    "  float ndotl = max(dot(n,l), 0.0);\n"
    "  vec3 r = reflect(-l, n);\n"
    "  float spec = pow(max(dot(r,v), 0.0), 32.0);\n"
    "  if(uHasSpecular==1) spec = pow(max(dot(r,v), 0.0), 1.0 + texture(uSpecular, vUV).r * 255.0);\n"
    "  float shadow = 1.0;\n"
    "  if(uShadows==1){\n"
    "    vec3 lp = vLight.xyz / vLight.w;\n"
    "    lp = lp * 0.5 + 0.5;\n"
    "    if(lp.x>=0.0 && lp.x<=1.0 && lp.y>=0.0 && lp.y<=1.0){\n"
    "      float closest = texture(uShadow, lp.xy).r;\n"
    "      if(lp.z - 0.002 > closest) shadow = 0.35;\n"
    "    }\n"
    "  }\n"
    "  float intensity = 0.18 + shadow * (0.85 * ndotl + 0.35 * spec);\n"
    "  if(uShading==4){\n"
    "    if(intensity>0.85) intensity=1.0;\n"
    "    else if(intensity>0.55) intensity=0.66;\n"
    "    else if(intensity>0.30) intensity=0.40;\n"
    "    else intensity=0.22;\n"
    "  }\n"
    "  if(uShading==0){\n"
    "    intensity = 0.18 + shadow * 0.85 * ndotl;\n"
    "  }\n"
    "  frag = vec4(albedo * intensity, 1.0);\n"
    "}\n";

static const char *depth_vs =
    "#version 330 core\n"
    "layout(location=0) in vec3 aPos;\n"
    "uniform mat4 uMVP;\n"
    "void main(){ gl_Position = uMVP * vec4(aPos,1.0); }\n";

static const char *depth_fs =
    "#version 330 core\n"
    "void main(){}\n";

static const char *post_vs =
    "#version 330 core\n"
    "layout(location=0) in vec2 aPos;\n"
    "out vec2 vUV;\n"
    "void main(){ vUV = aPos * 0.5 + 0.5; gl_Position = vec4(aPos, 0.0, 1.0); }\n";

static const char *post_fs =
    "#version 330 core\n"
    "in vec2 vUV;\n"
    "uniform sampler2D uColor;\n"
    "uniform sampler2D uDepth;\n"
    "uniform int uOcclusion;\n"
    "uniform int uToon;\n"
    "uniform vec2 uTexel;\n"
    "out vec4 frag;\n"
    "void main(){\n"
    "  vec3 color = texture(uColor, vUV).rgb;\n"
    "  float z = texture(uDepth, vUV).r;\n"
    "  if(uOcclusion==1 && z < 0.999){\n"
    "    float blocked = 0.0;\n"
    "    float samples = 0.0;\n"
    "    for(int y=-2; y<=2; y++){\n"
    "      for(int x=-2; x<=2; x++){\n"
    "        if(x==0 && y==0) continue;\n"
    "        float nz = texture(uDepth, vUV + vec2(x,y) * uTexel * 3.0).r;\n"
    "        samples += 1.0;\n"
    "        if(nz + 0.002 < z) blocked += 1.0;\n"
    "      }\n"
    "    }\n"
    "    color *= 1.0 - 0.55 * blocked / samples;\n"
    "  }\n"
    "  if(uToon==1){\n"
    "    float z00 = texture(uDepth, vUV + vec2(-1.0,-1.0)*uTexel).r;\n"
    "    float z02 = texture(uDepth, vUV + vec2( 1.0,-1.0)*uTexel).r;\n"
    "    float z10 = texture(uDepth, vUV + vec2(-1.0, 0.0)*uTexel).r;\n"
    "    float z12 = texture(uDepth, vUV + vec2( 1.0, 0.0)*uTexel).r;\n"
    "    float z20 = texture(uDepth, vUV + vec2(-1.0, 1.0)*uTexel).r;\n"
    "    float z22 = texture(uDepth, vUV + vec2( 1.0, 1.0)*uTexel).r;\n"
    "    float z01 = texture(uDepth, vUV + vec2( 0.0,-1.0)*uTexel).r;\n"
    "    float z21 = texture(uDepth, vUV + vec2( 0.0, 1.0)*uTexel).r;\n"
    "    float gx = -z00 + z02 - 2.0*z10 + 2.0*z12 - z20 + z22;\n"
    "    float gy = -z00 - 2.0*z01 - z02 + z20 + 2.0*z21 + z22;\n"
    "    if(length(vec2(gx,gy)) > 0.01) color = vec3(0.03);\n"
    "  }\n"
    "  frag = vec4(color, 1.0);\n"
    "}\n";

static const char *overlay_fs =
    "#version 330 core\n"
    "in vec2 vUV;\n"
    "uniform sampler2D uOverlay;\n"
    "out vec4 frag;\n"
    "void main(){\n"
    "  vec4 c = texture(uOverlay, vec2(vUV.x, 1.0 - vUV.y));\n"
    "  if(c.a < 0.01) discard;\n"
    "  frag = c;\n"
    "}\n";

static GLuint compile_shader(GLenum type, const char *src) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &src, 0);
    glCompileShader(shader);
    GLint ok = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[512];
        glGetShaderInfoLog(shader, 512, 0, log);
        fprintf(stderr, "gpu shader: %s\n", log);
    }
    return shader;
}

static GLuint link_program(const char *vs, const char *fs) {
    GLuint program = glCreateProgram();
    GLuint v = compile_shader(GL_VERTEX_SHADER, vs);
    GLuint f = compile_shader(GL_FRAGMENT_SHADER, fs);
    glAttachShader(program, v);
    glAttachShader(program, f);
    glLinkProgram(program);
    GLint ok = 0;
    glGetProgramiv(program, GL_LINK_STATUS, &ok);
    if (!ok) {
        char log[512];
        glGetProgramInfoLog(program, 512, 0, log);
        fprintf(stderr, "gpu program: %s\n", log);
    }
    glDeleteShader(v);
    glDeleteShader(f);
    return program;
}

static void mat_to_gl(float *out, const double *m) {
    for (int r = 0; r < 4; r++) {
        for (int c = 0; c < 4; c++) {
            out[c * 4 + r] = (float)m[r * 4 + c];
        }
    }
}

static void mat_mul_gl(float *out, const float *a, const float *b) {
    float tmp[16];
    for (int c = 0; c < 4; c++) {
        for (int r = 0; r < 4; r++) {
            tmp[c * 4 + r] =
                a[0 * 4 + r] * b[c * 4 + 0] +
                a[1 * 4 + r] * b[c * 4 + 1] +
                a[2 * 4 + r] * b[c * 4 + 2] +
                a[3 * 4 + r] * b[c * 4 + 3];
        }
    }
    memcpy(out, tmp, sizeof(tmp));
}

static GLuint upload_surface_texture(void *surface_ptr) {
    SDL_Surface *surface = (SDL_Surface *)surface_ptr;
    if (surface == 0 || surface->pixels == 0 || surface->w <= 0 || surface->h <= 0) return 0;
    GLuint tex = 0;
    glGenTextures(1, &tex);
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
    glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
    /* Surfaces are converted to ARGB8888. On little-endian that is BGRA bytes. */
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, surface->w, surface->h, 0, GL_BGRA, GL_UNSIGNED_BYTE, surface->pixels);
    return tex;
}

static void destroy_mesh(GpuMesh *mesh) {
    if (mesh->vbo) glDeleteBuffers(1, &mesh->vbo);
    if (mesh->vao) glDeleteVertexArrays(1, &mesh->vao);
    if (mesh->diffuse) glDeleteTextures(1, &mesh->diffuse);
    if (mesh->normal_map) glDeleteTextures(1, &mesh->normal_map);
    if (mesh->specular) glDeleteTextures(1, &mesh->specular);
    memset(mesh, 0, sizeof(*mesh));
}

static void ensure_targets(int w, int h) {
    if (w == gpu_w && h == gpu_h && scene_fbo != 0) return;
    gpu_w = w;
    gpu_h = h;
    if (scene_fbo) glDeleteFramebuffers(1, &scene_fbo);
    if (scene_color) glDeleteTextures(1, &scene_color);
    if (scene_depth) glDeleteTextures(1, &scene_depth);
    glGenTextures(1, &scene_color);
    glBindTexture(GL_TEXTURE_2D, scene_color);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, 0);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glGenTextures(1, &scene_depth);
    glBindTexture(GL_TEXTURE_2D, scene_depth);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT24, w, h, 0, GL_DEPTH_COMPONENT, GL_FLOAT, 0);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glGenFramebuffers(1, &scene_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, scene_fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, scene_color, 0);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, scene_depth, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
}

int jg_gpu_init(void *window) {
    gpu_window = (SDL_Window *)window;
    gpu_context = SDL_GL_CreateContext(gpu_window);
    if (gpu_context == 0) {
        fprintf(stderr, "gpu context: %s\n", SDL_GetError());
        return -1;
    }
    SDL_GL_MakeCurrent(gpu_window, gpu_context);
    SDL_GL_SetSwapInterval(0);
    prog_scene = link_program(scene_vs, scene_fs);
    prog_depth = link_program(depth_vs, depth_fs);
    prog_post = link_program(post_vs, post_fs);
    prog_overlay = link_program(post_vs, overlay_fs);

    float quad[] = {-1,-1, 1,-1, -1,1, 1,1};
    glGenVertexArrays(1, &quad_vao);
    glGenBuffers(1, &quad_vbo);
    glBindVertexArray(quad_vao);
    glBindBuffer(GL_ARRAY_BUFFER, quad_vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(quad), quad, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, 0);

    glGenTextures(1, &shadow_tex);
    glBindTexture(GL_TEXTURE_2D, shadow_tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT24, 1024, 1024, 0, GL_DEPTH_COMPONENT, GL_FLOAT, 0);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glGenFramebuffers(1, &shadow_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, shadow_fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_TEXTURE_2D, shadow_tex, 0);
    glDrawBuffer(GL_NONE);
    glReadBuffer(GL_NONE);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);

    glGenTextures(1, &overlay_tex);
    memset(meshes, 0, sizeof(meshes));
    gpu_ready = 1;
    return 0;
}

void jg_gpu_set_clear(double r, double g, double b, double a) {
    gpu_clear[0] = (float)r;
    gpu_clear[1] = (float)g;
    gpu_clear[2] = (float)b;
    gpu_clear[3] = (float)a;
}

void jg_gpu_set_camera(const double *view, const double *proj, double ex, double ey, double ez) {
    mat_to_gl(gpu_view, view);
    mat_to_gl(gpu_proj, proj);
    gpu_eye[0] = (float)ex;
    gpu_eye[1] = (float)ey;
    gpu_eye[2] = (float)ez;
}

void jg_gpu_set_light(double x, double y, double z, const double *light_view, const double *light_proj) {
    float lv[16];
    float lp[16];
    gpu_light[0] = (float)x;
    gpu_light[1] = (float)y;
    gpu_light[2] = (float)z;
    mat_to_gl(lv, light_view);
    mat_to_gl(lp, light_proj);
    mat_mul_gl(gpu_light_vp, lp, lv);
}

void jg_gpu_begin(int width, int height, int shadows, int occlusion, int shading) {
    if (!gpu_ready) return;
    int dw = width;
    int dh = height;
    SDL_GL_GetDrawableSize(gpu_window, &dw, &dh);
    ensure_targets(dw, dh);
    gpu_shadows = shadows;
    gpu_occlusion = occlusion;
    gpu_shading = shading;
}

int jg_gpu_upload_mesh(int slot, const double *vertices, int vertex_count, const void *face_ptr, int face_count) {
    if (slot < 0 || slot >= JG_GPU_SLOTS || vertices == 0 || vertex_count <= 0) return 0;
    GpuMesh *mesh = &meshes[slot];
    if (mesh->face_ptr == face_ptr && mesh->face_count == face_count && mesh->vao != 0) return 1;
    if (mesh->vao) {
        glDeleteBuffers(1, &mesh->vbo);
        glDeleteVertexArrays(1, &mesh->vao);
        mesh->vao = 0;
        mesh->vbo = 0;
    }
    glGenVertexArrays(1, &mesh->vao);
    glGenBuffers(1, &mesh->vbo);
    glBindVertexArray(mesh->vao);
    glBindBuffer(GL_ARRAY_BUFFER, mesh->vbo);
    float *packed = (float *)malloc((size_t)vertex_count * 8 * sizeof(float));
    if (packed == 0) return 0;
    for (int i = 0; i < vertex_count * 8; i++) packed[i] = (float)vertices[i];
    glBufferData(GL_ARRAY_BUFFER, (GLsizeiptr)vertex_count * 8 * (GLsizeiptr)sizeof(float), packed, GL_STATIC_DRAW);
    free(packed);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)(3 * sizeof(float)));
    glEnableVertexAttribArray(2);
    glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)(6 * sizeof(float)));
    mesh->vertex_count = vertex_count;
    mesh->face_ptr = face_ptr;
    mesh->face_count = face_count;
    return 1;
}

void jg_gpu_set_mesh_textures(int slot, void *diffuse, void *normal_map, void *specular) {
    if (slot < 0 || slot >= JG_GPU_SLOTS) return;
    GpuMesh *mesh = &meshes[slot];
    if (mesh->diffuse_ptr != diffuse) {
        if (mesh->diffuse) glDeleteTextures(1, &mesh->diffuse);
        mesh->diffuse = upload_surface_texture(diffuse);
        mesh->diffuse_ptr = diffuse;
    }
    if (mesh->normal_ptr != normal_map) {
        if (mesh->normal_map) glDeleteTextures(1, &mesh->normal_map);
        mesh->normal_map = upload_surface_texture(normal_map);
        mesh->normal_ptr = normal_map;
    }
    if (mesh->specular_ptr != specular) {
        if (mesh->specular) glDeleteTextures(1, &mesh->specular);
        mesh->specular = upload_surface_texture(specular);
        mesh->specular_ptr = specular;
    }
}

static void draw_mesh_depth(int slot, const float *model) {
    GpuMesh *mesh = &meshes[slot];
    if (mesh->vao == 0) return;
    float mvp[16];
    float mv[16];
    mat_mul_gl(mv, gpu_light_vp, model);
    memcpy(mvp, mv, sizeof(mvp));
    glUseProgram(prog_depth);
    glUniformMatrix4fv(glGetUniformLocation(prog_depth, "uMVP"), 1, GL_FALSE, mvp);
    glBindVertexArray(mesh->vao);
    glDrawArrays(GL_TRIANGLES, 0, mesh->vertex_count);
}

static void draw_mesh_scene(int slot, const float *model) {
    GpuMesh *mesh = &meshes[slot];
    if (mesh->vao == 0) return;
    float mv[16];
    float mvp[16];
    mat_mul_gl(mv, gpu_view, model);
    mat_mul_gl(mvp, gpu_proj, mv);
    glUseProgram(prog_scene);
    glUniformMatrix4fv(glGetUniformLocation(prog_scene, "uMVP"), 1, GL_FALSE, mvp);
    glUniformMatrix4fv(glGetUniformLocation(prog_scene, "uModel"), 1, GL_FALSE, model);
    glUniformMatrix4fv(glGetUniformLocation(prog_scene, "uLightVP"), 1, GL_FALSE, gpu_light_vp);
    glUniform1i(glGetUniformLocation(prog_scene, "uShading"), gpu_shading);
    glUniform1i(glGetUniformLocation(prog_scene, "uShadows"), gpu_shadows);
    glUniform3fv(glGetUniformLocation(prog_scene, "uLight"), 1, gpu_light);
    glUniform3fv(glGetUniformLocation(prog_scene, "uEye"), 1, gpu_eye);
    glUniform1i(glGetUniformLocation(prog_scene, "uHasDiffuse"), mesh->diffuse ? 1 : 0);
    glUniform1i(glGetUniformLocation(prog_scene, "uHasNormal"), mesh->normal_map ? 1 : 0);
    glUniform1i(glGetUniformLocation(prog_scene, "uHasSpecular"), mesh->specular ? 1 : 0);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, mesh->diffuse);
    glUniform1i(glGetUniformLocation(prog_scene, "uDiffuse"), 0);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, mesh->normal_map);
    glUniform1i(glGetUniformLocation(prog_scene, "uNormal"), 1);
    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_2D, mesh->specular);
    glUniform1i(glGetUniformLocation(prog_scene, "uSpecular"), 2);
    glActiveTexture(GL_TEXTURE3);
    glBindTexture(GL_TEXTURE_2D, shadow_tex);
    glUniform1i(glGetUniformLocation(prog_scene, "uShadow"), 3);
    glBindVertexArray(mesh->vao);
    glDrawArrays(GL_TRIANGLES, 0, mesh->vertex_count);
}

static float pending_model[JG_GPU_SLOTS][16];
static int pending_slot[JG_GPU_SLOTS];
static int pending_count = 0;
static int floor_on = 0;
static float floor_y = -1.0f;
static float floor_half = 4.0f;

void jg_gpu_queue_model(int slot, const double *model) {
    if (pending_count >= JG_GPU_SLOTS || slot < 0 || slot >= JG_GPU_SLOTS) return;
    mat_to_gl(pending_model[pending_count], model);
    pending_slot[pending_count] = slot;
    pending_count += 1;
}

void jg_gpu_queue_floor(double y, double half) {
    floor_on = 1;
    floor_y = (float)y;
    floor_half = (float)half;
}

static void ensure_floor(void) {
    float h = floor_half;
    float y = floor_y;
    float v[] = {
        -h,y,-h, 0,1,0, 0,0,
         h,y,-h, 0,1,0, 1,0,
         h,y, h, 0,1,0, 1,1,
        -h,y,-h, 0,1,0, 0,0,
         h,y, h, 0,1,0, 1,1,
        -h,y, h, 0,1,0, 0,1,
    };
    if (floor_vao == 0) {
        glGenVertexArrays(1, &floor_vao);
        glGenBuffers(1, &floor_vbo);
    }
    glBindVertexArray(floor_vao);
    glBindBuffer(GL_ARRAY_BUFFER, floor_vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof(v), v, GL_DYNAMIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)(3 * sizeof(float)));
    glEnableVertexAttribArray(2);
    glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, 8 * sizeof(float), (void *)(6 * sizeof(float)));
}

static void draw_floor_depth(void) {
    float ident[16] = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
    ensure_floor();
    glUseProgram(prog_depth);
    glUniformMatrix4fv(glGetUniformLocation(prog_depth, "uMVP"), 1, GL_FALSE, gpu_light_vp);
    (void)ident;
    glBindVertexArray(floor_vao);
    glDrawArrays(GL_TRIANGLES, 0, 6);
}

static void draw_floor_scene(void) {
    float mvp[16];
    float ident[16] = {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1};
    ensure_floor();
    mat_mul_gl(mvp, gpu_proj, gpu_view);
    glUseProgram(prog_scene);
    glUniformMatrix4fv(glGetUniformLocation(prog_scene, "uMVP"), 1, GL_FALSE, mvp);
    glUniformMatrix4fv(glGetUniformLocation(prog_scene, "uModel"), 1, GL_FALSE, ident);
    glUniformMatrix4fv(glGetUniformLocation(prog_scene, "uLightVP"), 1, GL_FALSE, gpu_light_vp);
    glUniform1i(glGetUniformLocation(prog_scene, "uShading"), 1);
    glUniform1i(glGetUniformLocation(prog_scene, "uShadows"), gpu_shadows);
    glUniform3fv(glGetUniformLocation(prog_scene, "uLight"), 1, gpu_light);
    glUniform3fv(glGetUniformLocation(prog_scene, "uEye"), 1, gpu_eye);
    glUniform1i(glGetUniformLocation(prog_scene, "uHasDiffuse"), 0);
    glUniform1i(glGetUniformLocation(prog_scene, "uHasNormal"), 0);
    glUniform1i(glGetUniformLocation(prog_scene, "uHasSpecular"), 0);
    glActiveTexture(GL_TEXTURE3);
    glBindTexture(GL_TEXTURE_2D, shadow_tex);
    glUniform1i(glGetUniformLocation(prog_scene, "uShadow"), 3);
    glBindVertexArray(floor_vao);
    glDrawArrays(GL_TRIANGLES, 0, 6);
}

void jg_gpu_end(void) {
    if (!gpu_ready) return;
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LESS);
    glEnable(GL_CULL_FACE);
    glCullFace(GL_BACK);
    glFrontFace(GL_CCW);

    if (gpu_shadows) {
        glBindFramebuffer(GL_FRAMEBUFFER, shadow_fbo);
        glViewport(0, 0, 1024, 1024);
        glClear(GL_DEPTH_BUFFER_BIT);
        for (int i = 0; i < pending_count; i++) draw_mesh_depth(pending_slot[i], pending_model[i]);
        if (floor_on) {
        glDisable(GL_CULL_FACE);
        draw_floor_depth();
        glEnable(GL_CULL_FACE);
    }
    }

    glBindFramebuffer(GL_FRAMEBUFFER, scene_fbo);
    glViewport(0, 0, gpu_w, gpu_h);
    glClearColor(gpu_clear[0], gpu_clear[1], gpu_clear[2], 1.0f);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    for (int i = 0; i < pending_count; i++) draw_mesh_scene(pending_slot[i], pending_model[i]);
    if (floor_on) {
        glDisable(GL_CULL_FACE);
        draw_floor_scene();
        glEnable(GL_CULL_FACE);
    }

    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, gpu_w, gpu_h);
    glDisable(GL_DEPTH_TEST);
    glDisable(GL_CULL_FACE);
    glUseProgram(prog_post);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, scene_color);
    glUniform1i(glGetUniformLocation(prog_post, "uColor"), 0);
    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, scene_depth);
    glUniform1i(glGetUniformLocation(prog_post, "uDepth"), 1);
    glUniform1i(glGetUniformLocation(prog_post, "uOcclusion"), gpu_occlusion);
    glUniform1i(glGetUniformLocation(prog_post, "uToon"), gpu_shading == 4 ? 1 : 0);
    glUniform2f(glGetUniformLocation(prog_post, "uTexel"), 1.0f / (float)gpu_w, 1.0f / (float)gpu_h);
    glBindVertexArray(quad_vao);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);

    pending_count = 0;
    floor_on = 0;
}

void jg_gpu_present(const void *pixels, int width, int height) {
    if (!gpu_ready) return;
    if (pixels != 0 && width > 0 && height > 0) {
        glBindTexture(GL_TEXTURE_2D, overlay_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_BGRA, GL_UNSIGNED_BYTE, pixels);
        glEnable(GL_BLEND);
        glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        glUseProgram(prog_overlay);
        glActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, overlay_tex);
        glUniform1i(glGetUniformLocation(prog_overlay, "uOverlay"), 0);
        glBindVertexArray(quad_vao);
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
        glDisable(GL_BLEND);
    }
    SDL_GL_SwapWindow(gpu_window);
}

void jg_gpu_release_mesh(int slot) {
    if (slot < 0 || slot >= JG_GPU_SLOTS) return;
    destroy_mesh(&meshes[slot]);
}
