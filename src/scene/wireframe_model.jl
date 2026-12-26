const MODEL_FILE_MAX = UInt32(16 * 1024 * 1024)

struct WireVertex
    x::Float64
    y::Float64
    z::Float64
end

struct WireEdge
    a::Int32
    b::Int32
end

struct WireFace
    a::Int32
    b::Int32
    c::Int32
end

struct WireModel
    vertices::Ptr{WireVertex}
    vertex_count::Int32
    vertex_capacity::Int32
    edges::Ptr{WireEdge}
    edge_count::Int32
    edge_capacity::Int32
    faces::Ptr{WireFace}
    face_count::Int32
    face_capacity::Int32
    loaded::Int32
end

function wire_model_slot(do_set::Int32, value::UInt64)::UInt64
    return Base.llvmcall(("""
        @g_wire_model = global i64 0
        define i64 @main(i32 %do_set, i64 %value) {
        entry:
            %set = icmp ne i32 %do_set, 0
            br i1 %set, label %write, label %read
        write:
            store i64 %value, i64* @g_wire_model
            ret i64 %value
        read:
            %v = load i64, i64* @g_wire_model
            ret i64 %v
        }
    """, "main"), UInt64, Tuple{Int32, UInt64}, do_set, value)
end

function llvm_set_wire_model(model::Ptr{WireModel})
    handle::UInt64 = reinterpret(UInt64, model)
    Base.llvmcall(("""
        declare i64 @wire_model_slot(i32, i64) nounwind
        define void @main(i64 %value) {
        entry:
            call i64 @wire_model_slot(i32 1, i64 %value)
            ret void
        }
    """, "main"), Cvoid, Tuple{UInt64}, handle)
    return
end

function llvm_get_wire_model()::Ptr{WireModel}
    handle::UInt64 = Base.llvmcall(("""
        declare i64 @wire_model_slot(i32, i64) nounwind
        define i64 @main() {
        entry:
            %r = call i64 @wire_model_slot(i32 0, i64 0)
            ret i64 %r
        }
    """, "main"), UInt64, Tuple{},)
    return reinterpret(Ptr{WireModel}, handle)
end

@inline function wire_elem_ptr(ptr::Ptr{T}, index::Int32)::Ptr{T} where {T}
    return ptr + Int(index) * sizeof(T)
end

function wire_alloc_vertices(count::Int32)::Ptr{WireVertex}
    if count <= Int32(0)
        return Ptr{WireVertex}(C_NULL)
    end
    bytes::UInt32 = (count % UInt32) * UInt32(sizeof(WireVertex))
    return Ptr{WireVertex}(wasm_malloc(bytes))
end

function wire_alloc_edges(count::Int32)::Ptr{WireEdge}
    if count <= Int32(0)
        return Ptr{WireEdge}(C_NULL)
    end
    bytes::UInt32 = (count % UInt32) * UInt32(sizeof(WireEdge))
    return Ptr{WireEdge}(wasm_malloc(bytes))
end

function wire_alloc_faces(count::Int32)::Ptr{WireFace}
    if count <= Int32(0)
        return Ptr{WireFace}(C_NULL)
    end
    bytes::UInt32 = (count % UInt32) * UInt32(sizeof(WireFace))
    return Ptr{WireFace}(wasm_malloc(bytes))
end

function wire_model()::Ptr{WireModel}
    model::Ptr{WireModel} = llvm_get_wire_model()
    if model != Ptr{WireModel}(C_NULL)
        return model
    end
    model = Ptr{WireModel}(wasm_malloc(UInt32(sizeof(WireModel))))
    if model == Ptr{WireModel}(C_NULL)
        return model
    end
    unsafe_store!(model, WireModel(
        Ptr{WireVertex}(C_NULL), Int32(0), Int32(0),
        Ptr{WireEdge}(C_NULL), Int32(0), Int32(0),
        Ptr{WireFace}(C_NULL), Int32(0), Int32(0),
        Int32(0),
    ))
    llvm_set_wire_model(model)
    return model
end

function wire_model_clear!(model::Ptr{WireModel})
    if model == Ptr{WireModel}(C_NULL)
        return
    end
    if model.vertices != Ptr{WireVertex}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.vertices))
    end
    if model.edges != Ptr{WireEdge}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.edges))
    end
    if model.faces != Ptr{WireFace}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.faces))
    end
    model.vertices = Ptr{WireVertex}(C_NULL)
    model.vertex_count = Int32(0)
    model.vertex_capacity = Int32(0)
    model.edges = Ptr{WireEdge}(C_NULL)
    model.edge_count = Int32(0)
    model.edge_capacity = Int32(0)
    model.faces = Ptr{WireFace}(C_NULL)
    model.face_count = Int32(0)
    model.face_capacity = Int32(0)
    model.loaded = Int32(0)
    return
