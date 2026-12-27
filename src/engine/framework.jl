# Public game API. State lives in one slot because each export is its own object file.

const API_KEY_CAP = Int32(64)
const API_IMAGE_CAP = Int32(64)
const API_FONT_CAP = Int32(8)
const API_SOUND_CAP = Int32(32)
const API_STACK_CAP = Int32(8)
const API_PAIR_CAP = Int32(128)

struct ApiTransform
    tx::Float64
    ty::Float64
    sx::Float64
    sy::Float64
    rot::Float64
end

struct ApiImage
    surface::Ptr{SDL_Surface}
    width::Int32
    height::Int32
end

struct ApiSound
    chunk::Ptr{Mix_Chunk}
    music::Ptr{Cvoid}
    kind::Int32
    channel::Int32
    volume::Int32
    loop::Int32
end

struct ApiState
    window::Ptr{SDL_Window}
    title::Ptr{UInt8}
    want_w::Int32
    want_h::Int32
    sized::Int32
    vsync::Int32
    quit::Int32
    dt::Float64
    fps::Int32
    frames::Int32
    fps_accum::Float64
    mouse_x::Int32
    mouse_y::Int32
    mouse_buttons::Int32
    wheel_x::Int32
    wheel_y::Int32
    color::UInt32
    clear_color::UInt32
    clear_set::Int32
    font::Int32
    rng::UInt32
    keys::Ptr{Int32}
    key_down::Ptr{UInt8}
    images::Ptr{ApiImage}
    fonts::Ptr{Ptr{Cvoid}}
    sounds::Ptr{ApiSound}
    stack::Ptr{ApiTransform}
    stack_n::Int32
    pairs::Ptr{Int32}
    pair_n::Int32
    clip::Ptr{UInt8}
end

function api_slot(do_set::Int32, value::UInt64)::UInt64
    return Base.llvmcall(("""
        @g_api = global i64 0
        define i64 @main(i32 %do_set, i64 %value) {
        entry:
            %set = icmp ne i32 %do_set, 0
            br i1 %set, label %write, label %read
        write:
            store i64 %value, i64* @g_api
            ret i64 %value
        read:
            %v = load i64, i64* @g_api
            ret i64 %v
        }
    """, "main"), UInt64, Tuple{Int32, UInt64}, do_set, value)
end

function llvm_set_api(state::Ptr{ApiState})
    handle::UInt64 = reinterpret(UInt64, state)
    Base.llvmcall(("""
        declare i64 @api_slot(i32, i64) nounwind
        define void @main(i64 %value) {
        entry:
            call i64 @api_slot(i32 1, i64 %value)
            ret void
        }
    """, "main"), Cvoid, Tuple{UInt64}, handle)
    return
end

function llvm_get_api()::Ptr{ApiState}
    handle::UInt64 = Base.llvmcall(("""
        declare i64 @api_slot(i32, i64) nounwind
        define i64 @main() {
        entry:
            %r = call i64 @api_slot(i32 0, i64 0)
            ret i64 %r
        }
    """, "main"), UInt64, Tuple{},)
    return reinterpret(Ptr{ApiState}, handle)
end

function api_state()::Ptr{ApiState}
    state::Ptr{ApiState} = llvm_get_api()
    if state != Ptr{ApiState}(C_NULL)
        return state
    end
    state = Ptr{ApiState}(wasm_malloc(UInt32(sizeof(ApiState))))
    if state == Ptr{ApiState}(C_NULL)
        return state
    end
    keys::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(API_KEY_CAP) * UInt32(4)))
    downs::Ptr{UInt8} = Ptr{UInt8}(wasm_malloc(UInt32(API_KEY_CAP)))
    images::Ptr{ApiImage} = Ptr{ApiImage}(wasm_malloc(UInt32(API_IMAGE_CAP) * UInt32(sizeof(ApiImage))))
    fonts::Ptr{Ptr{Cvoid}} = Ptr{Ptr{Cvoid}}(wasm_malloc(UInt32(API_FONT_CAP) * UInt32(sizeof(Ptr{Cvoid}))))
    sounds::Ptr{ApiSound} = Ptr{ApiSound}(wasm_malloc(UInt32(API_SOUND_CAP) * UInt32(sizeof(ApiSound))))
    stack::Ptr{ApiTransform} = Ptr{ApiTransform}(wasm_malloc(UInt32(API_STACK_CAP) * UInt32(sizeof(ApiTransform))))
    pairs::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(API_PAIR_CAP) * UInt32(4)))
    unsafe_store!(state, ApiState(
        Ptr{SDL_Window}(C_NULL), Ptr{UInt8}(C_NULL), Int32(640), Int32(640), Int32(0), Int32(0), Int32(0),
        0.0, Int32(0), Int32(0), 0.0,
        Int32(0), Int32(0), Int32(0), Int32(0), Int32(0),
        UInt32(0xFFFFFFFF), UInt32(0xFF000000), Int32(0), Int32(-1), UInt32(1),
        keys, downs, images, fonts, sounds, stack, Int32(0), pairs, Int32(0),
        Ptr{UInt8}(C_NULL),
    ))
    i::Int32 = Int32(0)
    while i < API_KEY_CAP
        unsafe_store!(keys + Int(i) * 4, Int32(0))
        unsafe_store!(downs + Int(i), UInt8(0))
        i += Int32(1)
    end
    i = Int32(0)
    while i < API_IMAGE_CAP
        unsafe_store!(images + Int(i) * Int(sizeof(ApiImage)), ApiImage(Ptr{SDL_Surface}(C_NULL), Int32(0), Int32(0)))
        i += Int32(1)
    end
    i = Int32(0)
    while i < API_FONT_CAP
        unsafe_store!(fonts + Int(i) * Int(sizeof(Ptr{Cvoid})), Ptr{Cvoid}(C_NULL))
        i += Int32(1)
    end
    i = Int32(0)
    while i < API_SOUND_CAP
        unsafe_store!(sounds + Int(i) * Int(sizeof(ApiSound)), ApiSound(Ptr{Mix_Chunk}(C_NULL), Ptr{Cvoid}(C_NULL), Int32(0), Int32(-1), Int32(128), Int32(0)))
        i += Int32(1)
    end
    i = Int32(0)
    while i < API_PAIR_CAP
        unsafe_store!(pairs + Int(i) * 4, Int32(0))
        i += Int32(1)
    end
    llvm_set_api(state)
    return state
end

function api_key_index(state::Ptr{ApiState}, key::Int32)::Int32
    i::Int32 = Int32(0)
    empty::Int32 = Int32(-1)
    while i < API_KEY_CAP
        stored::Int32 = unsafe_load(state.keys + Int(i) * 4)
        if stored == key
            return i
        end
        if stored == Int32(0) && empty < Int32(0)
            empty = i
        end
        i += Int32(1)
    end
    return empty
end

