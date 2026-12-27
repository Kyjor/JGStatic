const RENDER3D_QUEUE_CAP = Int32(16)
const RENDER3D_TRI_CAP = Int32(65536)
const RENDER3D_MAX_THREADS = Int32(16)
const JG_SHADE_FLAT = Int32(0)
const JG_SHADE_PHONG = Int32(1)
const JG_SHADE_TEXTURED = Int32(2)
const JG_SHADE_NORMAL = Int32(3)
const JG_SHADE_TOON = Int32(4)

struct ClipVert
    x::Float64
    y::Float64
    z::Float64
    w::Float64
    sx::Float64
    sy::Float64
    nz::Float64
    wx::Float64
    wy::Float64
    wz::Float64
    nx::Float64
    ny::Float64
    nnz::Float64
    u::Float64
    v::Float64
end

struct RasterTri
    a::ClipVert
    b::ClipVert
    c::ClipVert
    model::Ptr{Model3D}
end

struct Render3D
    queue::Ptr{Int32}
    queue_count::Int32
    zbuffer::Ptr{Float64}
    shadow::Ptr{Float64}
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
    modelview::Ptr{Float64}
    perspective::Ptr{Float64}
    viewport::Ptr{Float64}
    camera_mvp::Ptr{Float64}
    light_mvp::Ptr{Float64}
    shadow_m::Ptr{Float64}
    model_m::Ptr{Float64}
    normal_m::Ptr{Float64}
    scratch::Ptr{Float64}
    sample::Ptr{Int32}
    color::Ptr{Int32}
    verts::Ptr{ClipVert}
    blank::Ptr{Model3D}
    tmpmat::Ptr{Float64}
    invmat::Ptr{Float64}
    threads::Int32
    tri_count::Int32
    tris::Ptr{RasterTri}
    worker_sample::Ptr{Int32}
    worker_color::Ptr{Int32}
    worker_scratch::Ptr{Float64}
    job_depth::Ptr{Float64}
    job_depth_only::Int32
    job_kind::Int32
    job_bands::Int32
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

@inline function mat_ptr(base::Ptr{Float64}, index::Int32)::Ptr{Float64}
    return base + Int(index) * 8
end

@inline function f64_at(base::Ptr{Float64}, index::Int32)::Ptr{Float64}
    return base + Int(index) * 8
end

@inline function i32_at(base::Ptr{Int32}, index::Int32)::Ptr{Int32}
    return base + Int(index) * 4
end

@inline function clip_at(base::Ptr{ClipVert}, index::Int32)::Ptr{ClipVert}
    return base + Int(index) * sizeof(ClipVert)
end

@inline function tri_at(base::Ptr{RasterTri}, index::Int32)::Ptr{RasterTri}
    return base + Int(index) * sizeof(RasterTri)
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

function mat_mul_tmp(out::Ptr{Float64}, a::Ptr{Float64}, b::Ptr{Float64}, tmp::Ptr{Float64})
    if tmp == Ptr{Float64}(C_NULL)
        return
    end
    r::Int32 = Int32(0)
    while r < Int32(4)
        c::Int32 = Int32(0)
        while c < Int32(4)
            sum::Float64 = 0.0
            k::Int32 = Int32(0)
            while k < Int32(4)
                sum += unsafe_load(mat_ptr(a, r * Int32(4) + k)) * unsafe_load(mat_ptr(b, k * Int32(4) + c))
                k += Int32(1)
            end
            unsafe_store!(mat_ptr(tmp, r * Int32(4) + c), sum)
            c += Int32(1)
        end
        r += Int32(1)
    end
    i::Int32 = Int32(0)
    while i < Int32(16)
        unsafe_store!(mat_ptr(out, i), unsafe_load(mat_ptr(tmp, i)))
        i += Int32(1)
    end
    return
end

function mat_mul(out::Ptr{Float64}, a::Ptr{Float64}, b::Ptr{Float64})
    state::Ptr{Render3D} = llvm_get_render3d()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    mat_mul_tmp(out, a, b, state.tmpmat)
    return
end

function mat_invert(out::Ptr{Float64}, m::Ptr{Float64})::Int32
    state::Ptr{Render3D} = llvm_get_render3d()
    if state == Ptr{Render3D}(C_NULL)
        return Int32(0)
    end
    a::Ptr{Float64} = state.tmpmat
    inv::Ptr{Float64} = state.invmat
    if a == Ptr{Float64}(C_NULL) || inv == Ptr{Float64}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < Int32(16)
        unsafe_store!(mat_ptr(a, i), unsafe_load(mat_ptr(m, i)))
        i += Int32(1)
    end
    mat_identity(inv)
    col::Int32 = Int32(0)
    while col < Int32(4)
        pivot::Int32 = col
        best::Float64 = llvm_fabs(unsafe_load(mat_ptr(a, col * Int32(4) + col)))
        row::Int32 = col + Int32(1)
        while row < Int32(4)
            value::Float64 = llvm_fabs(unsafe_load(mat_ptr(a, row * Int32(4) + col)))
            if value > best
                best = value
                pivot = row
            end
            row += Int32(1)
        end
        if best < 1.0e-12
            return Int32(0)
        end
        if pivot != col
            k::Int32 = Int32(0)
            while k < Int32(4)
                tmp::Float64 = unsafe_load(mat_ptr(a, col * Int32(4) + k))
                unsafe_store!(mat_ptr(a, col * Int32(4) + k), unsafe_load(mat_ptr(a, pivot * Int32(4) + k)))
                unsafe_store!(mat_ptr(a, pivot * Int32(4) + k), tmp)
                tmp = unsafe_load(mat_ptr(inv, col * Int32(4) + k))
                unsafe_store!(mat_ptr(inv, col * Int32(4) + k), unsafe_load(mat_ptr(inv, pivot * Int32(4) + k)))
                unsafe_store!(mat_ptr(inv, pivot * Int32(4) + k), tmp)
                k += Int32(1)
            end
        end
        diag::Float64 = unsafe_load(mat_ptr(a, col * Int32(4) + col))
        k = Int32(0)
        while k < Int32(4)
            unsafe_store!(mat_ptr(a, col * Int32(4) + k), unsafe_load(mat_ptr(a, col * Int32(4) + k)) / diag)
            unsafe_store!(mat_ptr(inv, col * Int32(4) + k), unsafe_load(mat_ptr(inv, col * Int32(4) + k)) / diag)
            k += Int32(1)
        end
        row = Int32(0)
        while row < Int32(4)
            if row != col
                factor::Float64 = unsafe_load(mat_ptr(a, row * Int32(4) + col))
                k = Int32(0)
                while k < Int32(4)
                    unsafe_store!(mat_ptr(a, row * Int32(4) + k), unsafe_load(mat_ptr(a, row * Int32(4) + k)) - factor * unsafe_load(mat_ptr(a, col * Int32(4) + k)))
                    unsafe_store!(mat_ptr(inv, row * Int32(4) + k), unsafe_load(mat_ptr(inv, row * Int32(4) + k)) - factor * unsafe_load(mat_ptr(inv, col * Int32(4) + k)))
                    k += Int32(1)
                end
            end
            row += Int32(1)
        end
        col += Int32(1)
    end
    i = Int32(0)
    while i < Int32(16)
        unsafe_store!(mat_ptr(out, i), unsafe_load(mat_ptr(inv, i)))
        i += Int32(1)
    end
    return Int32(1)
