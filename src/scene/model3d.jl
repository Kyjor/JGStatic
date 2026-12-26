const MODEL3D_CAP = Int32(16)
const MODEL3D_FILE_MAX = UInt32(16 * 1024 * 1024)

struct ModelVec3
    x::Float64
    y::Float64
    z::Float64
end

struct ModelUV
    u::Float64
    v::Float64
end

struct ModelFace
    v0::Int32
    v1::Int32
    v2::Int32
    t0::Int32
    t1::Int32
    t2::Int32
    n0::Int32
    n1::Int32
    n2::Int32
end

struct Model3D
    vertices::Ptr{ModelVec3}
    vertex_count::Int32
    vertex_capacity::Int32
    uvs::Ptr{ModelUV}
    uv_count::Int32
    uv_capacity::Int32
    normals::Ptr{ModelVec3}
    normal_count::Int32
    normal_capacity::Int32
    faces::Ptr{ModelFace}
    face_count::Int32
    face_capacity::Int32
    diffuse::Ptr{SDL_Surface}
    normal_map::Ptr{SDL_Surface}
    specular::Ptr{SDL_Surface}
    tx::Float64
    ty::Float64
    tz::Float64
    yaw::Float64
    pitch::Float64
    roll::Float64
    scale::Float64
    used::Int32
end

function model3d_slot(do_set::Int32, value::UInt64)::UInt64
    return Base.llvmcall(("""
        @g_model3d = global i64 0
        define i64 @main(i32 %do_set, i64 %value) {
        entry:
            %set = icmp ne i32 %do_set, 0
            br i1 %set, label %write, label %read
        write:
            store i64 %value, i64* @g_model3d
            ret i64 %value
        read:
            %v = load i64, i64* @g_model3d
            ret i64 %v
        }
    """, "main"), UInt64, Tuple{Int32, UInt64}, do_set, value)
end

function llvm_set_model3d(models::Ptr{Model3D})
    handle::UInt64 = reinterpret(UInt64, models)
    Base.llvmcall(("""
        declare i64 @model3d_slot(i32, i64) nounwind
        define void @main(i64 %value) {
        entry:
            call i64 @model3d_slot(i32 1, i64 %value)
            ret void
        }
    """, "main"), Cvoid, Tuple{UInt64}, handle)
    return
end

function llvm_get_model3d()::Ptr{Model3D}
    handle::UInt64 = Base.llvmcall(("""
        declare i64 @model3d_slot(i32, i64) nounwind
        define i64 @main() {
        entry:
            %r = call i64 @model3d_slot(i32 0, i64 0)
            ret i64 %r
        }
    """, "main"), UInt64, Tuple{},)
    return reinterpret(Ptr{Model3D}, handle)
end

@inline function model_elem_ptr(ptr::Ptr{T}, index::Int32)::Ptr{T} where {T}
    return ptr + Int(index) * sizeof(T)
end

@inline function model_i32_ptr(ptr::Ptr{Int32}, index::Int32)::Ptr{Int32}
    return ptr + Int(index) * 4
end

function model_blank()::Model3D
    return Model3D(
        Ptr{ModelVec3}(C_NULL), Int32(0), Int32(0),
        Ptr{ModelUV}(C_NULL), Int32(0), Int32(0),
        Ptr{ModelVec3}(C_NULL), Int32(0), Int32(0),
        Ptr{ModelFace}(C_NULL), Int32(0), Int32(0),
        Ptr{SDL_Surface}(C_NULL), Ptr{SDL_Surface}(C_NULL), Ptr{SDL_Surface}(C_NULL),
        0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, Int32(0),
    )
end

function model_table()::Ptr{Model3D}
    models::Ptr{Model3D} = llvm_get_model3d()
    if models != Ptr{Model3D}(C_NULL)
        return models
    end
    models = Ptr{Model3D}(wasm_malloc(UInt32(sizeof(Model3D)) * (MODEL3D_CAP % UInt32)))
    if models == Ptr{Model3D}(C_NULL)
        return models
    end
    i::Int32 = Int32(0)
    while i < MODEL3D_CAP
        unsafe_store!(model_elem_ptr(models, i), model_blank())
        i += Int32(1)
    end
    llvm_set_model3d(models)
    return models