function api_note_key(key::Int32, down::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return
    end
    index::Int32 = api_key_index(state, key)
    if index < Int32(0)
        return
    end
    unsafe_store!(state.keys + Int(index) * 4, key)
    unsafe_store!(state.key_down + Int(index), down == Int32(0) ? UInt8(0) : UInt8(1))
    return
end

function keyboard_is_down(key::Int32)::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return Int32(0)
    end
    i::Int32 = Int32(0)
    while i < API_KEY_CAP
        if unsafe_load(state.keys + Int(i) * 4) == key
            return Int32(unsafe_load(state.key_down + Int(i)))
        end
        i += Int32(1)
    end
    return Int32(0)
end

function game_quit()
    state::Ptr{ApiState} = api_state()
    if state != Ptr{ApiState}(C_NULL)
        state.quit = Int32(1)
    end
    return
end

function api_wants_quit()::Int32
    state::Ptr{ApiState} = llvm_get_api()
    if state == Ptr{ApiState}(C_NULL)
        return Int32(0)
    end
    return state.quit
end

function window_set_mode(width::Int32, height::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || width <= Int32(0) || height <= Int32(0)
        return
    end
    state.want_w = width
    state.want_h = height
    state.sized = Int32(1)
    return
end

function window_set_title(title::Ptr{UInt8})
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || title == Ptr{UInt8}(C_NULL)
        return
    end
    n::UInt32 = cstring_length(title)
    copy::Ptr{UInt8} = Ptr{UInt8}(wasm_malloc(n + UInt32(1)))
    if copy == Ptr{UInt8}(C_NULL)
        return
    end
    copy_cstring_bytes(copy, UInt32(0), title)
    unsafe_store!(copy + n, UInt8(0))
    if state.title != Ptr{UInt8}(C_NULL)
        wasm_free(state.title)
    end
    state.title = copy
    if state.window != Ptr{SDL_Window}(C_NULL)
        llvm_SDL_SetWindowTitle(state.window, copy)
    end
    return
end

function window_set_size(width::Int32, height::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || width <= Int32(0) || height <= Int32(0)
        return
    end
    state.want_w = width
    state.want_h = height
    state.sized = Int32(1)
    if state.window != Ptr{SDL_Window}(C_NULL)
        llvm_SDL_SetWindowSize(state.window, width, height)
        framebuffer_resize(width, height)
    end
    return
end

function window_set_fullscreen(on::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || state.window == Ptr{SDL_Window}(C_NULL)
        return
    end
    flags::UInt32 = on == Int32(0) ? UInt32(0) : UInt32(SDL_WINDOW_FULLSCREEN_DESKTOP)
    llvm_SDL_SetWindowFullscreen(state.window, flags)
    return
end

function window_set_vsync(on::Int32)
    state::Ptr{ApiState} = api_state()
    if state != Ptr{ApiState}(C_NULL)
        state.vsync = on
    end
    return
end

function window_set_cursor_visible(on::Int32)
    llvm_SDL_ShowCursor(on == Int32(0) ? Int32(0) : Int32(1))
    return
end

function window_get_width()::Int32
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL)
        state::Ptr{ApiState} = api_state()
        return state == Ptr{ApiState}(C_NULL) ? Int32(0) : state.want_w
    end
    return fb.width
end

function window_get_height()::Int32
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL)
        state::Ptr{ApiState} = api_state()
        return state == Ptr{ApiState}(C_NULL) ? Int32(0) : state.want_h
    end
    return fb.height
end

function timer_get_delta()::Float64
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return 0.0
    end
    return state.dt
end

function timer_get_fps()::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return Int32(0)
    end
    return state.fps
end

function timer_sleep(ms::Int32)
    if ms > Int32(0)
        llvm_SDL_Delay(ms % UInt32)
    end
    return
end

function timer_get_time()::Float64
    ticks::UInt32 = llvm_SDL_GetTicks()
    return Float64(ticks) / 1000.0
end

function api_note_frame(dt::Float64)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return
    end
    state.dt = dt
    state.frames = state.frames + Int32(1)
    state.fps_accum = state.fps_accum + dt
    if state.fps_accum >= 0.5
        state.fps = f64_to_i32(Float64(state.frames) / state.fps_accum)
        state.frames = Int32(0)
        state.fps_accum = 0.0
    end
    state.wheel_x = Int32(0)
    state.wheel_y = Int32(0)
    return
end

function mouse_get_x()::Int32
    state::Ptr{ApiState} = api_state()
    return state == Ptr{ApiState}(C_NULL) ? Int32(0) : state.mouse_x
end

function mouse_get_y()::Int32
    state::Ptr{ApiState} = api_state()
    return state == Ptr{ApiState}(C_NULL) ? Int32(0) : state.mouse_y
end

function mouse_is_down(button::Int32)::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || button < Int32(1) || button > Int32(3)
        return Int32(0)
    end
    bit::Int32 = Int32(1) << (button - Int32(1))
    return (state.mouse_buttons & bit) != Int32(0) ? Int32(1) : Int32(0)
end

function mouse_get_wheel()::Int32
    state::Ptr{ApiState} = api_state()
    return state == Ptr{ApiState}(C_NULL) ? Int32(0) : state.wheel_y
end

function api_current_transform(state::Ptr{ApiState})::ApiTransform
    if state.stack_n <= Int32(0)
        return ApiTransform(0.0, 0.0, 1.0, 1.0, 0.0)
    end
    return unsafe_load(state.stack + Int(state.stack_n - Int32(1)) * Int(sizeof(ApiTransform)))
end

function api_apply(x::Float64, y::Float64, out_x::Ptr{Float64}, out_y::Ptr{Float64})
    state::Ptr{ApiState} = api_state()
    tx::Float64 = 0.0
    ty::Float64 = 0.0
    sx::Float64 = 1.0
    sy::Float64 = 1.0
    rot::Float64 = 0.0
    if state != Ptr{ApiState}(C_NULL)
        t::ApiTransform = api_current_transform(state)
        tx = t.tx
        ty = t.ty
        sx = t.sx
        sy = t.sy
        rot = t.rot
    end
    px::Float64 = x * sx
    py::Float64 = y * sy
    c::Float64 = llvm_cos(rot)
    s::Float64 = llvm_sin(rot)
    unsafe_store!(out_x, tx + px * c - py * s)
    unsafe_store!(out_y, ty + px * s + py * c)
    return
end

function graphics_set_color(r::Int32, g::Int32, b::Int32, a::Int32)
    state::Ptr{ApiState} = api_state()
    if state != Ptr{ApiState}(C_NULL)
        state.color = pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b))
    end
    return
end

function graphics_clear(r::Int32, g::Int32, b::Int32, a::Int32)
    state::Ptr{ApiState} = api_state()
    color::UInt32 = pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b))
    if state != Ptr{ApiState}(C_NULL)
        state.clear_color = color
        state.clear_set = Int32(1)
    end
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL) || fb.pixels == Ptr{UInt32}(C_NULL)
        return
    end
    n::Int32 = fb.width * fb.height
    i::Int32 = Int32(0)
    fill::UInt32 = color
    if JG_USE_GPU
        fill = UInt32(0)
    end
    while i < n
        unsafe_store!(fb_pixel_ptr(fb.pixels, i), fill)
        i += Int32(1)
    end
    return