end

function mat_transform_point(m::Ptr{Float64}, x::Float64, y::Float64, z::Float64, w::Float64, out::Ptr{Float64})
    unsafe_store!(f64_at(out, Int32(0)), unsafe_load(mat_ptr(m, Int32(0))) * x + unsafe_load(mat_ptr(m, Int32(1))) * y + unsafe_load(mat_ptr(m, Int32(2))) * z + unsafe_load(mat_ptr(m, Int32(3))) * w)
    unsafe_store!(f64_at(out, Int32(1)), unsafe_load(mat_ptr(m, Int32(4))) * x + unsafe_load(mat_ptr(m, Int32(5))) * y + unsafe_load(mat_ptr(m, Int32(6))) * z + unsafe_load(mat_ptr(m, Int32(7))) * w)
    unsafe_store!(f64_at(out, Int32(2)), unsafe_load(mat_ptr(m, Int32(8))) * x + unsafe_load(mat_ptr(m, Int32(9))) * y + unsafe_load(mat_ptr(m, Int32(10))) * z + unsafe_load(mat_ptr(m, Int32(11))) * w)
    unsafe_store!(f64_at(out, Int32(3)), unsafe_load(mat_ptr(m, Int32(12))) * x + unsafe_load(mat_ptr(m, Int32(13))) * y + unsafe_load(mat_ptr(m, Int32(14))) * z + unsafe_load(mat_ptr(m, Int32(15))) * w)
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
    mats::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(128 * 7)))
    scratch::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(128)))
    sample::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(12)))
    color::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(12)))
    verts::Ptr{ClipVert} = Ptr{ClipVert}(wasm_malloc(UInt32(sizeof(ClipVert) * 4)))
    blank::Ptr{Model3D} = Ptr{Model3D}(wasm_malloc(UInt32(sizeof(Model3D))))
    tmpmat::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(128)))
    invmat::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(128)))
    tris::Ptr{RasterTri} = Ptr{RasterTri}(wasm_malloc(UInt32(RENDER3D_TRI_CAP % UInt32) * UInt32(sizeof(RasterTri))))
    worker_sample::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(RENDER3D_MAX_THREADS % UInt32) * UInt32(12)))
    worker_color::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(RENDER3D_MAX_THREADS % UInt32) * UInt32(12)))
    worker_scratch::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(RENDER3D_MAX_THREADS % UInt32) * UInt32(128)))
    if queue == Ptr{Int32}(C_NULL) || mats == Ptr{Float64}(C_NULL) || scratch == Ptr{Float64}(C_NULL) || sample == Ptr{Int32}(C_NULL) || color == Ptr{Int32}(C_NULL) || verts == Ptr{ClipVert}(C_NULL) || blank == Ptr{Model3D}(C_NULL) || tmpmat == Ptr{Float64}(C_NULL) || invmat == Ptr{Float64}(C_NULL) || tris == Ptr{RasterTri}(C_NULL) || worker_sample == Ptr{Int32}(C_NULL) || worker_color == Ptr{Int32}(C_NULL) || worker_scratch == Ptr{Float64}(C_NULL)
        return Ptr{Render3D}(C_NULL)
    end
    unsafe_store!(blank, model_blank())
    unsafe_store!(state, Render3D(
        queue, Int32(0),
        Ptr{Float64}(C_NULL), Ptr{Float64}(C_NULL),
        Int32(0), Int32(0),
        0.0, 0.0, 3.0,
        0.0, 0.0, 0.0,
        0.0, 1.0, 0.0,
        1.0, 1.0, 1.0,
        JG_SHADE_PHONG, Int32(1), Int32(1),
        Int32(0), -1.0, 4.0,
        mats,
        f64_at(mats, Int32(16)),
        f64_at(mats, Int32(32)),
        f64_at(mats, Int32(48)),
        f64_at(mats, Int32(64)),
        f64_at(mats, Int32(80)),
        f64_at(mats, Int32(96)),
        f64_at(mats, Int32(112)),
        scratch, sample, color, verts, blank, tmpmat, invmat,
        Int32(0), Int32(0), tris, worker_sample, worker_color, worker_scratch,
        Ptr{Float64}(C_NULL), Int32(0), Int32(0), Int32(1),
    ))
    llvm_set_render3d(state)
    return state
end

function render3d_resize!(state::Ptr{Render3D}, width::Int32, height::Int32)::Int32
    if width <= Int32(0) || height <= Int32(0)
        return Int32(0)
    end
    if state.width == width && state.height == height && state.zbuffer != Ptr{Float64}(C_NULL) && state.shadow != Ptr{Float64}(C_NULL)
        return Int32(1)
    end
    if state.zbuffer != Ptr{Float64}(C_NULL)
        wasm_free(Ptr{Cvoid}(state.zbuffer))
    end
    if state.shadow != Ptr{Float64}(C_NULL)
        wasm_free(Ptr{Cvoid}(state.shadow))
    end
    count::UInt32 = (width % UInt32) * (height % UInt32)
    state.zbuffer = Ptr{Float64}(wasm_malloc(count * UInt32(8)))
    state.shadow = Ptr{Float64}(wasm_malloc(count * UInt32(8)))
    state.width = width
    state.height = height
    if state.zbuffer == Ptr{Float64}(C_NULL) || state.shadow == Ptr{Float64}(C_NULL)
        return Int32(0)
    end
    return Int32(1)
end

function render3d_clear_depth(buffer::Ptr{Float64}, width::Int32, height::Int32)
    n::Int32 = width * height
    i::Int32 = Int32(0)
    while i < n
        unsafe_store!(f64_at(buffer, i), -1.0e30)
        i += Int32(1)
    end
    return
end

function render3d_lookat_matrix(state::Ptr{Render3D}, ex::Float64, ey::Float64, ez::Float64, cx::Float64, cy::Float64, cz::Float64)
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
    mat_identity(state.modelview)
    unsafe_store!(mat_ptr(state.modelview, Int32(0)), lx)
    unsafe_store!(mat_ptr(state.modelview, Int32(1)), ly)
    unsafe_store!(mat_ptr(state.modelview, Int32(2)), lz)
    unsafe_store!(mat_ptr(state.modelview, Int32(3)), -(lx * ex + ly * ey + lz * ez))
    unsafe_store!(mat_ptr(state.modelview, Int32(4)), mx)
    unsafe_store!(mat_ptr(state.modelview, Int32(5)), my)
    unsafe_store!(mat_ptr(state.modelview, Int32(6)), mz)
    unsafe_store!(mat_ptr(state.modelview, Int32(7)), -(mx * ex + my * ey + mz * ez))
    unsafe_store!(mat_ptr(state.modelview, Int32(8)), nx)
    unsafe_store!(mat_ptr(state.modelview, Int32(9)), ny)
    unsafe_store!(mat_ptr(state.modelview, Int32(10)), nz)
    unsafe_store!(mat_ptr(state.modelview, Int32(11)), -(nx * ex + ny * ey + nz * ez))
    return