end

function model_get(id::Int32)::Ptr{Model3D}
    models::Ptr{Model3D} = model_table()
    if models == Ptr{Model3D}(C_NULL) || id < Int32(0) || id >= MODEL3D_CAP
        return Ptr{Model3D}(C_NULL)
    end
    slot::Ptr{Model3D} = model_elem_ptr(models, id)
    if slot.used == Int32(0)
        return Ptr{Model3D}(C_NULL)
    end
    return slot
end

function model_free_surface(surface::Ptr{SDL_Surface})
    if surface != Ptr{SDL_Surface}(C_NULL)
        llvm_SDL_FreeSurface(surface)
    end
    return
end

function model_clear!(model::Ptr{Model3D})
    if model == Ptr{Model3D}(C_NULL)
        return
    end
    if model.vertices != Ptr{ModelVec3}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.vertices))
    end
    if model.uvs != Ptr{ModelUV}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.uvs))
    end
    if model.normals != Ptr{ModelVec3}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.normals))
    end
    if model.faces != Ptr{ModelFace}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.faces))
    end
    model_free_surface(model.diffuse)
    model_free_surface(model.normal_map)
    model_free_surface(model.specular)
    unsafe_store!(model, model_blank())
    return
end

function llvm_atan2(y::Float64, x::Float64)::Float64
    return Base.llvmcall(("""
        declare double @atan2(double, double) nounwind
        define double @main(double %y, double %x) {
        entry:
            %r = call double @atan2(double %y, double %x)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64, Float64}, y, x)
end

function llvm_asin(x::Float64)::Float64
    return Base.llvmcall(("""
        declare double @asin(double) nounwind
        define double @main(double %x) {
        entry:
            %r = call double @asin(double %x)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64}, x)
end

function llvm_pow(x::Float64, y::Float64)::Float64
    return Base.llvmcall(("""
        declare double @pow(double, double) nounwind
        define double @main(double %x, double %y) {
        entry:
            %r = call double @pow(double %x, double %y)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64, Float64}, x, y)
end

function llvm_fabs(x::Float64)::Float64
    return Base.llvmcall(("""
        declare double @llvm.fabs.f64(double) nounwind
        define double @main(double %x) {
        entry:
            %r = call double @llvm.fabs.f64(double %x)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64}, x)
end

function model_grow_vertices!(model::Ptr{Model3D}, min_capacity::Int32)::Int32
    capacity::Int32 = model.vertex_capacity
    if capacity >= min_capacity
        return Int32(1)
    end
    if capacity <= Int32(0)
        capacity = Int32(64)
    end
    while capacity < min_capacity
        capacity += capacity
    end
    next::Ptr{ModelVec3} = Ptr{ModelVec3}(wasm_malloc((capacity % UInt32) * UInt32(sizeof(ModelVec3))))
    if next == Ptr{ModelVec3}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.vertex_count
        unsafe_store!(model_elem_ptr(next, i), unsafe_load(model_elem_ptr(model.vertices, i)))
        i += Int32(1)
    end
    if model.vertices != Ptr{ModelVec3}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.vertices))
    end
    model.vertices = next
    model.vertex_capacity = capacity
    return Int32(1)
end

function model_grow_normals!(model::Ptr{Model3D}, min_capacity::Int32)::Int32
    capacity::Int32 = model.normal_capacity
    if capacity >= min_capacity
        return Int32(1)
    end
    if capacity <= Int32(0)
        capacity = Int32(64)
    end
    while capacity < min_capacity
        capacity += capacity
    end
    next::Ptr{ModelVec3} = Ptr{ModelVec3}(wasm_malloc((capacity % UInt32) * UInt32(sizeof(ModelVec3))))
    if next == Ptr{ModelVec3}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.normal_count
        unsafe_store!(model_elem_ptr(next, i), unsafe_load(model_elem_ptr(model.normals, i)))
        i += Int32(1)
    end
    if model.normals != Ptr{ModelVec3}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.normals))
    end
    model.normals = next
    model.normal_capacity = capacity
    return Int32(1)