end

function api_draw_color()::UInt32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return UInt32(0xFFFFFFFF)
    end
    return state.color
end

function graphics_point(x::Int32, y::Int32)
    ox::Float64 = 0.0
    oy::Float64 = 0.0
    bx::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(16)))
    if bx == Ptr{Float64}(C_NULL)
        return
    end
    api_apply(Float64(x), Float64(y), bx, Ptr{Float64}(Ptr{UInt8}(bx) + 8))
    ox = unsafe_load(bx)
    oy = unsafe_load(Ptr{Float64}(Ptr{UInt8}(bx) + 8))
    put_pixel(f64_to_i32(ox), f64_to_i32(oy), api_draw_color())
    wasm_free(Ptr{Cvoid}(bx))
    return
end

function graphics_line(x1::Int32, y1::Int32, x2::Int32, y2::Int32)
    buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(32)))
    if buf == Ptr{Float64}(C_NULL)
        return
    end
    api_apply(Float64(x1), Float64(y1), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
    api_apply(Float64(x2), Float64(y2), Ptr{Float64}(Ptr{UInt8}(buf) + 16), Ptr{Float64}(Ptr{UInt8}(buf) + 24))
    color::UInt32 = api_draw_color()
    line(
        f64_to_i32(unsafe_load(buf)), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8))),
        f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 16))), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 24))),
        Int32((color >> 16) & UInt32(255)),
        Int32((color >> 8) & UInt32(255)),
        Int32(color & UInt32(255)),
        Int32((color >> 24) & UInt32(255)),
    )
    wasm_free(Ptr{Cvoid}(buf))
    return
end

function graphics_rectangle(mode::Int32, x::Int32, y::Int32, w::Int32, h::Int32)
    if w <= Int32(0) || h <= Int32(0)
        return
    end
    if mode == Int32(0)
        graphics_line(x, y, x + w, y)
        graphics_line(x + w, y, x + w, y + h)
        graphics_line(x + w, y + h, x, y + h)
        graphics_line(x, y + h, x, y)
        return
    end
    color::UInt32 = api_draw_color()
    yy::Int32 = y
    while yy < y + h
        xx::Int32 = x
        while xx < x + w
            buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(16)))
            if buf != Ptr{Float64}(C_NULL)
                api_apply(Float64(xx), Float64(yy), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
                put_pixel(f64_to_i32(unsafe_load(buf)), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8))), color)
                wasm_free(Ptr{Cvoid}(buf))
            end
            xx += Int32(1)
        end
        yy += Int32(1)
    end
    return
end

function graphics_circle(mode::Int32, cx::Int32, cy::Int32, radius::Int32)
    if radius <= Int32(0)
        return
    end
    color::UInt32 = api_draw_color()
    y::Int32 = -radius
    while y <= radius
        x::Int32 = -radius
        while x <= radius
            d::Int32 = x * x + y * y
            r2::Int32 = radius * radius
            inside::Int32 = Int32(0)
            if mode == Int32(0)
                if d <= r2 && d >= (radius - Int32(1)) * (radius - Int32(1))
                    inside = Int32(1)
                end
            elseif d <= r2
                inside = Int32(1)
            end
            if inside == Int32(1)
                buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(16)))
                if buf != Ptr{Float64}(C_NULL)
                    api_apply(Float64(cx + x), Float64(cy + y), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
                    put_pixel(f64_to_i32(unsafe_load(buf)), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8))), color)
                    wasm_free(Ptr{Cvoid}(buf))
                end
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function api_edge(ax::Int32, ay::Int32, bx::Int32, by::Int32, px::Int32, py::Int32)::Int32
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax)
end

function graphics_triangle(x1::Int32, y1::Int32, x2::Int32, y2::Int32, x3::Int32, y3::Int32)
    buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(48)))
    if buf == Ptr{Float64}(C_NULL)
        return
    end
    api_apply(Float64(x1), Float64(y1), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
    api_apply(Float64(x2), Float64(y2), Ptr{Float64}(Ptr{UInt8}(buf) + 16), Ptr{Float64}(Ptr{UInt8}(buf) + 24))
    api_apply(Float64(x3), Float64(y3), Ptr{Float64}(Ptr{UInt8}(buf) + 32), Ptr{Float64}(Ptr{UInt8}(buf) + 40))
    ax::Int32 = f64_to_i32(unsafe_load(buf))
    ay::Int32 = f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8)))
    bx::Int32 = f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 16)))
    by::Int32 = f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 24)))
    cx::Int32 = f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 32)))
    cy::Int32 = f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 40)))
    wasm_free(Ptr{Cvoid}(buf))
    minx::Int32 = min(min(ax, bx), cx)
    maxx::Int32 = max(max(ax, bx), cx)
    miny::Int32 = min(min(ay, by), cy)
    maxy::Int32 = max(max(ay, by), cy)
    color::UInt32 = api_draw_color()
    y::Int32 = miny
    while y <= maxy
        x::Int32 = minx
        while x <= maxx
            w0::Int32 = api_edge(bx, by, cx, cy, x, y)
            w1::Int32 = api_edge(cx, cy, ax, ay, x, y)
            w2::Int32 = api_edge(ax, ay, bx, by, x, y)
            if (w0 >= Int32(0) && w1 >= Int32(0) && w2 >= Int32(0)) || (w0 <= Int32(0) && w1 <= Int32(0) && w2 <= Int32(0))
                put_pixel(x, y, color)
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function graphics_polygon(mode::Int32, xs::Ptr{Int32}, ys::Ptr{Int32}, count::Int32)
    if xs == Ptr{Int32}(C_NULL) || ys == Ptr{Int32}(C_NULL) || count < Int32(2)
        return
    end
    i::Int32 = Int32(0)
    while i < count
        j::Int32 = i + Int32(1)
        if j >= count
            j = Int32(0)
        end
        graphics_line(unsafe_load(xs + Int(i) * 4), unsafe_load(ys + Int(i) * 4), unsafe_load(xs + Int(j) * 4), unsafe_load(ys + Int(j) * 4))
        i += Int32(1)
    end
    if mode != Int32(0) && count >= Int32(3)
        i = Int32(1)
        while i < count - Int32(1)
            graphics_triangle(
                unsafe_load(xs), unsafe_load(ys),
                unsafe_load(xs + Int(i) * 4), unsafe_load(ys + Int(i) * 4),
                unsafe_load(xs + Int(i + Int32(1)) * 4), unsafe_load(ys + Int(i + Int32(1)) * 4),
            )
            i += Int32(1)
        end
    end
    return
end