end

function render3d_build_perspective(state::Ptr{Render3D}, focal::Float64)
    mat_identity(state.perspective)
    aspect::Float64 = 1.0
    if state.height > Int32(0)
        aspect = Float64(state.width) / Float64(state.height)
    end
    # 60 degree vertical field of view. Near and far follow the camera distance
    # so the same matrix works for the eye and for the light.
    if focal < 0.1
        focal = 0.1
    end
    f::Float64 = 1.0 / 0.5773502691896257
    near::Float64 = 0.1
    far::Float64 = focal * 8.0 + 16.0
    unsafe_store!(mat_ptr(state.perspective, Int32(0)), f / aspect)
    unsafe_store!(mat_ptr(state.perspective, Int32(5)), f)
    unsafe_store!(mat_ptr(state.perspective, Int32(10)), -(far + near) / (near - far))
    unsafe_store!(mat_ptr(state.perspective, Int32(11)), -(2.0 * far * near) / (near - far))
    unsafe_store!(mat_ptr(state.perspective, Int32(14)), -1.0)
    unsafe_store!(mat_ptr(state.perspective, Int32(15)), 0.0)
    return
end

function render3d_build_viewport(state::Ptr{Render3D})
    mat_identity(state.viewport)
    w::Float64 = Float64(state.width)
    h::Float64 = Float64(state.height)
    unsafe_store!(mat_ptr(state.viewport, Int32(0)), w * 0.5)
    unsafe_store!(mat_ptr(state.viewport, Int32(3)), w * 0.5)
    unsafe_store!(mat_ptr(state.viewport, Int32(5)), h * 0.5)
    unsafe_store!(mat_ptr(state.viewport, Int32(7)), h * 0.5)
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
    # Ry * Rx * Rz * S, then translation.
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

function render3d_normal_matrix(state::Ptr{Render3D})
    # Inverse transpose of the upper 3x3 of modelview * model.
    combined::Ptr{Float64} = state.invmat
    if combined == Ptr{Float64}(C_NULL)
        mat_identity(state.normal_m)
        return
    end
    mat_mul(combined, state.modelview, state.model_m)
    a00::Float64 = unsafe_load(mat_ptr(combined, Int32(0)))
    a01::Float64 = unsafe_load(mat_ptr(combined, Int32(1)))
    a02::Float64 = unsafe_load(mat_ptr(combined, Int32(2)))
    a10::Float64 = unsafe_load(mat_ptr(combined, Int32(4)))
    a11::Float64 = unsafe_load(mat_ptr(combined, Int32(5)))
    a12::Float64 = unsafe_load(mat_ptr(combined, Int32(6)))
    a20::Float64 = unsafe_load(mat_ptr(combined, Int32(8)))
    a21::Float64 = unsafe_load(mat_ptr(combined, Int32(9)))
    a22::Float64 = unsafe_load(mat_ptr(combined, Int32(10)))
    c00::Float64 = a11 * a22 - a12 * a21
    c01::Float64 = a12 * a20 - a10 * a22
    c02::Float64 = a10 * a21 - a11 * a20
    c10::Float64 = a02 * a21 - a01 * a22
    c11::Float64 = a00 * a22 - a02 * a20
    c12::Float64 = a01 * a20 - a00 * a21
    c20::Float64 = a01 * a12 - a02 * a11
    c21::Float64 = a02 * a10 - a00 * a12
    c22::Float64 = a00 * a11 - a01 * a10
    det::Float64 = a00 * c00 + a01 * c01 + a02 * c02
    if llvm_fabs(det) < 1.0e-12
        det = 1.0
    end
    mat_identity(state.normal_m)
    # inverse transpose = cofactor / det
    unsafe_store!(mat_ptr(state.normal_m, Int32(0)), c00 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(1)), c01 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(2)), c02 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(4)), c10 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(5)), c11 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(6)), c12 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(8)), c20 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(9)), c21 / det)
    unsafe_store!(mat_ptr(state.normal_m, Int32(10)), c22 / det)
    return
end

function render3d_prepare_shadow(state::Ptr{Render3D}, model::Ptr{Model3D}, floor::Int32)
    if state.shadows == Int32(0)
        return
    end
    dx::Float64 = state.eye_x - state.center_x
    dy::Float64 = state.eye_y - state.center_y
    dz::Float64 = state.eye_z - state.center_z
    focal::Float64 = llvm_sqrt(dx * dx + dy * dy + dz * dz)
    if floor == Int32(1)
        mat_identity(state.model_m)
    else
        render3d_model_matrix(state, model)
    end
    render3d_lookat_matrix(state, state.eye_x, state.eye_y, state.eye_z, state.center_x, state.center_y, state.center_z)
    render3d_build_perspective(state, focal)
    mat_mul(state.camera_mvp, state.viewport, state.perspective)
    mat_mul(state.normal_m, state.modelview, state.model_m)
    mat_mul(state.camera_mvp, state.camera_mvp, state.normal_m)

    ldx::Float64 = state.light_x - state.center_x
    ldy::Float64 = state.light_y - state.center_y
    ldz::Float64 = state.light_z - state.center_z
    render3d_lookat_matrix(state, state.light_x, state.light_y, state.light_z, state.center_x, state.center_y, state.center_z)
    render3d_build_perspective(state, llvm_sqrt(ldx * ldx + ldy * ldy + ldz * ldz))
    mat_mul(state.light_mvp, state.viewport, state.perspective)
    mat_mul(state.normal_m, state.modelview, state.model_m)
    mat_mul(state.light_mvp, state.light_mvp, state.normal_m)

    inv::Ptr{Float64} = state.invmat
    if inv != Ptr{Float64}(C_NULL)
        if mat_invert(inv, state.camera_mvp) == Int32(1)
            mat_mul(state.shadow_m, state.light_mvp, inv)
        else
            mat_identity(state.shadow_m)
        end
    end

    render3d_lookat_matrix(state, state.eye_x, state.eye_y, state.eye_z, state.center_x, state.center_y, state.center_z)
    render3d_build_perspective(state, focal)
    return
end

function render3d_signed_area(ax::Float64, ay::Float64, bx::Float64, by::Float64, cx::Float64, cy::Float64)::Float64
    return 0.5 * ((by - ay) * (bx + ax) + (cy - by) * (cx + bx) + (ay - cy) * (ax + cx))
end