end

function model_grow_uvs!(model::Ptr{Model3D}, min_capacity::Int32)::Int32
    capacity::Int32 = model.uv_capacity
    if capacity >= min_capacity
        return Int32(1)
    end
    if capacity <= Int32(0)
        capacity = Int32(64)
    end
    while capacity < min_capacity
        capacity += capacity
    end
    next::Ptr{ModelUV} = Ptr{ModelUV}(wasm_malloc((capacity % UInt32) * UInt32(sizeof(ModelUV))))
    if next == Ptr{ModelUV}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.uv_count
        unsafe_store!(model_elem_ptr(next, i), unsafe_load(model_elem_ptr(model.uvs, i)))
        i += Int32(1)
    end
    if model.uvs != Ptr{ModelUV}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.uvs))
    end
    model.uvs = next
    model.uv_capacity = capacity
    return Int32(1)
end

function model_grow_faces!(model::Ptr{Model3D}, min_capacity::Int32)::Int32
    capacity::Int32 = model.face_capacity
    if capacity >= min_capacity
        return Int32(1)
    end
    if capacity <= Int32(0)
        capacity = Int32(128)
    end
    while capacity < min_capacity
        capacity += capacity
    end
    next::Ptr{ModelFace} = Ptr{ModelFace}(wasm_malloc((capacity % UInt32) * UInt32(sizeof(ModelFace))))
    if next == Ptr{ModelFace}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.face_count
        unsafe_store!(model_elem_ptr(next, i), unsafe_load(model_elem_ptr(model.faces, i)))
        i += Int32(1)
    end
    if model.faces != Ptr{ModelFace}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.faces))
    end
    model.faces = next
    model.face_capacity = capacity
    return Int32(1)
end

function model_push_vertex!(model::Ptr{Model3D}, x::Float64, y::Float64, z::Float64)::Int32
    next_index::Int32 = model.vertex_count
    if model_grow_vertices!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(model_elem_ptr(model.vertices, next_index), ModelVec3(x, y, z))
    model.vertex_count = next_index + Int32(1)
    return Int32(1)
end

function model_push_normal!(model::Ptr{Model3D}, x::Float64, y::Float64, z::Float64)::Int32
    next_index::Int32 = model.normal_count
    if model_grow_normals!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(model_elem_ptr(model.normals, next_index), ModelVec3(x, y, z))
    model.normal_count = next_index + Int32(1)
    return Int32(1)
end

function model_push_uv!(model::Ptr{Model3D}, u::Float64, v::Float64)::Int32
    next_index::Int32 = model.uv_count
    if model_grow_uvs!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(model_elem_ptr(model.uvs, next_index), ModelUV(u, v))
    model.uv_count = next_index + Int32(1)
    return Int32(1)
end

function model_push_face!(model::Ptr{Model3D}, face::ModelFace)::Int32
    if face.v0 == face.v1 || face.v1 == face.v2 || face.v2 == face.v0
        return Int32(1)
    end
    if face.v0 < Int32(0) || face.v1 < Int32(0) || face.v2 < Int32(0)
        return Int32(1)
    end
    if face.v0 >= model.vertex_count || face.v1 >= model.vertex_count || face.v2 >= model.vertex_count
        return Int32(1)
    end
    next_index::Int32 = model.face_count
    if model_grow_faces!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(model_elem_ptr(model.faces, next_index), face)
    model.face_count = next_index + Int32(1)
    return Int32(1)
end

function model_skip_line!(c::Ptr{JsonCursor})
    while true
        b::UInt8 = peek(c)
        if b == UInt8(0)
            return
        end
        bump!(c)
        if b == UInt8('\n')
            return
        end
    end
end

