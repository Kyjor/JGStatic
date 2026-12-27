const RENDER3D_QUEUE_CAP = Int32(16)
const JG_SHADE_FLAT = Int32(0)
const JG_SHADE_PHONG = Int32(1)
const JG_SHADE_TEXTURED = Int32(2)
const JG_SHADE_NORMAL = Int32(3)
const JG_SHADE_TOON = Int32(4)

struct Render3D
    queue::Ptr{Int32}
    queue_count::Int32
    width::Int32
    height::Int32
    eye_x::Float64
    eye_y::Float64
    eye_z::Float64
    center_x::Float64
    center_y::Float64
    center_z::Float64
    up_x::Float64
    up_y::Float64
    up_z::Float64
    light_x::Float64
    light_y::Float64
    light_z::Float64
    shading::Int32
    shadows::Int32
    occlusion::Int32
    floor_on::Int32
    floor_y::Float64
    floor_half::Float64
    view::Ptr{Float64}
    proj::Ptr{Float64}
    model_m::Ptr{Float64}
    light_view::Ptr{Float64}
    light_proj::Ptr{Float64}
end

function render3d_slot(do_set::Int32, value::UInt64)::UInt64
    return Base.llvmcall(("""
        @g_render3d = global i64 0
        define i64 @main(i32 %do_set, i64 %value) {
        entry:
            %set = icmp ne i32 %do_set, 0
            br i1 %set, label %write, label %read
        write:
            store i64 %value, i64* @g_render3d
            ret i64 %value
        read:
            %v = load i64, i64* @g_render3d
            ret i64 %v
        }
    """, "main"), UInt64, Tuple{Int32, UInt64}, do_set, value)
end

function llvm_set_render3d(state::Ptr{Render3D})
    handle::UInt64 = reinterpret(UInt64, state)
    Base.llvmcall(("""
        declare i64 @render3d_slot(i32, i64) nounwind
        define void @main(i64 %value) {
        entry:
            call i64 @render3d_slot(i32 1, i64 %value)
            ret void
        }
    """, "main"), Cvoid, Tuple{UInt64}, handle)
    return
end

function llvm_get_render3d()::Ptr{Render3D}
    handle::UInt64 = Base.llvmcall(("""
        declare i64 @render3d_slot(i32, i64) nounwind
        define i64 @main() {
        entry:
            %r = call i64 @render3d_slot(i32 0, i64 0)
            ret i64 %r
        }
    """, "main"), UInt64, Tuple{},)
    return reinterpret(Ptr{Render3D}, handle)
end