function render3d_sample(surface::Ptr{SDL_Surface}, u::Float64, v::Float64, out::Ptr{Int32})
    unsafe_store!(i32_at(out, Int32(0)), Int32(255))
    unsafe_store!(i32_at(out, Int32(1)), Int32(255))
    unsafe_store!(i32_at(out, Int32(2)), Int32(255))
    if surface == Ptr{SDL_Surface}(C_NULL)
        return
    end
    w::Int32 = surface.w
    h::Int32 = surface.h
    if w <= Int32(0) || h <= Int32(0)
        return
    end
    uu::Float64 = u - Float64(unsafe_trunc(Int32, u))
    vv::Float64 = v - Float64(unsafe_trunc(Int32, v))
    if uu < 0.0
        uu += 1.0
    end
    if vv < 0.0
        vv += 1.0
    end
    x::Int32 = f64_to_i32(uu * Float64(w - Int32(1)))
    y::Int32 = f64_to_i32((1.0 - vv) * Float64(h - Int32(1)))
    if x < Int32(0)
        x = Int32(0)
    elseif x >= w
        x = w - Int32(1)
    end
    if y < Int32(0)
        y = Int32(0)
    elseif y >= h
        y = h - Int32(1)
    end
    pitch::Int32 = unsafe_load(Ptr{Int32}(Ptr{UInt8}(surface) + 24))
    pixels::Ptr{UInt8} = unsafe_load(Ptr{Ptr{UInt8}}(Ptr{UInt8}(surface) + 32))
    if pixels == Ptr{UInt8}(C_NULL)
        return
    end
    pixel::UInt32 = unsafe_load(Ptr{UInt32}(pixels + Int(y * pitch + x * Int32(4))))
    unsafe_store!(i32_at(out, Int32(0)), Int32((pixel >> 16) & UInt32(255)))
    unsafe_store!(i32_at(out, Int32(1)), Int32((pixel >> 8) & UInt32(255)))
    unsafe_store!(i32_at(out, Int32(2)), Int32(pixel & UInt32(255)))
    return
end

function render3d_project_vertex(state::Ptr{Render3D}, model::Ptr{Model3D}, face::ModelFace, corner::Int32, mvp::Ptr{Float64}, out::Ptr{ClipVert})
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
    local_p::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, vi))
    world::Ptr{Float64} = state.scratch
    clip::Ptr{Float64} = f64_at(state.scratch, Int32(4))
    if world == Ptr{Float64}(C_NULL)
        unsafe_store!(out, ClipVert(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0))
        return
    end
    mat_transform_point(state.model_m, local_p.x, local_p.y, local_p.z, 1.0, world)
    mat_transform_point(mvp, local_p.x, local_p.y, local_p.z, 1.0, clip)
    cw::Float64 = unsafe_load(f64_at(clip, Int32(3)))
    sx::Float64 = 0.0
    sy::Float64 = 0.0
    nz::Float64 = 0.0
    if llvm_fabs(cw) > 1.0e-8
        sx = unsafe_load(f64_at(clip, Int32(0))) / cw
        sy = unsafe_load(f64_at(clip, Int32(1))) / cw
        nz = unsafe_load(f64_at(clip, Int32(2))) / cw
    end
    nn::ModelVec3 = ModelVec3(0.0, 1.0, 0.0)
    if ni >= Int32(0) && ni < model.normal_count
        src::ModelVec3 = unsafe_load(model_elem_ptr(model.normals, ni))
        nnx::Float64 = unsafe_load(mat_ptr(state.normal_m, Int32(0))) * src.x + unsafe_load(mat_ptr(state.normal_m, Int32(1))) * src.y + unsafe_load(mat_ptr(state.normal_m, Int32(2))) * src.z
        nny::Float64 = unsafe_load(mat_ptr(state.normal_m, Int32(4))) * src.x + unsafe_load(mat_ptr(state.normal_m, Int32(5))) * src.y + unsafe_load(mat_ptr(state.normal_m, Int32(6))) * src.z
        nnz::Float64 = unsafe_load(mat_ptr(state.normal_m, Int32(8))) * src.x + unsafe_load(mat_ptr(state.normal_m, Int32(9))) * src.y + unsafe_load(mat_ptr(state.normal_m, Int32(10))) * src.z
        nn = model_normalize(ModelVec3(nnx, nny, nnz))
    end
    uu::Float64 = 0.0
    vv::Float64 = 0.0
    if ti >= Int32(0) && ti < model.uv_count
        uv::ModelUV = unsafe_load(model_elem_ptr(model.uvs, ti))
        uu = uv.u
        vv = uv.v
    end
    unsafe_store!(out, ClipVert(
        unsafe_load(f64_at(clip, Int32(0))), unsafe_load(f64_at(clip, Int32(1))), unsafe_load(f64_at(clip, Int32(2))), cw,
        sx, sy, nz,
        unsafe_load(f64_at(world, Int32(0))), unsafe_load(f64_at(world, Int32(1))), unsafe_load(f64_at(world, Int32(2))),
        nn.x, nn.y, nn.z, uu, vv,
    ))
    return
end