function model_read_index!(c::Ptr{JsonCursor}, count::Int32)::Int32
    b::UInt8 = peek(c)
    if b == UInt8(0) || b == UInt8('/') || b == UInt8(' ') || b == UInt8('\t') || b == UInt8('\n') || b == UInt8('\r')
        return Int32(-1)
    end
    sign::Int32 = Int32(1)
    if b == UInt8('-')
        sign = Int32(-1)
        bump!(c)
    elseif b == UInt8('+')
        bump!(c)
    end
    b = peek(c)
    if b < UInt8('0') || b > UInt8('9')
        return Int32(-1)
    end
    raw::Int32 = Int32(0)
    while true
        b = peek(c)
        if b < UInt8('0') || b > UInt8('9')
            break
        end
        raw = raw * Int32(10) + Int32(b - UInt8('0'))
        bump!(c)
    end
    value::Int32 = sign * raw
    if value > Int32(0)
        return value - Int32(1)
    end
    if value < Int32(0)
        return count + value
    end
    return Int32(-1)
end

function model_read_face_corner!(c::Ptr{JsonCursor}, model::Ptr{Model3D}, out::Ptr{Int32})::Int32
    while true
        b::UInt8 = peek(c)
        if b != UInt8(' ') && b != UInt8('\t')
            break
        end
        bump!(c)
    end
    b = peek(c)
    if b == UInt8(0) || b == UInt8('\n') || b == UInt8('\r') || b == UInt8('#')
        return Int32(0)
    end
    v::Int32 = model_read_index!(c, model.vertex_count)
    t::Int32 = Int32(-1)
    n::Int32 = Int32(-1)
    if peek(c) == UInt8('/')
        bump!(c)
        if peek(c) != UInt8('/')
            t = model_read_index!(c, model.uv_count)
        end
        if peek(c) == UInt8('/')
            bump!(c)
            n = model_read_index!(c, model.normal_count)
        end
    end
    unsafe_store!(model_i32_ptr(out, Int32(0)), v)
    unsafe_store!(model_i32_ptr(out, Int32(1)), t)
    unsafe_store!(model_i32_ptr(out, Int32(2)), n)
    return Int32(1)
end

function model_face_normal(model::Ptr{Model3D}, face::ModelFace)::ModelVec3
    a::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, face.v0))
    b::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, face.v1))
    c::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, face.v2))
    e1x::Float64 = b.x - a.x
    e1y::Float64 = b.y - a.y
    e1z::Float64 = b.z - a.z
    e2x::Float64 = c.x - a.x
    e2y::Float64 = c.y - a.y
    e2z::Float64 = c.z - a.z
    return ModelVec3(e1y * e2z - e1z * e2y, e1z * e2x - e1x * e2z, e1x * e2y - e1y * e2x)
end

function model_normalize(v::ModelVec3)::ModelVec3
    len::Float64 = llvm_sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
    if len <= 1.0e-12
        return ModelVec3(0.0, 1.0, 0.0)
    end
    return ModelVec3(v.x / len, v.y / len, v.z / len)
end