end

function wire_grow_vertices!(model::Ptr{WireModel}, min_capacity::Int32)::Int32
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
    next::Ptr{WireVertex} = wire_alloc_vertices(capacity)
    if next == Ptr{WireVertex}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.vertex_count
        unsafe_store!(wire_elem_ptr(next, i), unsafe_load(wire_elem_ptr(model.vertices, i)))
        i += Int32(1)
    end
    if model.vertices != Ptr{WireVertex}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.vertices))
    end
    model.vertices = next
    model.vertex_capacity = capacity
    return Int32(1)
end

function wire_grow_edges!(model::Ptr{WireModel}, min_capacity::Int32)::Int32
    capacity::Int32 = model.edge_capacity
    if capacity >= min_capacity
        return Int32(1)
    end
    if capacity <= Int32(0)
        capacity = Int32(128)
    end
    while capacity < min_capacity
        capacity += capacity
    end
    next::Ptr{WireEdge} = wire_alloc_edges(capacity)
    if next == Ptr{WireEdge}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.edge_count
        unsafe_store!(wire_elem_ptr(next, i), unsafe_load(wire_elem_ptr(model.edges, i)))
        i += Int32(1)
    end
    if model.edges != Ptr{WireEdge}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.edges))
    end
    model.edges = next
    model.edge_capacity = capacity
    return Int32(1)
end

function wire_push_vertex!(model::Ptr{WireModel}, x::Float64, y::Float64, z::Float64)::Int32
    next_index::Int32 = model.vertex_count
    if wire_grow_vertices!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(wire_elem_ptr(model.vertices, next_index), WireVertex(x, y, z))
    model.vertex_count = next_index + Int32(1)
    return Int32(1)
end

function wire_grow_faces!(model::Ptr{WireModel}, min_capacity::Int32)::Int32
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
    next::Ptr{WireFace} = wire_alloc_faces(capacity)
    if next == Ptr{WireFace}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < model.face_count
        unsafe_store!(wire_elem_ptr(next, i), unsafe_load(wire_elem_ptr(model.faces, i)))
        i += Int32(1)
    end
    if model.faces != Ptr{WireFace}(C_NULL)
        wasm_free(Ptr{Cvoid}(model.faces))
    end
    model.faces = next
    model.face_capacity = capacity
    return Int32(1)
end

function wire_push_face!(model::Ptr{WireModel}, a::Int32, b::Int32, c::Int32)::Int32
    if a == b || b == c || c == a
        return Int32(1)
    end
    if a < Int32(0) || b < Int32(0) || c < Int32(0)
        return Int32(1)
    end
    if a >= model.vertex_count || b >= model.vertex_count || c >= model.vertex_count
        return Int32(1)
    end
    next_index::Int32 = model.face_count
    if wire_grow_faces!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(wire_elem_ptr(model.faces, next_index), WireFace(a, b, c))
    model.face_count = next_index + Int32(1)
    return Int32(1)
end

function wire_push_edge!(model::Ptr{WireModel}, a::Int32, b::Int32)::Int32
    if a == b
        return Int32(1)
    end
    if a < Int32(0) || b < Int32(0) || a >= model.vertex_count || b >= model.vertex_count
        return Int32(1)
    end
    next_index::Int32 = model.edge_count
    if wire_grow_edges!(model, next_index + Int32(1)) == Int32(0)
        return Int32(0)
    end
    unsafe_store!(wire_elem_ptr(model.edges, next_index), WireEdge(a, b))
    model.edge_count = next_index + Int32(1)
    return Int32(1)
end