function render3d_shade_fragment(
    state::Ptr{Render3D},
    model::Ptr{Model3D},
    tri_index::Int32,
    alpha::Float64,
    beta::Float64,
    gamma::Float64,
    sx::Int32,
    sy::Int32,
    z::Float64,
    depth_only::Int32,
    out::Ptr{Int32},
    sample::Ptr{Int32},
    scratch::Ptr{Float64},
)::Int32
    if depth_only == Int32(1)
        return Int32(1)
    end
    tri_ptr::Ptr{ClipVert} = Ptr{ClipVert}(tri_at(state.tris, tri_index))
    a::ClipVert = unsafe_load(clip_at(tri_ptr, Int32(0)))
    b::ClipVert = unsafe_load(clip_at(tri_ptr, Int32(1)))
    c::ClipVert = unsafe_load(clip_at(tri_ptr, Int32(2)))
    wa::Float64 = alpha
    wb::Float64 = beta
    wc::Float64 = gamma
    if llvm_fabs(a.w) > 1.0e-8 && llvm_fabs(b.w) > 1.0e-8 && llvm_fabs(c.w) > 1.0e-8
        wa = alpha / a.w
        wb = beta / b.w
        wc = gamma / c.w
        sumw::Float64 = wa + wb + wc
        if llvm_fabs(sumw) > 1.0e-12
            wa /= sumw
            wb /= sumw
            wc /= sumw
        end
    end
    nx::Float64 = wa * a.nx + wb * b.nx + wc * c.nx
    ny::Float64 = wa * a.ny + wb * b.ny + wc * c.ny
    nz::Float64 = wa * a.nnz + wb * b.nnz + wc * c.nnz
    n::ModelVec3 = model_normalize(ModelVec3(nx, ny, nz))
    px::Float64 = wa * a.wx + wb * b.wx + wc * c.wx
    py::Float64 = wa * a.wy + wb * b.wy + wc * c.wy
    pz::Float64 = wa * a.wz + wb * b.wz + wc * c.wz
    u::Float64 = wa * a.u + wb * b.u + wc * c.u
    v::Float64 = wa * a.v + wb * b.v + wc * c.v

    if sample == Ptr{Int32}(C_NULL)
        return Int32(0)
    end
    cr::Float64 = 200.0
    cg::Float64 = 200.0
    cb::Float64 = 200.0
    mode::Int32 = state.shading
    if mode == JG_SHADE_FLAT
        fn::ModelVec3 = model_normalize(ModelVec3(
            (b.wy - a.wy) * (c.wz - a.wz) - (b.wz - a.wz) * (c.wy - a.wy),
            (b.wz - a.wz) * (c.wx - a.wx) - (b.wx - a.wx) * (c.wz - a.wz),
            (b.wx - a.wx) * (c.wy - a.wy) - (b.wy - a.wy) * (c.wx - a.wx),
        ))
        n = fn
    end
    if (mode == JG_SHADE_TEXTURED || mode == JG_SHADE_NORMAL || mode == JG_SHADE_TOON) && model.diffuse != Ptr{SDL_Surface}(C_NULL)
        render3d_sample(model.diffuse, u, v, sample)
        cr = Float64(unsafe_load(i32_at(sample, Int32(0))))
        cg = Float64(unsafe_load(i32_at(sample, Int32(1))))
        cb = Float64(unsafe_load(i32_at(sample, Int32(2))))
    end
    if mode == JG_SHADE_NORMAL && model.normal_map != Ptr{SDL_Surface}(C_NULL)
        render3d_sample(model.normal_map, u, v, sample)
        tnx::Float64 = Float64(unsafe_load(i32_at(sample, Int32(0)))) / 255.0 * 2.0 - 1.0
        tny::Float64 = Float64(unsafe_load(i32_at(sample, Int32(1)))) / 255.0 * 2.0 - 1.0
        tnz::Float64 = Float64(unsafe_load(i32_at(sample, Int32(2)))) / 255.0 * 2.0 - 1.0
        # Tangent frame from triangle edges and UV deltas.
        e1x::Float64 = b.wx - a.wx
        e1y::Float64 = b.wy - a.wy
        e1z::Float64 = b.wz - a.wz
        e2x::Float64 = c.wx - a.wx
        e2y::Float64 = c.wy - a.wy
        e2z::Float64 = c.wz - a.wz
        du1::Float64 = b.u - a.u
        dv1::Float64 = b.v - a.v
        du2::Float64 = c.u - a.u
        dv2::Float64 = c.v - a.v
        det::Float64 = du1 * dv2 - du2 * dv1
        if llvm_fabs(det) > 1.0e-8
            tx::Float64 = (e1x * dv2 - e2x * dv1) / det
            ty::Float64 = (e1y * dv2 - e2y * dv1) / det
            tz::Float64 = (e1z * dv2 - e2z * dv1) / det
            bx::Float64 = (e2x * du1 - e1x * du2) / det
            by::Float64 = (e2y * du1 - e1y * du2) / det
            bz::Float64 = (e2z * du1 - e1z * du2) / det
            t::ModelVec3 = model_normalize(ModelVec3(tx, ty, tz))
            bit::ModelVec3 = model_normalize(ModelVec3(bx, by, bz))
            n = model_normalize(ModelVec3(
                t.x * tnx + bit.x * tny + n.x * tnz,
                t.y * tnx + bit.y * tny + n.y * tnz,
                t.z * tnx + bit.z * tny + n.z * tnz,
            ))
        end
    end

    lx::Float64 = state.light_x - px
    ly::Float64 = state.light_y - py
    lz::Float64 = state.light_z - pz
    llen::Float64 = llvm_sqrt(lx * lx + ly * ly + lz * lz)
    if llen < 1.0e-8
        llen = 1.0
    end
    lx /= llen
    ly /= llen
    lz /= llen
    ndotl::Float64 = n.x * lx + n.y * ly + n.z * lz
    if ndotl < 0.0
        ndotl = 0.0
    end
    vx::Float64 = state.eye_x - px
    vy::Float64 = state.eye_y - py
    vz::Float64 = state.eye_z - pz
    vlen::Float64 = llvm_sqrt(vx * vx + vy * vy + vz * vz)
    if vlen < 1.0e-8
        vlen = 1.0
    end
    vx /= vlen
    vy /= vlen
    vz /= vlen
    rx::Float64 = 2.0 * n.x * ndotl - lx
    ry::Float64 = 2.0 * n.y * ndotl - ly
    rz::Float64 = 2.0 * n.z * ndotl - lz
    rdotv::Float64 = rx * vx + ry * vy + rz * vz
    if rdotv < 0.0
        rdotv = 0.0
    end
    spec_power::Float64 = 32.0
    if model.specular != Ptr{SDL_Surface}(C_NULL)
        render3d_sample(model.specular, u, v, sample)
        spec_power = 1.0 + Float64(unsafe_load(i32_at(sample, Int32(0))))
    end
    spec::Float64 = llvm_pow(rdotv, spec_power)
    shadow::Float64 = 1.0
    if state.shadows == Int32(1)
        screen::Ptr{Float64} = f64_at(scratch, Int32(8))
        mapped::Ptr{Float64} = f64_at(scratch, Int32(12))
        if scratch != Ptr{Float64}(C_NULL) && screen != Ptr{Float64}(C_NULL) && mapped != Ptr{Float64}(C_NULL)
            unsafe_store!(f64_at(screen, Int32(0)), Float64(sx))
            unsafe_store!(f64_at(screen, Int32(1)), Float64(sy))
            unsafe_store!(f64_at(screen, Int32(2)), z)
            unsafe_store!(f64_at(screen, Int32(3)), 1.0)
            mat_transform_point(state.shadow_m, unsafe_load(f64_at(screen, Int32(0))), unsafe_load(f64_at(screen, Int32(1))), unsafe_load(f64_at(screen, Int32(2))), 1.0, mapped)
            mw::Float64 = unsafe_load(f64_at(mapped, Int32(3)))
            if llvm_fabs(mw) > 1.0e-8
                mx::Int32 = f64_to_i32(unsafe_load(f64_at(mapped, Int32(0))) / mw)
                my::Int32 = f64_to_i32(unsafe_load(f64_at(mapped, Int32(1))) / mw)
                mz::Float64 = unsafe_load(f64_at(mapped, Int32(2))) / mw
                if mx >= Int32(0) && my >= Int32(0) && mx < state.width && my < state.height
                    stored::Float64 = unsafe_load(f64_at(state.shadow, my * state.width + mx))
                    if stored > mz + 0.002
                        shadow = 0.35
                    end
                end
            end
        end
    end
    intensity::Float64 = 0.18 + shadow * (0.85 * ndotl + 0.35 * spec)
    if mode == JG_SHADE_TOON
        if intensity > 0.85
            intensity = 1.0
        elseif intensity > 0.55
            intensity = 0.66
        elseif intensity > 0.30
            intensity = 0.40
        else
            intensity = 0.22
        end
    end
    ri::Int32 = f64_to_i32(cr * intensity)
    gi::Int32 = f64_to_i32(cg * intensity)
    bi::Int32 = f64_to_i32(cb * intensity)
    if ri > Int32(255)
        ri = Int32(255)
    end
    if gi > Int32(255)
        gi = Int32(255)
    end
    if bi > Int32(255)
        bi = Int32(255)
    end
    unsafe_store!(i32_at(out, Int32(0)), ri)
    unsafe_store!(i32_at(out, Int32(1)), gi)
    unsafe_store!(i32_at(out, Int32(2)), bi)
    return Int32(1)
end