function model_build_missing_attributes!(model::Ptr{Model3D})::Int32
    need_normals::Int32 = Int32(0)
    need_uvs::Int32 = Int32(0)
    i::Int32 = Int32(0)
    while i < model.face_count
        face::ModelFace = unsafe_load(model_elem_ptr(model.faces, i))
        if face.n0 < Int32(0) || face.n1 < Int32(0) || face.n2 < Int32(0)
            need_normals = Int32(1)
        end
        if face.t0 < Int32(0) || face.t1 < Int32(0) || face.t2 < Int32(0)
            need_uvs = Int32(1)
        end
        i += Int32(1)
    end
    if need_normals == Int32(1)
        if model_grow_normals!(model, model.vertex_count) == Int32(0)
            return Int32(0)
        end
        i = Int32(0)
        while i < model.vertex_count
            unsafe_store!(model_elem_ptr(model.normals, i), ModelVec3(0.0, 0.0, 0.0))
            i += Int32(1)
        end
        model.normal_count = model.vertex_count
        i = Int32(0)
        while i < model.face_count
            face = unsafe_load(model_elem_ptr(model.faces, i))
            n::ModelVec3 = model_face_normal(model, face)
            a::ModelVec3 = unsafe_load(model_elem_ptr(model.normals, face.v0))
            b::ModelVec3 = unsafe_load(model_elem_ptr(model.normals, face.v1))
            c::ModelVec3 = unsafe_load(model_elem_ptr(model.normals, face.v2))
            unsafe_store!(model_elem_ptr(model.normals, face.v0), ModelVec3(a.x + n.x, a.y + n.y, a.z + n.z))
            unsafe_store!(model_elem_ptr(model.normals, face.v1), ModelVec3(b.x + n.x, b.y + n.y, b.z + n.z))
            unsafe_store!(model_elem_ptr(model.normals, face.v2), ModelVec3(c.x + n.x, c.y + n.y, c.z + n.z))
            i += Int32(1)
        end
        i = Int32(0)
        while i < model.normal_count
            unsafe_store!(model_elem_ptr(model.normals, i), model_normalize(unsafe_load(model_elem_ptr(model.normals, i))))
            i += Int32(1)
        end
        i = Int32(0)
        while i < model.face_count
            face = unsafe_load(model_elem_ptr(model.faces, i))
            unsafe_store!(model_elem_ptr(model.faces, i), ModelFace(face.v0, face.v1, face.v2, face.t0, face.t1, face.t2, face.v0, face.v1, face.v2))
            i += Int32(1)
        end
    end
    if need_uvs == Int32(1)
        if model_grow_uvs!(model, model.vertex_count) == Int32(0)
            return Int32(0)
        end
        i = Int32(0)
        while i < model.vertex_count
            p::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, i))
            radius::Float64 = llvm_sqrt(p.x * p.x + p.y * p.y + p.z * p.z)
            u::Float64 = 0.5
            v::Float64 = 0.5
            if radius > 1.0e-8
                u = 0.5 + llvm_atan2(p.z, p.x) / 6.283185307179586
                ny::Float64 = p.y / radius
                if ny > 1.0
                    ny = 1.0
                elseif ny < -1.0
                    ny = -1.0
                end
                v = 0.5 - llvm_asin(ny) / 3.141592653589793
            end
            unsafe_store!(model_elem_ptr(model.uvs, i), ModelUV(u, v))
            i += Int32(1)
        end
        model.uv_count = model.vertex_count
        i = Int32(0)
        while i < model.face_count
            face = unsafe_load(model_elem_ptr(model.faces, i))
            t0::Int32 = face.t0
            t1::Int32 = face.t1
            t2::Int32 = face.t2
            if t0 < Int32(0)
                t0 = face.v0
            end
            if t1 < Int32(0)
                t1 = face.v1
            end
            if t2 < Int32(0)
                t2 = face.v2
            end
            unsafe_store!(model_elem_ptr(model.faces, i), ModelFace(face.v0, face.v1, face.v2, t0, t1, t2, face.n0, face.n1, face.n2))
            i += Int32(1)
        end
    end
    return Int32(1)
end