function graphics_push()
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || state.stack_n >= API_STACK_CAP
        return
    end
    current::ApiTransform = api_current_transform(state)
    unsafe_store!(state.stack + Int(state.stack_n) * Int(sizeof(ApiTransform)), current)
    state.stack_n = state.stack_n + Int32(1)
    return
end

function graphics_pop()
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || state.stack_n <= Int32(0)
        return
    end
    state.stack_n = state.stack_n - Int32(1)
    return
end

function graphics_origin()
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return
    end
    if state.stack_n <= Int32(0)
        unsafe_store!(state.stack, ApiTransform(0.0, 0.0, 1.0, 1.0, 0.0))
        state.stack_n = Int32(1)
    else
        unsafe_store!(state.stack + Int(state.stack_n - Int32(1)) * Int(sizeof(ApiTransform)), ApiTransform(0.0, 0.0, 1.0, 1.0, 0.0))
    end
    return
end

function graphics_translate(x::Float64, y::Float64)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return
    end
    if state.stack_n <= Int32(0)
        graphics_push()
    end
    t::ApiTransform = api_current_transform(state)
    unsafe_store!(state.stack + Int(state.stack_n - Int32(1)) * Int(sizeof(ApiTransform)), ApiTransform(t.tx + x, t.ty + y, t.sx, t.sy, t.rot))
    return
end

function graphics_scale(sx::Float64, sy::Float64)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return
    end
    if state.stack_n <= Int32(0)
        graphics_push()
    end
    t::ApiTransform = api_current_transform(state)
    unsafe_store!(state.stack + Int(state.stack_n - Int32(1)) * Int(sizeof(ApiTransform)), ApiTransform(t.tx, t.ty, t.sx * sx, t.sy * sy, t.rot))
    return
end

function graphics_rotate(radians::Float64)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return
    end
    if state.stack_n <= Int32(0)
        graphics_push()
    end
    t::ApiTransform = api_current_transform(state)
    unsafe_store!(state.stack + Int(state.stack_n - Int32(1)) * Int(sizeof(ApiTransform)), ApiTransform(t.tx, t.ty, t.sx, t.sy, t.rot + radians))
    return
end

function graphics_get_width()::Int32
    return window_get_width()
end

function graphics_get_height()::Int32
    return window_get_height()
end

function api_store_surface(surface::Ptr{SDL_Surface})::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || surface == Ptr{SDL_Surface}(C_NULL)
        return Int32(-1)
    end
    converted::Ptr{SDL_Surface} = llvm_SDL_ConvertSurfaceFormat(surface, UInt32(SDL_PIXELFORMAT_ARGB8888))
    llvm_SDL_FreeSurface(surface)
    if converted == Ptr{SDL_Surface}(C_NULL)
        return Int32(-1)
    end
    i::Int32 = Int32(0)
    while i < API_IMAGE_CAP
        slot::ApiImage = unsafe_load(state.images + Int(i) * Int(sizeof(ApiImage)))
        if slot.surface == Ptr{SDL_Surface}(C_NULL)
            unsafe_store!(state.images + Int(i) * Int(sizeof(ApiImage)), ApiImage(converted, converted.w, converted.h))
            return i
        end
        i += Int32(1)
    end
    llvm_SDL_FreeSurface(converted)
    return Int32(-1)
end

function graphics_new_image(path::Ptr{UInt8})::Int32
    if path == Ptr{UInt8}(C_NULL)
        return Int32(-1)
    end
    surface::Ptr{SDL_Surface} = llvm_IMG_Load(path)
    return api_store_surface(surface)
end

function image_get_width(id::Int32)::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_IMAGE_CAP
        return Int32(0)
    end
    return unsafe_load(state.images + Int(id) * Int(sizeof(ApiImage))).width
end

function image_get_height(id::Int32)::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_IMAGE_CAP
        return Int32(0)
    end
    return unsafe_load(state.images + Int(id) * Int(sizeof(ApiImage))).height
end

function api_surface_pitch(surface::Ptr{SDL_Surface})::Int32
    return unsafe_load(Ptr{Int32}(Ptr{UInt8}(surface) + 24))
end

function api_surface_pixels(surface::Ptr{SDL_Surface})::Ptr{UInt8}
    return unsafe_load(Ptr{Ptr{UInt8}}(Ptr{UInt8}(surface) + 32))
end

function api_blit_surface(surface::Ptr{SDL_Surface}, dx::Int32, dy::Int32)
    if surface == Ptr{SDL_Surface}(C_NULL)
        return
    end
    w::Int32 = surface.w
    h::Int32 = surface.h
    pitch::Int32 = api_surface_pitch(surface)
    pixels::Ptr{UInt8} = api_surface_pixels(surface)
    y::Int32 = Int32(0)
    while y < h
        x::Int32 = Int32(0)
        while x < w
            src::Ptr{UInt8} = pixels + Int(y * pitch + x * Int32(4))
            b::UInt8 = unsafe_load(src)
            g::UInt8 = unsafe_load(src + 1)
            r::UInt8 = unsafe_load(src + 2)
            a::UInt8 = unsafe_load(src + 3)
            if a != UInt8(0)
                buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(16)))
                if buf != Ptr{Float64}(C_NULL)
                    api_apply(Float64(dx + x), Float64(dy + y), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
                    put_pixel(f64_to_i32(unsafe_load(buf)), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8))), pack_argb(a, r, g, b))
                    wasm_free(Ptr{Cvoid}(buf))
                end
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function graphics_draw_image(id::Int32, x::Int32, y::Int32)
    graphics_draw(id, x, y, 0.0, 1.0, 1.0, 0.0, 0.0, Int32(0), Int32(0), Int32(0), Int32(0))
    return
end

function graphics_draw(
    id::Int32, x::Int32, y::Int32, rot::Float64, sx::Float64, sy::Float64, ox::Float64, oy::Float64,
    qx::Int32, qy::Int32, qw::Int32, qh::Int32,
)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_IMAGE_CAP
        return
    end
    image::ApiImage = unsafe_load(state.images + Int(id) * Int(sizeof(ApiImage)))
    surface::Ptr{SDL_Surface} = image.surface
    if surface == Ptr{SDL_Surface}(C_NULL)
        return
    end
    src_x::Int32 = qx
    src_y::Int32 = qy
    src_w::Int32 = qw
    src_h::Int32 = qh
    if src_w <= Int32(0) || src_h <= Int32(0)
        src_x = Int32(0)
        src_y = Int32(0)
        src_w = image.width
        src_h = image.height
    end
    if rot == 0.0 && sx == 1.0 && sy == 1.0 && ox == 0.0 && oy == 0.0
        api_blit_rect(surface, x, y, src_x, src_y, src_w, src_h)
        return
    end
    api_blit_transformed(surface, Float64(x), Float64(y), rot, sx, sy, ox, oy, src_x, src_y, src_w, src_h)
    return
end