function render3d_raster_triangle(
    state::Ptr{Render3D},
    tri_index::Int32,
    depth::Ptr{Float64},
    depth_only::Int32,
    band_y0::Int32,
    band_y1::Int32,
    sample::Ptr{Int32},
    color::Ptr{Int32},
    scratch::Ptr{Float64},
)
    tri_ptr::Ptr{RasterTri} = tri_at(state.tris, tri_index)
    model::Ptr{Model3D} = unsafe_load(tri_ptr).model
    vert_ptr::Ptr{ClipVert} = Ptr{ClipVert}(tri_ptr)
    a::ClipVert = unsafe_load(clip_at(vert_ptr, Int32(0)))
    b::ClipVert = unsafe_load(clip_at(vert_ptr, Int32(1)))
    c::ClipVert = unsafe_load(clip_at(vert_ptr, Int32(2)))
    if a.w <= 0.1 || b.w <= 0.1 || c.w <= 0.1
        return
    end
    area::Float64 = render3d_signed_area(a.sx, a.sy, b.sx, b.sy, c.sx, c.sy)
    if area < 1.0
        return
    end
    minx::Int32 = f64_to_i32(a.sx)
    maxx::Int32 = minx
    miny::Int32 = f64_to_i32(a.sy)
    maxy::Int32 = miny
    bx::Int32 = f64_to_i32(b.sx)
    by::Int32 = f64_to_i32(b.sy)
    cx::Int32 = f64_to_i32(c.sx)
    cy::Int32 = f64_to_i32(c.sy)
    if bx < minx
        minx = bx
    end
    if cx < minx
        minx = cx
    end
    if bx > maxx
        maxx = bx
    end
    if cx > maxx
        maxx = cx
    end
    if by < miny
        miny = by
    end
    if cy < miny
        miny = cy
    end
    if by > maxy
        maxy = by
    end
    if cy > maxy
        maxy = cy
    end
    if minx < Int32(0)
        minx = Int32(0)
    end
    if miny < Int32(0)
        miny = Int32(0)
    end
    if maxx >= state.width
        maxx = state.width - Int32(1)
    end
    if maxy >= state.height
        maxy = state.height - Int32(1)
    end
    if miny < band_y0
        miny = band_y0
    end
    if maxy > band_y1
        maxy = band_y1
    end
    if minx > maxx || miny > maxy
        return
    end
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if color == Ptr{Int32}(C_NULL)
        return
    end
    inv_area::Float64 = 1.0 / area
    alpha_dx::Float64 = (render3d_signed_area(1.5, 0.5, b.sx, b.sy, c.sx, c.sy) - render3d_signed_area(0.5, 0.5, b.sx, b.sy, c.sx, c.sy)) * inv_area
    beta_dx::Float64 = (render3d_signed_area(1.5, 0.5, c.sx, c.sy, a.sx, a.sy) - render3d_signed_area(0.5, 0.5, c.sx, c.sy, a.sx, a.sy)) * inv_area
    gamma_dx::Float64 = (render3d_signed_area(1.5, 0.5, a.sx, a.sy, b.sx, b.sy) - render3d_signed_area(0.5, 0.5, a.sx, a.sy, b.sx, b.sy)) * inv_area
    z_dx::Float64 = alpha_dx * a.nz + beta_dx * b.nz + gamma_dx * c.nz
    y::Int32 = miny
    while y <= maxy
        px::Float64 = Float64(minx) + 0.5
        py::Float64 = Float64(y) + 0.5
        alpha::Float64 = render3d_signed_area(px, py, b.sx, b.sy, c.sx, c.sy) * inv_area
        beta::Float64 = render3d_signed_area(px, py, c.sx, c.sy, a.sx, a.sy) * inv_area
        gamma::Float64 = render3d_signed_area(px, py, a.sx, a.sy, b.sx, b.sy) * inv_area
        z::Float64 = alpha * a.nz + beta * b.nz + gamma * c.nz
        x::Int32 = minx
        while x <= maxx
            if alpha >= 0.0 && beta >= 0.0 && gamma >= 0.0
                index::Int32 = y * state.width + x
                if z > unsafe_load(f64_at(depth, index))
                    if render3d_shade_fragment(state, model, tri_index, alpha, beta, gamma, x, y, z, depth_only, color, sample, scratch) == Int32(1)
                        unsafe_store!(f64_at(depth, index), z)
                        if depth_only == Int32(0) && fb != Ptr{SoftFramebuffer}(C_NULL) && fb.pixels != Ptr{UInt32}(C_NULL)
                            fb_y::Int32 = state.height - Int32(1) - y
                            if fb_y >= Int32(0) && fb_y < fb.height && x < fb.width
                                packed::UInt32 = pack_argb(UInt8(255), color_u8(unsafe_load(i32_at(color, Int32(0)))), color_u8(unsafe_load(i32_at(color, Int32(1)))), color_u8(unsafe_load(i32_at(color, Int32(2)))))
                                unsafe_store!(fb_pixel_ptr(fb.pixels, fb_y * fb.width + x), packed)
                            end
                        end
                    end
                end
            end
            alpha += alpha_dx
            beta += beta_dx
            gamma += gamma_dx
            z += z_dx
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function render3d_push_tri(state::Ptr{Render3D}, model::Ptr{Model3D}, a::ClipVert, b::ClipVert, c::ClipVert)
    if state.tris == Ptr{RasterTri}(C_NULL) || state.tri_count >= RENDER3D_TRI_CAP
        return
    end
    unsafe_store!(tri_at(state.tris, state.tri_count), RasterTri(a, b, c, model))
    state.tri_count = state.tri_count + Int32(1)
    return
end

function render3d_ensure_threads(state::Ptr{Render3D})
    if state.threads > Int32(0)
        return
    end
    llvm_jg_threads_set(Int32(0))
    state.threads = llvm_jg_threads_count()
    if state.threads < Int32(1)
        state.threads = Int32(1)
    end
    return
end

function render3d_dispatch_raster(state::Ptr{Render3D}, depth::Ptr{Float64}, depth_only::Int32)
    if state.tri_count <= Int32(0)
        return
    end
    render3d_ensure_threads(state)
    state.job_depth = depth
    state.job_depth_only = depth_only
    state.job_kind = Int32(0)
    bands::Int32 = state.threads
    if bands > state.height
        bands = state.height
    end
    if bands < Int32(1)
        bands = Int32(1)
    end
    state.job_bands = bands
    llvm_jg_threads_run(Int32(0), bands)
    state.tri_count = Int32(0)
    return
end

function render3d_band_range(state::Ptr{Render3D}, band::Int32, y0_out::Ptr{Int32}, y1_out::Ptr{Int32})
    bands::Int32 = state.job_bands
    if bands < Int32(1)
        bands = Int32(1)
    end
    y0::Int32 = f64_to_i32(Float64(band) * Float64(state.height) / Float64(bands))
    y1::Int32 = f64_to_i32(Float64(band + Int32(1)) * Float64(state.height) / Float64(bands)) - Int32(1)
    unsafe_store!(y0_out, y0)
    unsafe_store!(y1_out, y1)
    return
end

function render3d_raster_band(band::Int32)
    state::Ptr{Render3D} = llvm_get_render3d()
    if state == Ptr{Render3D}(C_NULL) || state.tris == Ptr{RasterTri}(C_NULL)
        return
    end
    if band < Int32(0) || band >= RENDER3D_MAX_THREADS
        return
    end
    y0::Int32 = f64_to_i32(Float64(band) * Float64(state.height) / Float64(state.job_bands))
    y1::Int32 = f64_to_i32(Float64(band + Int32(1)) * Float64(state.height) / Float64(state.job_bands)) - Int32(1)
    sample::Ptr{Int32} = i32_at(state.worker_sample, band * Int32(3))
    color::Ptr{Int32} = i32_at(state.worker_color, band * Int32(3))
    scratch::Ptr{Float64} = f64_at(state.worker_scratch, band * Int32(16))
    i::Int32 = Int32(0)
    while i < state.tri_count
        render3d_raster_triangle(state, i, state.job_depth, state.job_depth_only, y0, y1, sample, color, scratch)
        i += Int32(1)
    end
    return