function model_orient_faces!(model::Ptr{Model3D})
    count::Int32 = model.face_count
    if count <= Int32(0)
        return
    end
    seen::Ptr{UInt8} = Ptr{UInt8}(wasm_malloc(count % UInt32))
    queue::Ptr{Int32} = Ptr{Int32}(wasm_malloc((count % UInt32) * UInt32(4)))
    component::Ptr{Int32} = Ptr{Int32}(wasm_malloc((count % UInt32) * UInt32(4)))
    if seen == Ptr{UInt8}(C_NULL) || queue == Ptr{Int32}(C_NULL) || component == Ptr{Int32}(C_NULL)
        if seen != Ptr{UInt8}(C_NULL)
            wasm_free(Ptr{Cvoid}(seen))
        end
        if queue != Ptr{Int32}(C_NULL)
            wasm_free(Ptr{Cvoid}(queue))
        end
        if component != Ptr{Int32}(C_NULL)
            wasm_free(Ptr{Cvoid}(component))
        end
        return
    end
    i::Int32 = Int32(0)
    while i < count
        unsafe_store!(seen + Int(i), UInt8(0))
        i += Int32(1)
    end
    start::Int32 = Int32(0)
    while start < count
        if unsafe_load(seen + Int(start)) == UInt8(0)
            head::Int32 = Int32(0)
            tail::Int32 = Int32(0)
            unsafe_store!(model_elem_ptr(queue, tail), start)
            tail += Int32(1)
            unsafe_store!(seen + Int(start), UInt8(1))
            component_count::Int32 = Int32(0)
            while head < tail
                current::Int32 = unsafe_load(model_elem_ptr(queue, head))
                head += Int32(1)
                unsafe_store!(model_elem_ptr(component, component_count), current)
                component_count += Int32(1)
                face::ModelFace = unsafe_load(model_elem_ptr(model.faces, current))
                edge::Int32 = Int32(0)
                while edge < Int32(3)
                    ea::Int32 = face.v0
                    eb::Int32 = face.v1
                    if edge == Int32(1)
                        ea = face.v1
                        eb = face.v2
                    elseif edge == Int32(2)
                        ea = face.v2
                        eb = face.v0
                    end
                    other::Int32 = Int32(0)
                    while other < count
                        if other != current
                            oface::ModelFace = unsafe_load(model_elem_ptr(model.faces, other))
                            same::Int32 = Int32(0)
                            opposite::Int32 = Int32(0)
                            if (oface.v0 == ea && oface.v1 == eb) || (oface.v1 == ea && oface.v2 == eb) || (oface.v2 == ea && oface.v0 == eb)
                                same = Int32(1)
                            elseif (oface.v0 == eb && oface.v1 == ea) || (oface.v1 == eb && oface.v2 == ea) || (oface.v2 == eb && oface.v0 == ea)
                                opposite = Int32(1)
                            end
                            if same == Int32(1) || opposite == Int32(1)
                                if same == Int32(1) && unsafe_load(seen + Int(other)) == UInt8(0)
                                    unsafe_store!(model_elem_ptr(model.faces, other), ModelFace(oface.v0, oface.v2, oface.v1, oface.t0, oface.t2, oface.t1, oface.n0, oface.n2, oface.n1))
                                end
                                if unsafe_load(seen + Int(other)) == UInt8(0)
                                    unsafe_store!(seen + Int(other), UInt8(1))
                                    unsafe_store!(model_elem_ptr(queue, tail), other)
                                    tail += Int32(1)
                                end
                            end
                        end
                        other += Int32(1)
                    end
                    edge += Int32(1)
                end
            end
            volume::Float64 = 0.0
            ci::Int32 = Int32(0)
            while ci < component_count
                face = unsafe_load(model_elem_ptr(model.faces, unsafe_load(model_elem_ptr(component, ci))))
                va::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, face.v0))
                vb::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, face.v1))
                vc::ModelVec3 = unsafe_load(model_elem_ptr(model.vertices, face.v2))
                volume += va.x * (vb.y * vc.z - vb.z * vc.y) + va.y * (vb.z * vc.x - vb.x * vc.z) + va.z * (vb.x * vc.y - vb.y * vc.x)
                ci += Int32(1)
            end
            if volume < 0.0
                ci = Int32(0)
                while ci < component_count
                    index::Int32 = unsafe_load(model_elem_ptr(component, ci))
                    face = unsafe_load(model_elem_ptr(model.faces, index))
                    unsafe_store!(model_elem_ptr(model.faces, index), ModelFace(face.v0, face.v2, face.v1, face.t0, face.t2, face.t1, face.n0, face.n2, face.n1))
                    ci += Int32(1)
                end
            end
        end
        start += Int32(1)
    end
    wasm_free(Ptr{Cvoid}(seen))
    wasm_free(Ptr{Cvoid}(queue))
    wasm_free(Ptr{Cvoid}(component))
    return
end