function api_blit_rect(surface::Ptr{SDL_Surface}, dx::Int32, dy::Int32, sx::Int32, sy::Int32, sw::Int32, sh::Int32)
    pitch::Int32 = api_surface_pitch(surface)
    pixels::Ptr{UInt8} = api_surface_pixels(surface)
    y::Int32 = Int32(0)
    while y < sh
        x::Int32 = Int32(0)
        while x < sw
            src::Ptr{UInt8} = pixels + Int((sy + y) * pitch + (sx + x) * Int32(4))
            a::UInt8 = unsafe_load(src + 3)
            if a != UInt8(0)
                b::UInt8 = unsafe_load(src)
                g::UInt8 = unsafe_load(src + 1)
                r::UInt8 = unsafe_load(src + 2)
                buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(16)))
                if buf != Ptr{Float64}(C_NULL)
                    api_apply(Float64(dx + x), Float64(dy + y), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
                    put_pixel(f64_to_i32(unsafe_load(buf)), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8))), pack_argb(a, r, g, b))
                    wasm_free(Ptr{Cvoid}(buf))
                end
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function api_blit_transformed(
    surface::Ptr{SDL_Surface}, dx::Float64, dy::Float64, rot::Float64, sx::Float64, sy::Float64,
    ox::Float64, oy::Float64, qx::Int32, qy::Int32, qw::Int32, qh::Int32,
)
    if sx == 0.0 || sy == 0.0
        return
    end
    pitch::Int32 = api_surface_pitch(surface)
    pixels::Ptr{UInt8} = api_surface_pixels(surface)
    c::Float64 = llvm_cos(rot)
    s::Float64 = llvm_sin(rot)
    corners_x::Float64 = 0.0
    minx::Float64 = dx
    miny::Float64 = dy
    maxx::Float64 = dx
    maxy::Float64 = dy
    i::Int32 = Int32(0)
    while i < Int32(4)
        lx::Float64 = (i == Int32(1) || i == Int32(2) ? Float64(qw) : 0.0) - ox
        ly::Float64 = (i >= Int32(2) ? Float64(qh) : 0.0) - oy
        px::Float64 = dx + (lx * sx) * c - (ly * sy) * s
        py::Float64 = dy + (lx * sx) * s + (ly * sy) * c
        if px < minx
            minx = px
        end
        if py < miny
            miny = py
        end
        if px > maxx
            maxx = px
        end
        if py > maxy
            maxy = py
        end
        i += Int32(1)
        corners_x = px
    end
    x0::Int32 = f64_to_i32(minx) - Int32(1)
    y0::Int32 = f64_to_i32(miny) - Int32(1)
    x1::Int32 = f64_to_i32(maxx) + Int32(1)
    y1::Int32 = f64_to_i32(maxy) + Int32(1)
    y::Int32 = y0
    while y <= y1
        x::Int32 = x0
        while x <= x1
            rx::Float64 = Float64(x) - dx
            ry::Float64 = Float64(y) - dy
            lx = (rx * c + ry * s) / sx + ox
            ly = (-rx * s + ry * c) / sy + oy
            if lx >= 0.0 && ly >= 0.0 && lx < Float64(qw) && ly < Float64(qh)
                src_x::Int32 = qx + f64_to_i32(lx)
                src_y::Int32 = qy + f64_to_i32(ly)
                src::Ptr{UInt8} = pixels + Int(src_y * pitch + src_x * Int32(4))
                a::UInt8 = unsafe_load(src + 3)
                if a != UInt8(0)
                    buf::Ptr{Float64} = Ptr{Float64}(wasm_malloc(UInt32(16)))
                    if buf != Ptr{Float64}(C_NULL)
                        api_apply(Float64(x), Float64(y), buf, Ptr{Float64}(Ptr{UInt8}(buf) + 8))
                        put_pixel(
                            f64_to_i32(unsafe_load(buf)), f64_to_i32(unsafe_load(Ptr{Float64}(Ptr{UInt8}(buf) + 8))),
                            pack_argb(a, unsafe_load(src + 2), unsafe_load(src + 1), unsafe_load(src)),
                        )
                        wasm_free(Ptr{Cvoid}(buf))
                    end
                end
            end
            x += Int32(1)
        end
        y += Int32(1)
    end
    return
end

function graphics_new_font(path::Ptr{UInt8}, size::Int32)::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || path == Ptr{UInt8}(C_NULL) || size <= Int32(0)
        return Int32(-1)
    end
    font::Ptr{Cvoid} = llvm_TTF_OpenFont(path, size)
    if font == Ptr{Cvoid}(C_NULL)
        return Int32(-1)
    end
    i::Int32 = Int32(0)
    while i < API_FONT_CAP
        if unsafe_load(state.fonts + Int(i) * Int(sizeof(Ptr{Cvoid}))) == Ptr{Cvoid}(C_NULL)
            unsafe_store!(state.fonts + Int(i) * Int(sizeof(Ptr{Cvoid})), font)
            if state.font < Int32(0)
                state.font = i
            end
            return i
        end
        i += Int32(1)
    end
    return Int32(-1)
end

function graphics_set_font(id::Int32)
    state::Ptr{ApiState} = api_state()
    if state != Ptr{ApiState}(C_NULL)
        state.font = id
    end
    return
end

function graphics_print(text::Ptr{UInt8}, x::Int32, y::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || text == Ptr{UInt8}(C_NULL) || state.font < Int32(0) || state.font >= API_FONT_CAP
        return
    end
    font::Ptr{Cvoid} = unsafe_load(state.fonts + Int(state.font) * Int(sizeof(Ptr{Cvoid})))
    color::UInt32 = state.color
    surface::Ptr{SDL_Surface} = llvm_ttf_render(
        font, text,
        color_u8(Int32((color >> 16) & UInt32(255))),
        color_u8(Int32((color >> 8) & UInt32(255))),
        color_u8(Int32(color & UInt32(255))),
        color_u8(Int32((color >> 24) & UInt32(255))),
    )
    id_surface::Ptr{SDL_Surface} = surface
    if id_surface == Ptr{SDL_Surface}(C_NULL)
        return
    end
    converted::Ptr{SDL_Surface} = llvm_SDL_ConvertSurfaceFormat(id_surface, UInt32(SDL_PIXELFORMAT_ARGB8888))
    llvm_SDL_FreeSurface(id_surface)
    api_blit_surface(converted, x, y)
    if converted != Ptr{SDL_Surface}(C_NULL)
        llvm_SDL_FreeSurface(converted)
    end
    return
end

function font_get_width(text::Ptr{UInt8})::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || text == Ptr{UInt8}(C_NULL) || state.font < Int32(0)
        return Int32(0)
    end
    font::Ptr{Cvoid} = unsafe_load(state.fonts + Int(state.font) * Int(sizeof(Ptr{Cvoid})))
    buf::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(8)))
    if buf == Ptr{Int32}(C_NULL)
        return Int32(0)
    end
    llvm_ttf_size(font, text, buf, Ptr{Int32}(Ptr{UInt8}(buf) + 4))
    w::Int32 = unsafe_load(buf)
    wasm_free(Ptr{Cvoid}(buf))
    return w