end

function render3d_draw_model_pass(state::Ptr{Render3D}, model::Ptr{Model3D}, mvp::Ptr{Float64}, depth::Ptr{Float64}, depth_only::Int32)
    if depth_only == Int32(0)
        render3d_prepare_shadow(state, model, Int32(0))
    end
    render3d_model_matrix(state, model)
    render3d_normal_matrix(state)
    mat_mul(mvp, state.viewport, state.perspective)
    # mvp currently viewport*perspective; finish with modelview*model
    tmp::Ptr{Float64} = state.invmat
    mat_mul(tmp, state.modelview, state.model_m)
    mat_mul(mvp, mvp, tmp)
    verts::Ptr{ClipVert} = state.verts
    if verts == Ptr{ClipVert}(C_NULL)
        return
    end
    i::Int32 = Int32(0)
    while i < model.face_count
        face::ModelFace = unsafe_load(model_elem_ptr(model.faces, i))
        render3d_project_vertex(state, model, face, Int32(0), mvp, clip_at(verts, Int32(0)))
        render3d_project_vertex(state, model, face, Int32(1), mvp, clip_at(verts, Int32(1)))
        render3d_project_vertex(state, model, face, Int32(2), mvp, clip_at(verts, Int32(2)))
        render3d_push_tri(state, model, unsafe_load(clip_at(verts, Int32(0))), unsafe_load(clip_at(verts, Int32(1))), unsafe_load(clip_at(verts, Int32(2))))
        i += Int32(1)
    end
    render3d_dispatch_raster(state, depth, depth_only)
    return
end

function render3d_floor_vertex(state::Ptr{Render3D}, x::Float64, y::Float64, z::Float64, u::Float64, v::Float64, mvp::Ptr{Float64}, out::Ptr{ClipVert})
    clip::Ptr{Float64} = f64_at(state.scratch, Int32(4))
    if clip == Ptr{Float64}(C_NULL)
        return
    end
    mat_transform_point(mvp, x, y, z, 1.0, clip)
    cw::Float64 = unsafe_load(f64_at(clip, Int32(3)))
    sx::Float64 = 0.0
    sy::Float64 = 0.0
    nz::Float64 = 0.0
    if llvm_fabs(cw) > 1.0e-8
        sx = unsafe_load(f64_at(clip, Int32(0))) / cw
        sy = unsafe_load(f64_at(clip, Int32(1))) / cw
        nz = unsafe_load(f64_at(clip, Int32(2))) / cw
    end
    unsafe_store!(out, ClipVert(unsafe_load(f64_at(clip, Int32(0))), unsafe_load(f64_at(clip, Int32(1))), unsafe_load(f64_at(clip, Int32(2))), cw, sx, sy, nz, x, y, z, 0.0, 1.0, 0.0, u, v))
    return
end

function render3d_draw_floor_pass(state::Ptr{Render3D}, mvp::Ptr{Float64}, depth::Ptr{Float64}, depth_only::Int32)
    if state.floor_on == Int32(0)
        return
    end
    if depth_only == Int32(0)
        render3d_prepare_shadow(state, Ptr{Model3D}(C_NULL), Int32(1))
    end
    mat_identity(state.model_m)
    mat_identity(state.normal_m)
    mat_mul(mvp, state.viewport, state.perspective)
    mat_mul(mvp, mvp, state.modelview)
    h::Float64 = state.floor_half
    y::Float64 = state.floor_y
    verts::Ptr{ClipVert} = state.verts
    blank_ptr::Ptr{Model3D} = state.blank
    if verts == Ptr{ClipVert}(C_NULL) || blank_ptr == Ptr{Model3D}(C_NULL)
        return
    end
    render3d_floor_vertex(state, -h, y, -h, 0.0, 0.0, mvp, clip_at(verts, Int32(0)))
    render3d_floor_vertex(state, h, y, -h, 1.0, 0.0, mvp, clip_at(verts, Int32(1)))
    render3d_floor_vertex(state, h, y, h, 1.0, 1.0, mvp, clip_at(verts, Int32(2)))
    render3d_floor_vertex(state, -h, y, h, 0.0, 1.0, mvp, clip_at(verts, Int32(3)))
    # Floor faces upward. Depending on camera, one winding is front-facing.
    render3d_push_tri(state, blank_ptr, unsafe_load(clip_at(verts, Int32(0))), unsafe_load(clip_at(verts, Int32(2))), unsafe_load(clip_at(verts, Int32(1))))
    render3d_push_tri(state, blank_ptr, unsafe_load(clip_at(verts, Int32(0))), unsafe_load(clip_at(verts, Int32(3))), unsafe_load(clip_at(verts, Int32(2))))
    render3d_push_tri(state, blank_ptr, unsafe_load(clip_at(verts, Int32(0))), unsafe_load(clip_at(verts, Int32(1))), unsafe_load(clip_at(verts, Int32(2))))
    render3d_push_tri(state, blank_ptr, unsafe_load(clip_at(verts, Int32(0))), unsafe_load(clip_at(verts, Int32(2))), unsafe_load(clip_at(verts, Int32(3))))
    render3d_dispatch_raster(state, depth, depth_only)
    return
end