function model_load_texture(path::Ptr{UInt8})::Ptr{SDL_Surface}
    if path == Ptr{UInt8}(C_NULL)
        return Ptr{SDL_Surface}(C_NULL)
    end
    surface::Ptr{SDL_Surface} = llvm_IMG_Load(path)
    if surface == Ptr{SDL_Surface}(C_NULL)
        return surface
    end
    converted::Ptr{SDL_Surface} = llvm_SDL_ConvertSurfaceFormat(surface, UInt32(SDL_PIXELFORMAT_ARGB8888))
    llvm_SDL_FreeSurface(surface)
    return converted
end

function model_load(path::Ptr{UInt8})::Int32
    models::Ptr{Model3D} = model_table()
    if models == Ptr{Model3D}(C_NULL) || path == Ptr{UInt8}(C_NULL)
        return Int32(-1)
    end
    id::Int32 = Int32(0)
    slot::Ptr{Model3D} = Ptr{Model3D}(C_NULL)
    while id < MODEL3D_CAP
        candidate::Ptr{Model3D} = model_elem_ptr(models, id)
        if candidate.used == Int32(0)
            slot = candidate
            break
        end
        id += Int32(1)
    end
    if slot == Ptr{Model3D}(C_NULL)
        return Int32(-1)
    end
    model_clear!(slot)

    file::FileBytes = read_file(path)
    if file.ptr == Ptr{UInt8}(C_NULL) || file.len == UInt32(0) || file.len > MODEL3D_FILE_MAX
        return Int32(-1)
    end
    cmem::Ptr{JsonCursor} = Ptr{JsonCursor}(wasm_malloc(UInt32(sizeof(JsonCursor))))
    corners::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(128 * 3 * 4)))
    if cmem == Ptr{JsonCursor}(C_NULL) || corners == Ptr{Int32}(C_NULL)
        if cmem != Ptr{JsonCursor}(C_NULL)
            wasm_free(Ptr{Cvoid}(cmem))
        end
        if corners != Ptr{Int32}(C_NULL)
            wasm_free(Ptr{Cvoid}(corners))
        end
        wasm_free(file.ptr)
        return Int32(-1)
    end
    unsafe_store!(cmem, JsonCursor(file.ptr, file.len, UInt32(0)))

    ok::Int32 = Int32(1)
    while ok == Int32(1) && cmem.pos < cmem.length
        skip_ws!(cmem)
        if cmem.pos >= cmem.length
            break
        end
        b0::UInt8 = peek(cmem)
        if b0 == UInt8('#')
            model_skip_line!(cmem)
        elseif b0 == UInt8('v')
            bump!(cmem)
            b1::UInt8 = peek(cmem)
            if b1 == UInt8(' ') || b1 == UInt8('\t')
                x::Float64 = read_number!(cmem)
                y::Float64 = read_number!(cmem)
                z::Float64 = read_number!(cmem)
                ok = model_push_vertex!(slot, x, y, z)
                model_skip_line!(cmem)
            elseif b1 == UInt8('t')
                bump!(cmem)
                u::Float64 = read_number!(cmem)
                v::Float64 = read_number!(cmem)
                ok = model_push_uv!(slot, u, v)
                model_skip_line!(cmem)
            elseif b1 == UInt8('n')
                bump!(cmem)
                nx::Float64 = read_number!(cmem)
                ny::Float64 = read_number!(cmem)
                nz::Float64 = read_number!(cmem)
                ok = model_push_normal!(slot, nx, ny, nz)
                model_skip_line!(cmem)
            else
                model_skip_line!(cmem)
            end
        elseif b0 == UInt8('f')
            bump!(cmem)
            corner_count::Int32 = Int32(0)
            while corner_count < Int32(128)
                if model_read_face_corner!(cmem, slot, model_i32_ptr(corners, corner_count * Int32(3))) == Int32(0)
                    break
                end
                corner_count += Int32(1)
            end
            if corner_count >= Int32(3)
                i0v::Int32 = unsafe_load(model_i32_ptr(corners, Int32(0)))
                i0t::Int32 = unsafe_load(model_i32_ptr(corners, Int32(1)))
                i0n::Int32 = unsafe_load(model_i32_ptr(corners, Int32(2)))
                fi::Int32 = Int32(1)
                while fi + Int32(1) < corner_count
                    base1::Int32 = fi * Int32(3)
                    base2::Int32 = (fi + Int32(1)) * Int32(3)
                    ok = model_push_face!(slot, ModelFace(
                        i0v,
                        unsafe_load(model_i32_ptr(corners, base1)),
                        unsafe_load(model_i32_ptr(corners, base2)),
                        i0t,
                        unsafe_load(model_i32_ptr(corners, base1 + Int32(1))),
                        unsafe_load(model_i32_ptr(corners, base2 + Int32(1))),
                        i0n,
                        unsafe_load(model_i32_ptr(corners, base1 + Int32(2))),
                        unsafe_load(model_i32_ptr(corners, base2 + Int32(2))),
                    ))
                    if ok == Int32(0)
                        break
                    end
                    fi += Int32(1)
                end
            end
            model_skip_line!(cmem)
        else
            model_skip_line!(cmem)
        end
    end

    wasm_free(Ptr{Cvoid}(cmem))
    wasm_free(Ptr{Cvoid}(corners))
    wasm_free(file.ptr)

    if ok == Int32(0) || slot.vertex_count <= Int32(0) || slot.face_count <= Int32(0)
        model_clear!(slot)
        return Int32(-1)
    end
    model_orient_faces!(slot)
    if model_build_missing_attributes!(slot) == Int32(0)
        model_clear!(slot)
        return Int32(-1)
    end
    slot.scale = 1.0
    slot.used = Int32(1)
    return id