function wire_use_builtin_cube!(model::Ptr{WireModel})::Int32
    wire_model_clear!(model)
    if wire_push_vertex!(model, -1.0, -1.0, -1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, 1.0, -1.0, -1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, 1.0, 1.0, -1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, -1.0, 1.0, -1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, -1.0, -1.0, 1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, 1.0, -1.0, 1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, 1.0, 1.0, 1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_vertex!(model, -1.0, 1.0, 1.0) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(0), Int32(1)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(1), Int32(2)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(2), Int32(3)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(3), Int32(0)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(4), Int32(5)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(5), Int32(6)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(6), Int32(7)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(7), Int32(4)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(0), Int32(4)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(1), Int32(5)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(2), Int32(6)) == Int32(0)
        return Int32(0)
    end
    if wire_push_edge!(model, Int32(3), Int32(7)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(0), Int32(2), Int32(1)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(0), Int32(3), Int32(2)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(4), Int32(5), Int32(6)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(4), Int32(6), Int32(7)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(0), Int32(1), Int32(5)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(0), Int32(5), Int32(4)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(3), Int32(7), Int32(6)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(3), Int32(6), Int32(2)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(0), Int32(4), Int32(7)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(0), Int32(7), Int32(3)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(1), Int32(2), Int32(6)) == Int32(0)
        return Int32(0)
    end
    if wire_push_face!(model, Int32(1), Int32(6), Int32(5)) == Int32(0)
        return Int32(0)
    end
    wire_orient_faces!(model)
    model.loaded = Int32(1)
    return Int32(1)
end

function wire_edge_relation(face::WireFace, a::Int32, b::Int32)::Int32
    if (face.a == a && face.b == b) || (face.b == a && face.c == b) || (face.c == a && face.a == b)
        return Int32(2)
    end
    if (face.a == b && face.b == a) || (face.b == b && face.c == a) || (face.c == b && face.a == a)
        return Int32(1)
    end
    return Int32(0)
end

function wire_flip_face!(model::Ptr{WireModel}, index::Int32)
    face::WireFace = unsafe_load(wire_elem_ptr(model.faces, index))
    unsafe_store!(wire_elem_ptr(model.faces, index), WireFace(face.a, face.c, face.b))
    return
end

function wire_face_volume(model::Ptr{WireModel}, face::WireFace)::Float64
    va::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, face.a))
    vb::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, face.b))
    vc::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, face.c))
    cx::Float64 = vb.y * vc.z - vb.z * vc.y
    cy::Float64 = vb.z * vc.x - vb.x * vc.z
    cz::Float64 = vb.x * vc.y - vb.y * vc.x
    return va.x * cx + va.y * cy + va.z * cz
end

function wire_orient_faces!(model::Ptr{WireModel})
    count::Int32 = model.face_count
    if count <= Int32(0) || model.faces == Ptr{WireFace}(C_NULL) || model.vertices == Ptr{WireVertex}(C_NULL)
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
            unsafe_store!(wire_elem_ptr(queue, tail), start)
            tail += Int32(1)
            unsafe_store!(seen + Int(start), UInt8(1))
            component_count::Int32 = Int32(0)
            while head < tail
                current::Int32 = unsafe_load(wire_elem_ptr(queue, head))
                head += Int32(1)
                unsafe_store!(wire_elem_ptr(component, component_count), current)
                component_count += Int32(1)
                face::WireFace = unsafe_load(wire_elem_ptr(model.faces, current))
                edge::Int32 = Int32(0)
                while edge < Int32(3)
                    ea::Int32 = face.a
                    eb::Int32 = face.b
                    if edge == Int32(1)
                        ea = face.b
                        eb = face.c
                    elseif edge == Int32(2)
                        ea = face.c
                        eb = face.a
                    end
                    other::Int32 = Int32(0)
                    while other < count
                        if other != current
                            relation::Int32 = wire_edge_relation(unsafe_load(wire_elem_ptr(model.faces, other)), ea, eb)
                            if relation != Int32(0)
                                if relation == Int32(2) && unsafe_load(seen + Int(other)) == UInt8(0)
                                    wire_flip_face!(model, other)
                                end
                                if unsafe_load(seen + Int(other)) == UInt8(0)
                                    unsafe_store!(seen + Int(other), UInt8(1))
                                    unsafe_store!(wire_elem_ptr(queue, tail), other)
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
                volume += wire_face_volume(model, unsafe_load(wire_elem_ptr(model.faces, unsafe_load(wire_elem_ptr(component, ci)))))
                ci += Int32(1)
            end
            if volume < 0.0
                ci = Int32(0)
                while ci < component_count
                    wire_flip_face!(model, unsafe_load(wire_elem_ptr(component, ci)))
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

function wire_skip_spaces!(c::Ptr{JsonCursor})
    while true
        b::UInt8 = peek(c)
        if b != UInt8(' ') && b != UInt8('\t')
            return
        end
        bump!(c)
    end
end

function wire_skip_line!(c::Ptr{JsonCursor})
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