function render3d_apply_occlusion(state::Ptr{Render3D}, y0::Int32, y1::Int32)
    if state.occlusion == Int32(0)
        return
    end
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL) || fb.pixels == Ptr{UInt32}(C_NULL)
        return
    end
    y::Int32 = y0
    if y < Int32(1)
        y = Int32(1)
    end
    y_end::Int32 = y1
    if y_end > state.height - Int32(2)
        y_end = state.height - Int32(2)
    end
    while y <= y_end
        x::Int32 = Int32(1)
        while x < state.width - Int32(1)
            index::Int32 = y * state.width + x
            z::Float64 = unsafe_load(f64_at(state.zbuffer, index))
            if z > -1.0e20
                blocked::Int32 = Int32(0)
                samples::Int32 = Int32(0)
                oy::Int32 = Int32(-2)
                while oy <= Int32(2)
                    ox::Int32 = Int32(-2)
                    while ox <= Int32(2)
                        if ox != Int32(0) || oy != Int32(0)
                            nx::Int32 = x + ox * Int32(3)
                            ny::Int32 = y + oy * Int32(3)
                            if nx >= Int32(0) && ny >= Int32(0) && nx < state.width && ny < state.height
                                nz::Float64 = unsafe_load(f64_at(state.zbuffer, ny * state.width + nx))
                                samples += Int32(1)
                                if nz > z + 0.01
                                    blocked += Int32(1)
                                end
                            end
                        end
                        ox += Int32(1)
                    end
                    oy += Int32(1)
                end
                if samples > Int32(0) && blocked > Int32(0)
                    fb_y::Int32 = state.height - Int32(1) - y
                    pixel::UInt32 = unsafe_load(fb_pixel_ptr(fb.pixels, fb_y * fb.width + x))
                    factor::Float64 = 1.0 - 0.55 * Float64(blocked) / Float64(samples)
                    r::Int32 = f64_to_i32(Float64((pixel >> 16) & UInt32(255)) * factor)
                    g::Int32 = f64_to_i32(Float64((pixel >> 8) & UInt32(255)) * factor)
                    b::Int32 = f64_to_i32(Float64(pixel & UInt32(255)) * factor)
                    unsafe_store!(fb_pixel_ptr(fb.pixels, fb_y * fb.width + x), pack_argb(UInt8(255), color_u8(r), color_u8(g), color_u8(b)))
                end
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function render3d_apply_toon_edges(state::Ptr{Render3D}, y0::Int32, y1::Int32)
    if state.shading != JG_SHADE_TOON
        return
    end
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL) || fb.pixels == Ptr{UInt32}(C_NULL)
        return
    end
    y::Int32 = y0
    if y < Int32(1)
        y = Int32(1)
    end
    y_end::Int32 = y1
    if y_end > state.height - Int32(2)
        y_end = state.height - Int32(2)
    end
    while y <= y_end
        x::Int32 = Int32(1)
        while x < state.width - Int32(1)
            z00::Float64 = unsafe_load(f64_at(state.zbuffer, (y - Int32(1)) * state.width + (x - Int32(1))))
            z01::Float64 = unsafe_load(f64_at(state.zbuffer, (y - Int32(1)) * state.width + x))
            z02::Float64 = unsafe_load(f64_at(state.zbuffer, (y - Int32(1)) * state.width + (x + Int32(1))))
            z10::Float64 = unsafe_load(f64_at(state.zbuffer, y * state.width + (x - Int32(1))))
            z12::Float64 = unsafe_load(f64_at(state.zbuffer, y * state.width + (x + Int32(1))))
            z20::Float64 = unsafe_load(f64_at(state.zbuffer, (y + Int32(1)) * state.width + (x - Int32(1))))
            z21::Float64 = unsafe_load(f64_at(state.zbuffer, (y + Int32(1)) * state.width + x))
            z22::Float64 = unsafe_load(f64_at(state.zbuffer, (y + Int32(1)) * state.width + (x + Int32(1))))
            zc::Float64 = unsafe_load(f64_at(state.zbuffer, y * state.width + x))
            if zc > -1.0e20
                gx::Float64 = -z00 + z02 - 2.0 * z10 + 2.0 * z12 - z20 + z22
                gy::Float64 = -z00 - 2.0 * z01 - z02 + z20 + 2.0 * z21 + z22
                mag::Float64 = llvm_sqrt(gx * gx + gy * gy)
                if mag > 0.08
                    fb_y::Int32 = state.height - Int32(1) - y
                    unsafe_store!(fb_pixel_ptr(fb.pixels, fb_y * fb.width + x), pack_argb(UInt8(255), UInt8(8), UInt8(8), UInt8(8)))
                end
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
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

function render3d_begin()
    state::Ptr{Render3D} = render3d_state()
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if state == Ptr{Render3D}(C_NULL) || fb == Ptr{SoftFramebuffer}(C_NULL)
        return
    end
    if render3d_resize!(state, fb.width, fb.height) == Int32(0)
        return
    end
    state.queue_count = Int32(0)
    state.floor_on = Int32(0)
    render3d_clear_depth(state.zbuffer, state.width, state.height)
    render3d_clear_depth(state.shadow, state.width, state.height)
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
    if state == Ptr{Render3D}(C_NULL) || state.zbuffer == Ptr{Float64}(C_NULL)
        return
    end
    dx::Float64 = state.eye_x - state.center_x
    dy::Float64 = state.eye_y - state.center_y
    dz::Float64 = state.eye_z - state.center_z
    focal::Float64 = llvm_sqrt(dx * dx + dy * dy + dz * dz)
    render3d_build_viewport(state)
    render3d_build_perspective(state, focal)
    i::Int32 = Int32(0)
    model::Ptr{Model3D} = Ptr{Model3D}(C_NULL)

    if state.shadows == Int32(1)
        render3d_lookat_matrix(state, state.light_x, state.light_y, state.light_z, state.center_x, state.center_y, state.center_z)
        ldx::Float64 = state.light_x - state.center_x
        ldy::Float64 = state.light_y - state.center_y
        ldz::Float64 = state.light_z - state.center_z
        render3d_build_perspective(state, llvm_sqrt(ldx * ldx + ldy * ldy + ldz * ldz))
        i = Int32(0)
        while i < state.queue_count
            model = model_get(unsafe_load(i32_at(state.queue, i)))
            if model != Ptr{Model3D}(C_NULL)
                render3d_draw_model_pass(state, model, state.light_mvp, state.shadow, Int32(1))
            end
            i += Int32(1)
        end
        render3d_draw_floor_pass(state, state.light_mvp, state.shadow, Int32(1))
        render3d_build_perspective(state, focal)
    end

    render3d_lookat_matrix(state, state.eye_x, state.eye_y, state.eye_z, state.center_x, state.center_y, state.center_z)
    i = Int32(0)
    while i < state.queue_count
        model = model_get(unsafe_load(i32_at(state.queue, i)))
        if model != Ptr{Model3D}(C_NULL)
            render3d_draw_model_pass(state, model, state.camera_mvp, state.zbuffer, Int32(0))
        end
        i += Int32(1)
    end
    render3d_draw_floor_pass(state, state.camera_mvp, state.zbuffer, Int32(0))
    render3d_ensure_threads(state)
    bands::Int32 = state.threads
    if bands > state.height
        bands = state.height
    end
    if bands < Int32(1)
        bands = Int32(1)
    end
    state.job_bands = bands
    if state.occlusion == Int32(1)
        state.job_kind = Int32(1)
        llvm_jg_threads_run(Int32(1), bands)
    end
    if state.shading == JG_SHADE_TOON
        state.job_kind = Int32(2)
        llvm_jg_threads_run(Int32(1), bands)
    end
    return
end

function render3d_post_band(band::Int32)
    state::Ptr{Render3D} = llvm_get_render3d()
    if state == Ptr{Render3D}(C_NULL) || state.job_bands < Int32(1)
        return
    end
    y0::Int32 = f64_to_i32(Float64(band) * Float64(state.height) / Float64(state.job_bands))
    y1::Int32 = f64_to_i32(Float64(band + Int32(1)) * Float64(state.height) / Float64(state.job_bands)) - Int32(1)
    if state.job_kind == Int32(1)
        render3d_apply_occlusion(state, y0, y1)
    elseif state.job_kind == Int32(2)
        render3d_apply_toon_edges(state, y0, y1)
    end
    return
end

function render3d_set_threads(count::Int32)
    state::Ptr{Render3D} = render3d_state()
    if state == Ptr{Render3D}(C_NULL)
        return
    end
    llvm_jg_threads_set(count)
    state.threads = llvm_jg_threads_count()
    if state.threads < Int32(1)
        state.threads = Int32(1)
    end
    return
end