end

function model_unload(id::Int32)
    models::Ptr{Model3D} = llvm_get_model3d()
    if models == Ptr{Model3D}(C_NULL) || id < Int32(0) || id >= MODEL3D_CAP
        return
    end
    model_clear!(model_elem_ptr(models, id))
    return
end

function model_set_diffuse(id::Int32, path::Ptr{UInt8})::Int32
    model::Ptr{Model3D} = model_get(id)
    if model == Ptr{Model3D}(C_NULL)
        return Int32(0)
    end
    model_free_surface(model.diffuse)
    model.diffuse = model_load_texture(path)
    if model.diffuse == Ptr{SDL_Surface}(C_NULL)
        return Int32(0)
    end
    return Int32(1)
end

function model_set_normal_map(id::Int32, path::Ptr{UInt8})::Int32
    model::Ptr{Model3D} = model_get(id)
    if model == Ptr{Model3D}(C_NULL)
        return Int32(0)
    end
    model_free_surface(model.normal_map)
    model.normal_map = model_load_texture(path)
    if model.normal_map == Ptr{SDL_Surface}(C_NULL)
        return Int32(0)
    end
    return Int32(1)
end

function model_set_specular_map(id::Int32, path::Ptr{UInt8})::Int32
    model::Ptr{Model3D} = model_get(id)
    if model == Ptr{Model3D}(C_NULL)
        return Int32(0)
    end
    model_free_surface(model.specular)
    model.specular = model_load_texture(path)
    if model.specular == Ptr{SDL_Surface}(C_NULL)
        return Int32(0)
    end
    return Int32(1)
end

function model_set_transform(id::Int32, x::Float64, y::Float64, z::Float64, yaw::Float64, pitch::Float64, roll::Float64, scale::Float64)
    model::Ptr{Model3D} = model_get(id)
    if model == Ptr{Model3D}(C_NULL)
        return
    end
    model.tx = x
    model.ty = y
    model.tz = z
    model.yaw = yaw
    model.pitch = pitch
    model.roll = roll
    if scale == 0.0
        scale = 1.0
    end
    model.scale = scale
    return
end

function model_face_count(id::Int32)::Int32
    model::Ptr{Model3D} = model_get(id)
    if model == Ptr{Model3D}(C_NULL)
        return Int32(0)
    end
    return model.face_count
end