function wire_read_face_index!(c::Ptr{JsonCursor}, vertex_count::Int32)::Int32
    wire_skip_spaces!(c)
    b::UInt8 = peek(c)
    if b == UInt8(0) || b == UInt8('\n') || b == UInt8('\r') || b == UInt8('#')
        return Int32(-1)
    end
    sign::Int32 = Int32(1)
    if b == UInt8('-')
        sign = Int32(-1)
        bump!(c)
        b = peek(c)
    elseif b == UInt8('+')
        bump!(c)
        b = peek(c)
    end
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
    # OBJ face tokens may be v, v/vt, or v/vt/vn — skip the suffix.
    while true
        b = peek(c)
        if b == UInt8(0) || b == UInt8(' ') || b == UInt8('\t') || b == UInt8('\n') || b == UInt8('\r')
            break
        end
        bump!(c)
    end
    value::Int32 = sign * raw
    if value > Int32(0)
        return value - Int32(1)
    end
    if value < Int32(0)
        return vertex_count + value
    end
    return Int32(-1)
end

function wire_model_load_obj(path::Ptr{UInt8})::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL)
        return Int32(0)
    end
    wire_model_clear!(model)

    file::FileBytes = read_file(path)
    if file.ptr == Ptr{UInt8}(C_NULL) || file.len == UInt32(0) || file.len > MODEL_FILE_MAX
        return Int32(0)
    end

    cmem::Ptr{JsonCursor} = Ptr{JsonCursor}(wasm_malloc(UInt32(sizeof(JsonCursor))))
    face::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(512)))
    if cmem == Ptr{JsonCursor}(C_NULL) || face == Ptr{Int32}(C_NULL)
        wasm_free(file.ptr)
        return Int32(0)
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
            wire_skip_line!(cmem)
        elseif b0 == UInt8('v')
            bump!(cmem)
            b1::UInt8 = peek(cmem)
            if b1 == UInt8(' ') || b1 == UInt8('\t')
                x::Float64 = read_number!(cmem)
                y::Float64 = read_number!(cmem)
                z::Float64 = read_number!(cmem)
                ok = wire_push_vertex!(model, x, y, z)
                wire_skip_line!(cmem)
            else
                wire_skip_line!(cmem)
            end
        elseif b0 == UInt8('f')
            bump!(cmem)
            face_count::Int32 = Int32(0)
            while face_count < Int32(128)
                tok::Int32 = wire_read_face_index!(cmem, model.vertex_count)
                if tok < Int32(0)
                    break
                end
                if tok < model.vertex_count
                    unsafe_store!(wire_elem_ptr(face, face_count), tok)
                    face_count += Int32(1)
                end
            end
            if face_count >= Int32(2)
                fi::Int32 = Int32(0)
                while fi < face_count
                    a::Int32 = unsafe_load(wire_elem_ptr(face, fi))
                    ni::Int32 = fi + Int32(1)
                    if ni >= face_count
                        ni = Int32(0)
                    end
                    b2::Int32 = unsafe_load(wire_elem_ptr(face, ni))
                    ok = wire_push_edge!(model, a, b2)
                    if ok == Int32(0)
                        break
                    end
                    fi += Int32(1)
                end
            end
            if ok == Int32(1) && face_count >= Int32(3)
                i0::Int32 = unsafe_load(wire_elem_ptr(face, Int32(0)))
                fi = Int32(1)
                while fi + Int32(1) < face_count
                    ok = wire_push_face!(
                        model,
                        i0,
                        unsafe_load(wire_elem_ptr(face, fi)),
                        unsafe_load(wire_elem_ptr(face, fi + Int32(1))),
                    )
                    if ok == Int32(0)
                        break
                    end
                    fi += Int32(1)
                end
            end
            wire_skip_line!(cmem)
        else
            wire_skip_line!(cmem)
        end
    end

    wasm_free(Ptr{Cvoid}(cmem))
    wasm_free(Ptr{Cvoid}(face))
    wasm_free(file.ptr)

    if ok == Int32(0) || model.vertex_count <= Int32(0) || model.face_count <= Int32(0)
        return Int32(0)
    end
    wire_orient_faces!(model)
    model.loaded = Int32(1)
    return Int32(1)
end

function wire_model_vertex_count()::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL)
        return Int32(0)
    end
    return model.vertex_count
end

function wire_model_edge_count()::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL)
        return Int32(0)
    end
    return model.edge_count
end