end

function font_get_height()::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || state.font < Int32(0)
        return Int32(0)
    end
    font::Ptr{Cvoid} = unsafe_load(state.fonts + Int(state.font) * Int(sizeof(Ptr{Cvoid})))
    text::Ptr{UInt8} = str_ptr(w"Ag")
    buf::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(8)))
    if buf == Ptr{Int32}(C_NULL)
        wasm_free(text)
        return Int32(0)
    end
    llvm_ttf_size(font, text, buf, Ptr{Int32}(Ptr{UInt8}(buf) + 4))
    h::Int32 = unsafe_load(Ptr{Int32}(Ptr{UInt8}(buf) + 4))
    wasm_free(Ptr{Cvoid}(buf))
    wasm_free(text)
    return h
end

function audio_new_source(path::Ptr{UInt8}, kind::Int32)::Int32
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || path == Ptr{UInt8}(C_NULL)
        return Int32(-1)
    end
    i::Int32 = Int32(0)
    while i < API_SOUND_CAP
        slot::ApiSound = unsafe_load(state.sounds + Int(i) * Int(sizeof(ApiSound)))
        if slot.chunk == Ptr{Mix_Chunk}(C_NULL) && slot.music == Ptr{Cvoid}(C_NULL)
            if kind == Int32(1)
                music::Ptr{Cvoid} = llvm_Mix_LoadMUS(path)
                if music == Ptr{Cvoid}(C_NULL)
                    return Int32(-1)
                end
                unsafe_store!(state.sounds + Int(i) * Int(sizeof(ApiSound)), ApiSound(Ptr{Mix_Chunk}(C_NULL), music, Int32(1), Int32(-1), Int32(128), Int32(1)))
            else
                chunk::Ptr{Mix_Chunk} = llvm_Mix_LoadWAV(path)
                if chunk == Ptr{Mix_Chunk}(C_NULL)
                    return Int32(-1)
                end
                unsafe_store!(state.sounds + Int(i) * Int(sizeof(ApiSound)), ApiSound(chunk, Ptr{Cvoid}(C_NULL), Int32(0), Int32(-1), Int32(128), Int32(0)))
            end
            return i
        end
        i += Int32(1)
    end
    return Int32(-1)
end