function llvm_jg_gpu_init(window::Ptr{Cvoid})::Int32
    return Base.llvmcall(("""
        declare i32 @jg_gpu_init(i8*) nounwind
        define i32 @main(i8* %window) {
        entry:
            %r = call i32 @jg_gpu_init(i8* %window)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Ptr{Cvoid}}, window)
end

function llvm_jg_gpu_present(pixels::Ptr{Cvoid}, width::Int32, height::Int32)
    Base.llvmcall(("""
        declare void @jg_gpu_present(i8*, i32, i32) nounwind
        define void @main(i8* %pixels, i32 %w, i32 %h) {
        entry:
            call void @jg_gpu_present(i8* %pixels, i32 %w, i32 %h)
            ret void
        }
    """, "main"), Cvoid, Tuple{Ptr{Cvoid}, Int32, Int32}, pixels, width, height)
    return
end

function llvm_jg_gpu_set_clear(r::Float64, g::Float64, b::Float64, a::Float64)
    Base.llvmcall(("""
        declare void @jg_gpu_set_clear(double, double, double, double) nounwind
        define void @main(double %r, double %g, double %b, double %a) {
        entry:
            call void @jg_gpu_set_clear(double %r, double %g, double %b, double %a)
            ret void
        }
    """, "main"), Cvoid, Tuple{Float64, Float64, Float64, Float64}, r, g, b, a)
    return
end

function llvm_jg_gpu_set_camera(view::Ptr{Float64}, proj::Ptr{Float64}, ex::Float64, ey::Float64, ez::Float64)
    Base.llvmcall(("""
        declare void @jg_gpu_set_camera(i8*, i8*, double, double, double) nounwind
        define void @main(i8* %view, i8* %proj, double %ex, double %ey, double %ez) {
        entry:
            call void @jg_gpu_set_camera(i8* %view, i8* %proj, double %ex, double %ey, double %ez)
            ret void
        }
    """, "main"), Cvoid, Tuple{Ptr{Float64}, Ptr{Float64}, Float64, Float64, Float64}, view, proj, ex, ey, ez)
    return
end

function llvm_jg_gpu_set_light(x::Float64, y::Float64, z::Float64, view::Ptr{Float64}, proj::Ptr{Float64})
    Base.llvmcall(("""
        declare void @jg_gpu_set_light(double, double, double, i8*, i8*) nounwind
        define void @main(double %x, double %y, double %z, i8* %view, i8* %proj) {
        entry:
            call void @jg_gpu_set_light(double %x, double %y, double %z, i8* %view, i8* %proj)
            ret void
        }
    """, "main"), Cvoid, Tuple{Float64, Float64, Float64, Ptr{Float64}, Ptr{Float64}}, x, y, z, view, proj)
    return
end

function llvm_jg_gpu_begin(width::Int32, height::Int32, shadows::Int32, occlusion::Int32, shading::Int32)
    Base.llvmcall(("""
        declare void @jg_gpu_begin(i32, i32, i32, i32, i32) nounwind
        define void @main(i32 %w, i32 %h, i32 %s, i32 %o, i32 %m) {
        entry:
            call void @jg_gpu_begin(i32 %w, i32 %h, i32 %s, i32 %o, i32 %m)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32, Int32, Int32, Int32}, width, height, shadows, occlusion, shading)
    return
end

function llvm_jg_gpu_upload_mesh(slot::Int32, vertices::Ptr{Float64}, vertex_count::Int32, face_ptr::Ptr{Cvoid}, face_count::Int32)::Int32
    return Base.llvmcall(("""
        declare i32 @jg_gpu_upload_mesh(i32, i8*, i32, i8*, i32) nounwind
        define i32 @main(i32 %slot, i8* %v, i32 %n, i8* %f, i32 %fc) {
        entry:
            %r = call i32 @jg_gpu_upload_mesh(i32 %slot, i8* %v, i32 %n, i8* %f, i32 %fc)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Int32, Ptr{Float64}, Int32, Ptr{Cvoid}, Int32}, slot, vertices, vertex_count, face_ptr, face_count)
end

function llvm_jg_gpu_set_mesh_textures(slot::Int32, diffuse::Ptr{Cvoid}, normal_map::Ptr{Cvoid}, specular::Ptr{Cvoid})
    Base.llvmcall(("""
        declare void @jg_gpu_set_mesh_textures(i32, i8*, i8*, i8*) nounwind
        define void @main(i32 %slot, i8* %d, i8* %n, i8* %s) {
        entry:
            call void @jg_gpu_set_mesh_textures(i32 %slot, i8* %d, i8* %n, i8* %s)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}}, slot, diffuse, normal_map, specular)
    return
end

function llvm_jg_gpu_queue_model(slot::Int32, model::Ptr{Float64})
    Base.llvmcall(("""
        declare void @jg_gpu_queue_model(i32, i8*) nounwind
        define void @main(i32 %slot, i8* %model) {
        entry:
            call void @jg_gpu_queue_model(i32 %slot, i8* %model)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Ptr{Float64}}, slot, model)
    return
end

function llvm_jg_gpu_queue_floor(y::Float64, half::Float64)
    Base.llvmcall(("""
        declare void @jg_gpu_queue_floor(double, double) nounwind
        define void @main(double %y, double %half) {
        entry:
            call void @jg_gpu_queue_floor(double %y, double %half)
            ret void
        }
    """, "main"), Cvoid, Tuple{Float64, Float64}, y, half)
    return
end

function llvm_jg_gpu_end()
    Base.llvmcall(("""
        declare void @jg_gpu_end() nounwind
        define void @main() {
        entry:
            call void @jg_gpu_end()
            ret void
        }
    """, "main"), Cvoid, Tuple{})
    return
end

@inline function mat_ptr(base::Ptr{Float64}, index::Int32)::Ptr{Float64}
    return base + Int(index) * 8
end

@inline function f64_vert_at(base::Ptr{Float64}, index::Int32)::Ptr{Float64}
    return base + Int(index) * 8
end

@inline function i32_at(base::Ptr{Int32}, index::Int32)::Ptr{Int32}
    return base + Int(index) * 4
end

function mat_identity(m::Ptr{Float64})
    i::Int32 = Int32(0)
    while i < Int32(16)
        unsafe_store!(mat_ptr(m, i), 0.0)
        i += Int32(1)
    end
    unsafe_store!(mat_ptr(m, Int32(0)), 1.0)
    unsafe_store!(mat_ptr(m, Int32(5)), 1.0)
    unsafe_store!(mat_ptr(m, Int32(10)), 1.0)
    unsafe_store!(mat_ptr(m, Int32(15)), 1.0)
    return
end

function render3d_state()::Ptr{Render3D}
    state::Ptr{Render3D} = llvm_get_render3d()
    if state != Ptr{Render3D}(C_NULL)
        return state
    end
    state = Ptr{Render3D}(wasm_malloc(UInt32(sizeof(Render3D))))
    if state == Ptr{Render3D}(C_NULL)
        return state
    end
    queue::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(RENDER3D_QUEUE_CAP % UInt32) * UInt32(4)))
    mats::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(128 * 5)))
    if queue == Ptr{Int32}(C_NULL) || mats == Ptr{Float64}(C_NULL)
        return Ptr{Render3D}(C_NULL)
    end
    unsafe_store!(state, Render3D(
        queue, Int32(0),
        Int32(0), Int32(0),
        0.0, 0.0, 3.0,
        0.0, 0.0, 0.0,
        0.0, 1.0, 0.0,
        1.0, 1.0, 1.0,
        JG_SHADE_PHONG, Int32(1), Int32(1),
        Int32(0), -1.0, 4.0,
        mats,
        mat_ptr(mats, Int32(16)),
        mat_ptr(mats, Int32(32)),
        mat_ptr(mats, Int32(48)),
        mat_ptr(mats, Int32(64)),
    ))
    llvm_set_render3d(state)
    return state
end

function render3d_lookat_matrix(out::Ptr{Float64}, state::Ptr{Render3D}, ex::Float64, ey::Float64, ez::Float64, cx::Float64, cy::Float64, cz::Float64)
    nx::Float64 = ex - cx
    ny::Float64 = ey - cy
    nz::Float64 = ez - cz
    nlen::Float64 = llvm_sqrt(nx * nx + ny * ny + nz * nz)
    if nlen < 1.0e-8
        nlen = 1.0
    end
    nx /= nlen
    ny /= nlen
    nz /= nlen
    lx::Float64 = state.up_y * nz - state.up_z * ny
    ly::Float64 = state.up_z * nx - state.up_x * nz
    lz::Float64 = state.up_x * ny - state.up_y * nx
    llen::Float64 = llvm_sqrt(lx * lx + ly * ly + lz * lz)
    if llen < 1.0e-8
        llen = 1.0
    end
    lx /= llen
    ly /= llen
    lz /= llen
    mx::Float64 = ny * lz - nz * ly
    my::Float64 = nz * lx - nx * lz
    mz::Float64 = nx * ly - ny * lx
    mat_identity(out)
    unsafe_store!(mat_ptr(out, Int32(0)), lx)
    unsafe_store!(mat_ptr(out, Int32(1)), ly)
    unsafe_store!(mat_ptr(out, Int32(2)), lz)
    unsafe_store!(mat_ptr(out, Int32(3)), -(lx * ex + ly * ey + lz * ez))
    unsafe_store!(mat_ptr(out, Int32(4)), mx)
    unsafe_store!(mat_ptr(out, Int32(5)), my)
    unsafe_store!(mat_ptr(out, Int32(6)), mz)
    unsafe_store!(mat_ptr(out, Int32(7)), -(mx * ex + my * ey + mz * ez))
    unsafe_store!(mat_ptr(out, Int32(8)), nx)
    unsafe_store!(mat_ptr(out, Int32(9)), ny)
    unsafe_store!(mat_ptr(out, Int32(10)), nz)
    unsafe_store!(mat_ptr(out, Int32(11)), -(nx * ex + ny * ey + nz * ez))
    return
end

function render3d_build_perspective(out::Ptr{Float64}, state::Ptr{Render3D}, focal::Float64)
    mat_identity(out)
    aspect::Float64 = 1.0
    if state.height > Int32(0)
        aspect = Float64(state.width) / Float64(state.height)
    end
    if focal < 0.1
        focal = 0.1
    end
    f::Float64 = 1.0 / 0.5773502691896257
    near::Float64 = 0.1
    far::Float64 = focal * 8.0 + 16.0
    unsafe_store!(mat_ptr(out, Int32(0)), f / aspect)
    unsafe_store!(mat_ptr(out, Int32(5)), f)
    unsafe_store!(mat_ptr(out, Int32(10)), (far + near) / (near - far))
    unsafe_store!(mat_ptr(out, Int32(11)), (2.0 * far * near) / (near - far))
    unsafe_store!(mat_ptr(out, Int32(14)), -1.0)
    unsafe_store!(mat_ptr(out, Int32(15)), 0.0)
    return
end

function render3d_model_matrix(state::Ptr{Render3D}, model::Ptr{Model3D})
    cy::Float64 = llvm_cos(model.yaw)
    sy::Float64 = llvm_sin(model.yaw)
    cp::Float64 = llvm_cos(model.pitch)
    sp::Float64 = llvm_sin(model.pitch)
    cr::Float64 = llvm_cos(model.roll)
    sr::Float64 = llvm_sin(model.roll)
    s::Float64 = model.scale
    mat_identity(state.model_m)
    unsafe_store!(mat_ptr(state.model_m, Int32(0)), (cy * cr + sy * sp * sr) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(1)), (-cy * sr + sy * sp * cr) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(2)), (sy * cp) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(3)), model.tx)
    unsafe_store!(mat_ptr(state.model_m, Int32(4)), (cp * sr) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(5)), (cp * cr) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(6)), (-sp) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(7)), model.ty)
    unsafe_store!(mat_ptr(state.model_m, Int32(8)), (-sy * cr + cy * sp * sr) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(9)), (sy * sr + cy * sp * cr) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(10)), (cy * cp) * s)
    unsafe_store!(mat_ptr(state.model_m, Int32(11)), model.tz)
    return
end

function render3d_upload_model(id::Int32, model::Ptr{Model3D})
    vertex_count::Int32 = model.face_count * Int32(3)
    if vertex_count <= Int32(0)
        return
    end
    verts::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(vertex_count % UInt32) * UInt32(64)))
    if verts == Ptr{Float64}(C_NULL)
        return
    end
    i::Int32 = Int32(0)
    out_i::Int32 = Int32(0)
    while i < model.face_count
        face::ModelFace = unsafe_load(model_elem_ptr(model.faces, i))
        corner::Int32 = Int32(0)
        while corner < Int32(3)
            vi::Int32 = face.v0
            ti::Int32 = face.t0
            ni::Int32 = face.n0
            if corner == Int32(1)
                vi = face.v1
                ti = face.t1
                ni = face.n1
            elseif corner == Int32(2)
                vi = face.v2
                ti = face.t2
                ni = face.n2
            end
            p::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, vi))
            n::ModelVec3 = ModelVec3(0.0, 1.0, 0.0)
            if ni >= Int32(0) && ni < model.normal_count
                n = unsafe_load(model_elem_ptr(model.normals, ni))
            end
            u::Float64 = 0.0
            v::Float64 = 0.0
            if ti >= Int32(0) && ti < model.uv_count
                uv::ModelUV = unsafe_load(model_elem_ptr(model.uvs, ti))
                u = uv.u
                v = uv.v
            end
            base::Int32 = out_i * Int32(8)
            unsafe_store!(f64_vert_at(verts, base), p.x)
            unsafe_store!(f64_vert_at(verts, base + Int32(1)), p.y)
            unsafe_store!(f64_vert_at(verts, base + Int32(2)), p.z)
            unsafe_store!(f64_vert_at(verts, base + Int32(3)), n.x)
            unsafe_store!(f64_vert_at(verts, base + Int32(4)), n.y)
            unsafe_store!(f64_vert_at(verts, base + Int32(5)), n.z)
            unsafe_store!(f64_vert_at(verts, base + Int32(6)), u)
            unsafe_store!(f64_vert_at(verts, base + Int32(7)), v)
            out_i += Int32(1)
            corner += Int32(1)
        end
        i += Int32(1)
    end
    llvm_jg_gpu_upload_mesh(id, verts, vertex_count, Ptr{Cvoid}(model.faces), model.face_count)
    llvm_jg_gpu_set_mesh_textures(id, Ptr{Cvoid}(model.diffuse), Ptr{Cvoid}(model.normal_map), Ptr{Cvoid}(model.specular))
    wasm_free(Ptr{Cvoid}(verts))
    return
end

function render3d_lookat(eye_x::Float64, eye_y::Float64, eye_z::Float64, center_x::Float64, center_y::Float64, center_z::Float64, up_x::Float64, up_y::Float64, up_z::Float64)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    state.eye_x = eye_x
    state.eye_y = eye_y
    state.eye_z = eye_z
    state.center_x = center_x
    state.center_y = center_y
    state.center_z = center_z
    state.up_x = up_x
    state.up_y = up_y
    state.up_z = up_z
    return
end

function render3d_light(x::Float64, y::Float64, z::Float64)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    state.light_x = x
    state.light_y = y
    state.light_z = z
    return
end

function render3d_set_shading(mode::Int32)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    if mode < JG_SHADE_FLAT
        mode = JG_SHADE_FLAT
    end
    if mode > JG_SHADE_TOON
        mode = JG_SHADE_TOON
    end
    state.shading = mode
    return
end

function render3d_set_shadows(on::Int32)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    state.shadows = on
    return
end

function render3d_set_occlusion(on::Int32)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    state.occlusion = on
    return
end

function render3d_set_threads(count::Int32)
    return
end

function render3d_raster_band(band::Int32)
    return
end

function render3d_post_band(band::Int32)
    return
end

function render3d_begin()
    state::Ptr{Render3D} = render3d_state()
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if state == Ptr{Render3D}(C_NULL) || fb == Ptr{SoftFramebuffer}(C_NULL)
        return
    end
    state.width = fb.width
    state.height = fb.height
    state.queue_count = Int32(0)
    state.floor_on = Int32(0)
    return
end

function render3d_draw(id::Int32)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL) || state.queue_count >= RENDER3D_QUEUE_CAP
        return
    end
    if model_get(id) == Ptr{Model3D}(C_NULL)
        return
    end
    unsafe_store!(i32_at(state.queue, state.queue_count), id)
    state.queue_count = state.queue_count + Int32(1)
    return
end

function render3d_draw_floor(y::Float64, half_size::Float64)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    state.floor_on = Int32(1)
    state.floor_y = y
    if half_size < 0.1
        half_size = 0.1
    end
    state.floor_half = half_size
    return
end

function render3d_end()
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    llvm_jg_gpu_set_clear(18.0 / 255.0, 20.0 / 255.0, 28.0 / 255.0, 1.0)
    dx::Float64 = state.eye_x - state.center_x
    dy::Float64 = state.eye_y - state.center_y
    dz::Float64 = state.eye_z - state.center_z
    focal::Float64 = llvm_sqrt(dx * dx + dy * dy + dz * dz)
    render3d_lookat_matrix(state.view, state, state.eye_x, state.eye_y, state.eye_z, state.center_x, state.center_y, state.center_z)
    render3d_build_perspective(state.proj, state, focal)
    llvm_jg_gpu_set_camera(state.view, state.proj, state.eye_x, state.eye_y, state.eye_z)
    ldx::Float64 = state.light_x - state.center_x
    ldy::Float64 = state.light_y - state.center_y
    ldz::Float64 = state.light_z - state.center_z
    render3d_lookat_matrix(state.light_view, state, state.light_x, state.light_y, state.light_z, state.center_x, state.center_y, state.center_z)
    render3d_build_perspective(state.light_proj, state, llvm_sqrt(ldx * ldx + ldy * ldy + ldz * ldz))
    llvm_jg_gpu_set_light(state.light_x, state.light_y, state.light_z, state.light_view, state.light_proj)
    llvm_jg_gpu_begin(state.width, state.height, state.shadows, state.occlusion, state.shading)
    i::Int32 = Int32(0)
    while i < state.queue_count
        id::Int32 = unsafe_load(i32_at(state.queue, i))
        model::Ptr{Model3D} = model_get(id)
        if model != Ptr{Model3D}(C_NULL)
            render3d_upload_model(id, model)
            render3d_model_matrix(state, model)
            llvm_jg_gpu_queue_model(id, state.model_m)
        end
        i += Int32(1)
    end
    if state.floor_on == Int32(1)
        llvm_jg_gpu_queue_floor(state.floor_y, state.floor_half)
    end
    llvm_jg_gpu_end()
    return
end