function wire_model_vertex_x(index::Int32)::Float64
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL) || index < Int32(0) || index >= model.vertex_count
        return 0.0
    end
    return unsafe_load(wire_elem_ptr(model.vertices, index)).x
end

function wire_model_vertex_y(index::Int32)::Float64
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL) || index < Int32(0) || index >= model.vertex_count
        return 0.0
    end
    return unsafe_load(wire_elem_ptr(model.vertices, index)).y
end

function wire_model_vertex_z(index::Int32)::Float64
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL) || index < Int32(0) || index >= model.vertex_count
        return 0.0
    end
    return unsafe_load(wire_elem_ptr(model.vertices, index)).z
end

function wire_model_edge_a(index::Int32)::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL) || index < Int32(0) || index >= model.edge_count
        return Int32(-1)
    end
    return unsafe_load(wire_elem_ptr(model.edges, index)).a
end

function wire_model_edge_b(index::Int32)::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL) || index < Int32(0) || index >= model.edge_count
        return Int32(-1)
    end
    return unsafe_load(wire_elem_ptr(model.edges, index)).b
end

function wire_model_ensure_default()::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL)
        return Int32(0)
    end
    if model.loaded == Int32(0) || model.vertex_count <= Int32(0) || model.face_count <= Int32(0)
        return wire_use_builtin_cube!(model)
    end
    return Int32(1)
end


function llvm_sin(x::Float64)::Float64
    return Base.llvmcall(("""
        declare double @sin(double) nounwind
        define double @main(double %x) {
        entry:
            %r = call double @sin(double %x)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64}, x)
end

function llvm_cos(x::Float64)::Float64
    return Base.llvmcall(("""
        declare double @cos(double) nounwind
        define double @main(double %x) {
        entry:
            %r = call double @cos(double %x)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64}, x)
end

function wire_model_draw(yaw::Float64, pitch::Float64, view_distance::Float64, view_scale::Float64)::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL)
        return Int32(0)
    end
    if model.loaded == Int32(0) || model.vertex_count <= Int32(0) || model.edge_count <= Int32(0)
        if wire_use_builtin_cube!(model) == Int32(0)
            return Int32(0)
        end
    end

    sy::Float64 = llvm_sin(yaw)
    cyaw::Float64 = llvm_cos(yaw)
    sp::Float64 = llvm_sin(pitch)
    cp::Float64 = llvm_cos(pitch)
    renderer::Ptr{SDL_Renderer} = llvm_get_renderer()
    size_buf::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(8)))
    if renderer == Ptr{SDL_Renderer}(C_NULL) || size_buf == Ptr{Int32}(C_NULL)
        return Int32(0)
    end
    if llvm_SDL_GetRendererOutputSize(renderer, size_buf, elem_ptr(size_buf, Int32(1))) != Int32(0)
        wasm_free(Ptr{Cvoid}(size_buf))
        return Int32(0)
    end
    screen_w::Int32 = unsafe_load(size_buf)
    screen_h::Int32 = unsafe_load(elem_ptr(size_buf, Int32(1)))
    cx::Float64 = Float64(screen_w) * 0.5
    cy::Float64 = Float64(screen_h) * 0.5

    i::Int32 = Int32(0)
    while i < model.edge_count
        edge::WireEdge = unsafe_load(wire_elem_ptr(model.edges, i))
        ia::Int32 = edge.a
        ib::Int32 = edge.b
        if ia >= Int32(0) && ib >= Int32(0) && ia < model.vertex_count && ib < model.vertex_count
            va::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, ia))
            vb::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, ib))

            ax2::Float64 = va.x * cyaw + va.z * sy
            az2::Float64 = -va.x * sy + va.z * cyaw
            bx2::Float64 = vb.x * cyaw + vb.z * sy
            bz2::Float64 = -vb.x * sy + vb.z * cyaw

            ay1::Float64 = va.y * cp - az2 * sp
            az1::Float64 = va.y * sp + az2 * cp + view_distance
            by1::Float64 = vb.y * cp - bz2 * sp
            bz1::Float64 = vb.y * sp + bz2 * cp + view_distance

            if az1 > 0.1 && bz1 > 0.1
                sx0::Int32 = f64_to_i32(cx + (ax2 * view_scale / az1))
                sy0::Int32 = f64_to_i32(cy - (ay1 * view_scale / az1))
                sx1::Int32 = f64_to_i32(cx + (bx2 * view_scale / bz1))
                sy1::Int32 = f64_to_i32(cy - (by1 * view_scale / bz1))
                line(sx0, sy0, sx1, sy1, Int32(255), Int32(255), Int32(255), Int32(255))
            end
        end
        i += Int32(1)
    end
    wasm_free(Ptr{Cvoid}(size_buf))
    return Int32(1)