function audio_play(id::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_SOUND_CAP
        return
    end
    slot::ApiSound = unsafe_load(state.sounds + Int(id) * Int(sizeof(ApiSound)))
    if slot.kind == Int32(1)
        llvm_Mix_PlayMusic(slot.music, slot.loop == Int32(0) ? Int32(0) : Int32(-1))
        llvm_Mix_VolumeMusic(slot.volume)
    elseif slot.chunk != Ptr{Mix_Chunk}(C_NULL)
        loops::Int32 = slot.loop == Int32(0) ? Int32(0) : Int32(-1)
        channel::Int32 = llvm_Mix_PlayChannel(Int32(-1), slot.chunk, loops)
        llvm_Mix_Volume(channel, slot.volume)
        unsafe_store!(state.sounds + Int(id) * Int(sizeof(ApiSound)), ApiSound(slot.chunk, slot.music, slot.kind, channel, slot.volume, slot.loop))
    end
    return
end

function audio_stop(id::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_SOUND_CAP
        return
    end
    slot::ApiSound = unsafe_load(state.sounds + Int(id) * Int(sizeof(ApiSound)))
    if slot.kind == Int32(1)
        llvm_Mix_HaltMusic()
    elseif slot.channel >= Int32(0)
        llvm_Mix_HaltChannel(slot.channel)
    end
    return
end

function audio_pause(id::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_SOUND_CAP
        return
    end
    slot::ApiSound = unsafe_load(state.sounds + Int(id) * Int(sizeof(ApiSound)))
    if slot.kind == Int32(1)
        llvm_Mix_PauseMusic()
    elseif slot.channel >= Int32(0)
        llvm_Mix_Pause(slot.channel)
    end
    return
end

function audio_set_volume(id::Int32, volume::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_SOUND_CAP
        return
    end
    slot::ApiSound = unsafe_load(state.sounds + Int(id) * Int(sizeof(ApiSound)))
    unsafe_store!(state.sounds + Int(id) * Int(sizeof(ApiSound)), ApiSound(slot.chunk, slot.music, slot.kind, slot.channel, volume, slot.loop))
    if slot.kind == Int32(1)
        llvm_Mix_VolumeMusic(volume)
    elseif slot.channel >= Int32(0)
        llvm_Mix_Volume(slot.channel, volume)
    end
    return
end

function audio_set_looping(id::Int32, loop::Int32)
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || id < Int32(0) || id >= API_SOUND_CAP
        return
    end
    slot::ApiSound = unsafe_load(state.sounds + Int(id) * Int(sizeof(ApiSound)))
    unsafe_store!(state.sounds + Int(id) * Int(sizeof(ApiSound)), ApiSound(slot.chunk, slot.music, slot.kind, slot.channel, slot.volume, loop))
    return
end

function audio_set_master_volume(volume::Int32)
    llvm_Mix_Volume(Int32(-1), volume)
    llvm_Mix_VolumeMusic(volume)
    return
end

function filesystem_exists(path::Ptr{UInt8})::Int32
    if path == Ptr{UInt8}(C_NULL)
        return Int32(0)
    end
    mode::Ptr{UInt8} = str_ptr(w"rb")
    file::Ptr{Cvoid} = llvm_fopen(path, mode)
    wasm_free(mode)
    if file == Ptr{Cvoid}(C_NULL)
        return Int32(0)
    end
    llvm_fclose(file)
    return Int32(1)
end

function filesystem_read(path::Ptr{UInt8}, buf::Ptr{UInt8}, cap::Int32)::Int32
    if path == Ptr{UInt8}(C_NULL) || buf == Ptr{UInt8}(C_NULL) || cap <= Int32(0)
        return Int32(0)
    end
    file::FileBytes = read_file(path)
    if file.ptr == Ptr{UInt8}(C_NULL)
        return Int32(0)
    end
    n::Int32 = file.len % Int32
    if n > cap
        n = cap
    end
    i::Int32 = Int32(0)
    while i < n
        unsafe_store!(buf + Int(i), unsafe_load(file.ptr + Int(i)))
        i += Int32(1)
    end
    wasm_free(file.ptr)
    return n
end

function filesystem_write(path::Ptr{UInt8}, data::Ptr{UInt8}, len::Int32)::Int32
    if path == Ptr{UInt8}(C_NULL) || data == Ptr{UInt8}(C_NULL) || len < Int32(0)
        return Int32(0)
    end
    mode::Ptr{UInt8} = str_ptr(w"wb")
    file::Ptr{Cvoid} = llvm_fopen(path, mode)
    wasm_free(mode)
    if file == Ptr{Cvoid}(C_NULL)
        return Int32(0)
    end
    wrote::Int64 = llvm_fwrite(data, Int64(1), Int64(len), file)
    llvm_fclose(file)
    return wrote == Int64(len) ? Int32(1) : Int32(0)
end

function filesystem_save_path(name::Ptr{UInt8})::Ptr{UInt8}
    home::Ptr{UInt8} = str_ptr(w"HOME")
    root::Ptr{UInt8} = llvm_getenv(home)
    wasm_free(home)
    if root == Ptr{UInt8}(C_NULL) || name == Ptr{UInt8}(C_NULL)
        return Ptr{UInt8}(C_NULL)
    end
    root_len::UInt32 = cstring_length(root)
    name_len::UInt32 = cstring_length(name)
    out::Ptr{UInt8} = Ptr{UInt8}(wasm_malloc(root_len + name_len + UInt32(2)))
    if out == Ptr{UInt8}(C_NULL)
        return out
    end
    at::UInt32 = copy_cstring_bytes(out, UInt32(0), root)
    unsafe_store!(out + at, UInt8(0x2f))
    at = copy_cstring_bytes(out, at + UInt32(1), name)
    unsafe_store!(out + at, UInt8(0))
    return out
end

function math_clamp(x::Float64, lo::Float64, hi::Float64)::Float64
    if x < lo
        return lo
    end
    if x > hi
        return hi
    end
    return x
end

function math_lerp(a::Float64, b::Float64, t::Float64)::Float64
    return a + (b - a) * t
end

function math_random()::Float64
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL)
        return 0.0
    end
    state.rng = state.rng * UInt32(1664525) + UInt32(1013904223)
    return Float64(state.rng) / 4294967296.0
end

function math_sqrt(x::Float64)::Float64
    if x <= 0.0
        return 0.0
    end
    return llvm_sqrt(x)
end

function math_vec2_length(x::Float64, y::Float64)::Float64
    return math_sqrt(x * x + y * y)
end

function math_vec2_add(ax::Float64, ay::Float64, bx::Float64, by::Float64, ox::Ptr{Float64}, oy::Ptr{Float64})
    if ox != Ptr{Float64}(C_NULL)
        unsafe_store!(ox, ax + bx)
    end
    if oy != Ptr{Float64}(C_NULL)
        unsafe_store!(oy, ay + by)
    end
    return
end

function math_vec2_scale(x::Float64, y::Float64, s::Float64, ox::Ptr{Float64}, oy::Ptr{Float64})
    if ox != Ptr{Float64}(C_NULL)
        unsafe_store!(ox, x * s)
    end
    if oy != Ptr{Float64}(C_NULL)
        unsafe_store!(oy, y * s)
    end
    return
end

function math_vec2_normalize(x::Float64, y::Float64, ox::Ptr{Float64}, oy::Ptr{Float64})
    len::Float64 = math_vec2_length(x, y)
    nx::Float64 = 0.0
    ny::Float64 = 0.0
    if len > 0.0
        nx = x / len
        ny = y / len
    end
    if ox != Ptr{Float64}(C_NULL)
        unsafe_store!(ox, nx)
    end
    if oy != Ptr{Float64}(C_NULL)
        unsafe_store!(oy, ny)
    end
    return
end

function math_rect_overlap(ax::Float64, ay::Float64, aw::Float64, ah::Float64, bx::Float64, by::Float64, bw::Float64, bh::Float64)::Int32
    if ax + aw <= bx || bx + bw <= ax || ay + ah <= by || by + bh <= ay
        return Int32(0)
    end
    return Int32(1)
end

function system_get_os()::Ptr{UInt8}
    return llvm_SDL_GetPlatform()
end

function system_set_clipboard(text::Ptr{UInt8})
    if text != Ptr{UInt8}(C_NULL)
        llvm_SDL_SetClipboardText(Ptr{Cvoid}(text))
    end
    return
end

function system_get_clipboard()::Ptr{UInt8}
    state::Ptr{ApiState} = api_state()
    raw::Ptr{Cvoid} = llvm_SDL_GetClipboardText()
    if state == Ptr{ApiState}(C_NULL) || raw == Ptr{Cvoid}(C_NULL)
        return Ptr{UInt8}(C_NULL)
    end
    src::Ptr{UInt8} = Ptr{UInt8}(raw)
    n::UInt32 = cstring_length(src)
    if state.clip != Ptr{UInt8}(C_NULL)
        wasm_free(state.clip)
    end
    state.clip = Ptr{UInt8}(wasm_malloc(n + UInt32(1)))
    if state.clip == Ptr{UInt8}(C_NULL)
        return state.clip
    end
    copy_cstring_bytes(state.clip, UInt32(0), src)
    unsafe_store!(state.clip + n, UInt8(0))
    return state.clip
end

function system_open_url(url::Ptr{UInt8})
    if url != Ptr{UInt8}(C_NULL)
        llvm_SDL_OpenURL(Ptr{Cvoid}(url))
    end
    return
end

function entity_is_active(index::Int32)::Int32
    entity::SceneEntity = get_entity(index)
    return entity.is_active
end

function entity_set_active(index::Int32, active::Int32)
    scene::Ptr{Scene} = llvm_get_scene()
    if scene == Ptr{Scene}(C_NULL) || index < Int32(0) || index >= scene.entity_count
        return
    end
    entity::SceneEntity = unsafe_load(elem_ptr(scene.entities, index))
    unsafe_store!(elem_ptr(scene.entities, index), SceneEntity(
        entity.name, entity.id, entity.parent_id, entity.parent_index,
        active == Int32(0) ? Int32(0) : Int32(1), entity.persistent,
        entity.transform, entity.sprite, entity.collider, entity.rigidbody,
        entity.sound, entity.shape, entity.animator,
    ))
    return
end

function camera_follow(index::Int32, ox::Float64, oy::Float64)
    camera_set_position(get_entity_position_x(index) + ox, get_entity_position_y(index) + oy)
    return
end

function camera_set_zoom(zoom::Float64)
    scene::Ptr{Scene} = llvm_get_scene()
    if scene == Ptr{Scene}(C_NULL)
        return
    end
    cam::SceneCamera = scene.camera
    scene.camera = SceneCamera(cam.present, cam.px, cam.py, cam.sx, cam.sy, cam.ox, cam.oy, zoom, cam.br, cam.bg, cam.bb, cam.ba)
    return
end

function physics_get_mass(index::Int32)::Float64
    scene::Ptr{Scene} = llvm_get_scene()
    entity::SceneEntity = get_entity(index)
    if scene == Ptr{Scene}(C_NULL) || entity.rigidbody < Int32(0) || entity.rigidbody >= scene.rigidbody_count
        return 0.0
    end
    return unsafe_load(elem_ptr(scene.rigidbodies, entity.rigidbody)).mass
end

function physics_set_gravity(index::Int32, on::Int32)
    scene::Ptr{Scene} = llvm_get_scene()
    entity::SceneEntity = get_entity(index)
    if scene == Ptr{Scene}(C_NULL) || entity.rigidbody < Int32(0) || entity.rigidbody >= scene.rigidbody_count
        return
    end
    body::SceneRigidbody = unsafe_load(elem_ptr(scene.rigidbodies, entity.rigidbody))
    unsafe_store!(elem_ptr(scene.rigidbodies, entity.rigidbody), SceneRigidbody(
        body.entity, body.mass, body.drag, on == Int32(0) ? Int32(0) : Int32(1), body.vx, body.vy,
    ))
    return
end

function api_pair_key(a::Int32, b::Int32)::Int32
    if a < b
        return a * Int32(1024) + b
    end
    return b * Int32(1024) + a
end

function api_pair_has(pairs::Ptr{Int32}, n::Int32, key::Int32)::Int32
    i::Int32 = Int32(0)
    while i < n
        if unsafe_load(Ptr{Int32}(Ptr{UInt8}(pairs) + Int(i) * 4)) == key
            return Int32(1)
        end
        i += Int32(1)
    end
    return Int32(0)
end

function api_scan_collisions(scene::Ptr{Scene})
    state::Ptr{ApiState} = api_state()
    if state == Ptr{ApiState}(C_NULL) || scene == Ptr{Scene}(C_NULL)
        return
    end
    next::Ptr{Int32} = Ptr{Int32}(wasm_malloc(UInt32(API_PAIR_CAP) * UInt32(4)))
    if next == Ptr{Int32}(C_NULL)
        return
    end
    next_n::Int32 = Int32(0)
    i::Int32 = Int32(0)
    while i < scene.collider_count
        a::SceneCollider = unsafe_load(elem_ptr(scene.colliders, i))
        if a.enabled > Int32(0) && a.entity >= Int32(0) && a.entity < scene.entity_count
            ea::SceneEntity = unsafe_load(elem_ptr(scene.entities, a.entity))
            if ea.is_active != Int32(0) && ea.transform >= Int32(0)
                ta::SceneTransform = unsafe_load(elem_ptr(scene.transforms, ea.transform))
                j::Int32 = i + Int32(1)
                while j < scene.collider_count
                    b::SceneCollider = unsafe_load(elem_ptr(scene.colliders, j))
                    if b.enabled > Int32(0) && b.entity >= Int32(0) && b.entity < scene.entity_count && b.entity != a.entity
                        eb::SceneEntity = unsafe_load(elem_ptr(scene.entities, b.entity))
                        if eb.is_active != Int32(0) && eb.transform >= Int32(0)
                            tb::SceneTransform = unsafe_load(elem_ptr(scene.transforms, eb.transform))
                            hit::Int32 = math_rect_overlap(
                                ta.px + a.ox, ta.py + a.oy, ta.sx * a.width, ta.sy * a.height,
                                tb.px + b.ox, tb.py + b.oy, tb.sx * b.width, tb.sy * b.height,
                            )
                            if hit == Int32(1) && next_n < API_PAIR_CAP
                                key::Int32 = api_pair_key(a.entity, b.entity)
                                unsafe_store!(Ptr{Int32}(Ptr{UInt8}(next) + Int(next_n) * 4), key)
                                next_n += Int32(1)
                                if api_pair_has(state.pairs, state.pair_n, key) == Int32(0)
                                    llvm_game_collision_begin(a.entity, b.entity)
                                end
                            end
                        end
                    end
                    j += Int32(1)
                end
            end
        end
        i += Int32(1)
    end
    i = Int32(0)
    while i < state.pair_n
        key = unsafe_load(Ptr{Int32}(Ptr{UInt8}(state.pairs) + Int(i) * 4))
        if api_pair_has(next, next_n, key) == Int32(0)
            lo::Int32 = unsafe_trunc(Int32, Float64(key) / 1024.0)
            llvm_game_collision_end(lo, key - lo * Int32(1024))
        end
        i += Int32(1)
    end
    i = Int32(0)
    while i < next_n
        unsafe_store!(Ptr{Int32}(Ptr{UInt8}(state.pairs) + Int(i) * 4), unsafe_load(Ptr{Int32}(Ptr{UInt8}(next) + Int(i) * 4)))
        i += Int32(1)
    end
    state.pair_n = next_n
    wasm_free(Ptr{Cvoid}(next))
    return
end

function llvm_game_configure()
    Base.llvmcall(("""
        declare void @game_configure() nounwind
        define void @main() {
        entry:
            call void @game_configure()
            ret void
        }
    """, "main"), Cvoid, Tuple{})
    return
end

function llvm_game_mouse_pressed(button::Int32, x::Int32, y::Int32)
    Base.llvmcall(("""
        declare void @game_mouse_pressed(i32, i32, i32) nounwind
        define void @main(i32 %button, i32 %x, i32 %y) {
        entry:
            call void @game_mouse_pressed(i32 %button, i32 %x, i32 %y)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32, Int32}, button, x, y)
    return
end

function llvm_game_mouse_released(button::Int32, x::Int32, y::Int32)
    Base.llvmcall(("""
        declare void @game_mouse_released(i32, i32, i32) nounwind
        define void @main(i32 %button, i32 %x, i32 %y) {
        entry:
            call void @game_mouse_released(i32 %button, i32 %x, i32 %y)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32, Int32}, button, x, y)
    return
end

function llvm_game_mouse_moved(x::Int32, y::Int32)
    Base.llvmcall(("""
        declare void @game_mouse_moved(i32, i32) nounwind
        define void @main(i32 %x, i32 %y) {
        entry:
            call void @game_mouse_moved(i32 %x, i32 %y)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32}, x, y)
    return
end

function llvm_game_wheel_moved(x::Int32, y::Int32)
    Base.llvmcall(("""
        declare void @game_wheel_moved(i32, i32) nounwind
        define void @main(i32 %x, i32 %y) {
        entry:
            call void @game_wheel_moved(i32 %x, i32 %y)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32}, x, y)
    return
end

function llvm_game_resized(width::Int32, height::Int32)
    Base.llvmcall(("""
        declare void @game_resized(i32, i32) nounwind
        define void @main(i32 %width, i32 %height) {
        entry:
            call void @game_resized(i32 %width, i32 %height)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32}, width, height)
    return
end

function llvm_game_focus(focused::Int32)
    Base.llvmcall(("""
        declare void @game_focus(i32) nounwind
        define void @main(i32 %focused) {
        entry:
            call void @game_focus(i32 %focused)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32}, focused)
    return
end

function llvm_game_collision_begin(a::Int32, b::Int32)
    Base.llvmcall(("""
        declare void @game_collision_begin(i32, i32) nounwind
        define void @main(i32 %a, i32 %b) {
        entry:
            call void @game_collision_begin(i32 %a, i32 %b)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32}, a, b)
    return
end

function llvm_game_collision_end(a::Int32, b::Int32)
    Base.llvmcall(("""
        declare void @game_collision_end(i32, i32) nounwind
        define void @main(i32 %a, i32 %b) {
        entry:
            call void @game_collision_end(i32 %a, i32 %b)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32}, a, b)
    return
end