end

function wire_face_color(index::Int32, shift::Int32)::Int32
    hashed::UInt32 = (unsafe_trunc(UInt32, index) * UInt32(1103515245) + UInt32(12345)) >> shift
    return Int32(64) + Int32(hashed & UInt32(127))
end

function wire_model_draw_filled(yaw::Float64, pitch::Float64, view_distance::Float64, view_scale::Float64)::Int32
    model::Ptr{WireModel} = wire_model()
    if model == Ptr{WireModel}(C_NULL)
        return Int32(0)
    end
    if model.loaded == Int32(0) || model.vertex_count <= Int32(0) || model.face_count <= Int32(0)
        if wire_use_builtin_cube!(model) == Int32(0)
            return Int32(0)
        end
    end

    sy::Float64 = llvm_sin(yaw)
    cyaw::Float64 = llvm_cos(yaw)
    sp::Float64 = llvm_sin(pitch)
    cp::Float64 = llvm_cos(pitch)
    renderer::Ptr{SDL_Renderer} = llvm_get_renderer()
    size_buf::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(8)))
    if renderer == Ptr{SDL_Renderer}(C_NULL) || size_buf == Ptr{Int32}(C_NULL)
        return Int32(0)
    end
    if llvm_SDL_GetRendererOutputSize(renderer, size_buf, elem_ptr(size_buf, Int32(1))) != Int32(0)
        wasm_free(Ptr{Cvoid}(size_buf))
        return Int32(0)
    end
    screen_w::Int32 = unsafe_load(size_buf)
    screen_h::Int32 = unsafe_load(elem_ptr(size_buf, Int32(1)))
    cx::Float64 = Float64(screen_w) * 0.5
    cy::Float64 = Float64(screen_h) * 0.5

    i::Int32 = Int32(0)
    while i < model.face_count
        face::WireFace = unsafe_load(wire_elem_ptr(model.faces, i))
        if face.a >= Int32(0) && face.b >= Int32(0) && face.c >= Int32(0) && face.a < model.vertex_count && face.b < model.vertex_count && face.c < model.vertex_count
            va::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, face.a))
            vb::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, face.b))
            vc::WireVertex = unsafe_load(wire_elem_ptr(model.vertices, face.c))

            ax2::Float64 = va.x * cyaw + va.z * sy
            az2::Float64 = -va.x * sy + va.z * cyaw
            bx2::Float64 = vb.x * cyaw + vb.z * sy
            bz2::Float64 = -vb.x * sy + vb.z * cyaw
            cx2::Float64 = vc.x * cyaw + vc.z * sy
            cz2::Float64 = -vc.x * sy + vc.z * cyaw

            ay1::Float64 = va.y * cp - az2 * sp
            az1::Float64 = va.y * sp + az2 * cp + view_distance
            by1::Float64 = vb.y * cp - bz2 * sp
            bz1::Float64 = vb.y * sp + bz2 * cp + view_distance
            cy1::Float64 = vc.y * cp - cz2 * sp
            cz1::Float64 = vc.y * sp + cz2 * cp + view_distance

            if az1 > 0.1 && bz1 > 0.1 && cz1 > 0.1
                sx0::Int32 = f64_to_i32(cx + (ax2 * view_scale / az1))
                sy0::Int32 = f64_to_i32(cy - (ay1 * view_scale / az1))
                sx1::Int32 = f64_to_i32(cx + (bx2 * view_scale / bz1))
                sy1::Int32 = f64_to_i32(cy - (by1 * view_scale / bz1))
                sx2::Int32 = f64_to_i32(cx + (cx2 * view_scale / cz1))
                sy2::Int32 = f64_to_i32(cy - (cy1 * view_scale / cz1))
                # Screen y grows downward, so a front face has negative signed area.
                if triangle_area(sx0, sy0, sx1, sy1, sx2, sy2) <= Int32(-1)
                    triangle(
                        sx0, sy0, sx1, sy1, sx2, sy2,
                        wire_face_color(i, Int32(16)),
                        wire_face_color(i, Int32(8)),
                        wire_face_color(i, Int32(0)),
                        Int32(255),
                    )
                end
            end
        end
        i += Int32(1)
    end
    wasm_free(Ptr{Cvoid}(size_buf))
    return Int32(1)
end
