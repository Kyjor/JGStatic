const RENDERER = Ptr{SDL_Renderer}(C_NULL)

struct SoftFramebuffer
    pixels::Ptr{UInt32}
    texture::Ptr{SDL_Texture}
    width::Int32
    height::Int32
end

function color_u8(value::Int32)::UInt8
    if value <= Int32(0)
        return UInt8(0)
    end
    if value >= Int32(255)
        return UInt8(255)
    end
    return unsafe_trunc(UInt8, value)
end

@inline function pack_argb(a::UInt8, r::UInt8, g::UInt8, b::UInt8)::UInt32
    return (UInt32(a) << 24) | (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
end

@inline function fb_pixel_ptr(pixels::Ptr{UInt32}, index::Int32)::Ptr{UInt32}
    return Ptr{UInt32}(Ptr{UInt8}(pixels) + Int(index) * 4)
end

@inline function _put_pixel_unchecked(pixels::Ptr{UInt32}, w::Int32, x::Int32, y::Int32, color::UInt32)
    unsafe_store!(fb_pixel_ptr(pixels, y * w + x), color)
    return nothing
end

@inline function _store_u32x4(ptr::Ptr{UInt32}, color::UInt32)
    Base.llvmcall(("""
        define void @main(i32* %ptr, i32 %color) {
        entry:
            %v0 = insertelement <4 x i32> undef, i32 %color, i32 0
            %v = shufflevector <4 x i32> %v0, <4 x i32> undef, <4 x i32> zeroinitializer
            %vptr = bitcast i32* %ptr to <4 x i32>*
            store <4 x i32> %v, <4 x i32>* %vptr, align 4
            ret void
        }
    """, "main"), Cvoid, Tuple{Ptr{UInt32}, UInt32}, ptr, color)
    return nothing
end

@inline function _store_u32x8(ptr::Ptr{UInt32}, color::UInt32)
    Base.llvmcall(("""
        define void @main(i32* %ptr, i32 %color) {
        entry:
            %v0 = insertelement <8 x i32> undef, i32 %color, i32 0
            %v = shufflevector <8 x i32> %v0, <8 x i32> undef, <8 x i32> zeroinitializer
            %vptr = bitcast i32* %ptr to <8 x i32>*
            store <8 x i32> %v, <8 x i32>* %vptr, align 4
            ret void
        }
    """, "main"), Cvoid, Tuple{Ptr{UInt32}, UInt32}, ptr, color)
    return nothing
end

function open_window(name::Ptr{UInt8})::Int32
    width::Int32 = Int32(640)
    height::Int32 = Int32(640)
    api::Ptr{ApiState} = api_state()
    if api != Ptr{ApiState}(C_NULL) && api.sized != Int32(0)
        width = api.want_w
        height = api.want_h
    else
        scene::Ptr{Scene} = llvm_get_scene()
        if scene != Ptr{Scene}(C_NULL)
            cam::SceneCamera = scene.camera
            if cam.present == Int32(1) && cam.sx > 0.0 && cam.sy > 0.0
                width = f64_to_i32(cam.sx)
                height = f64_to_i32(cam.sy)
            end
        end
    end
    window_name::Ptr{UInt8} = name
    if api != Ptr{ApiState}(C_NULL) && api.title != Ptr{UInt8}(C_NULL)
        window_name = api.title
    end
    if api != Ptr{ApiState}(C_NULL) && api.vsync != Int32(0)
        hint_name::Ptr{UInt8} = str_ptr(w"SDL_RENDER_VSYNC")
        hint_value::Ptr{UInt8} = str_ptr(w"1")
        llvm_SDL_SetHint(hint_name, hint_value)
        wasm_free(hint_name)
        wasm_free(hint_value)
    end
    window_flags::UInt32 = UInt32(0x00000020)
    if JG_USE_GPU && !JG_USE_BGFX
        llvm_SDL_GL_SetAttribute(UInt32(17), Int32(3))
        llvm_SDL_GL_SetAttribute(UInt32(18), Int32(3))
        llvm_SDL_GL_SetAttribute(UInt32(21), Int32(1))
        llvm_SDL_GL_SetAttribute(UInt32(20), Int32(2))
        llvm_SDL_GL_SetAttribute(UInt32(5), Int32(1))
        llvm_SDL_GL_SetAttribute(UInt32(6), Int32(24))
        window_flags = UInt32(0x00000002)
    end
    if JG_TARGET_WASM
        llvm_jg_web_set_canvas_size(width, height)
    end
    window::Ptr{SDL_Window} = llvm_SDL_CreateWindow(window_name, Int32(0), Int32(0), width, height, window_flags)
    if window == Ptr{SDL_Window}(C_NULL)
        printf(c"Failed to create window\n")
        msg_ptr = wasm_malloc(UInt32(100))
        msg = llvm_SDL_GetErrorMsg(msg_ptr, Int32(100))
        printf(c"Error: %s\n", msg)
        wasm_free(Ptr{Cvoid}(msg_ptr))
    end

    renderer::Ptr{SDL_Renderer} = Ptr{SDL_Renderer}(C_NULL)
    if JG_USE_GPU
        if llvm_jg_gpu_init(Ptr{Cvoid}(window)) != Int32(0)
            printf(c"Failed to create GPU context\n")
        end
    else
        flags::UInt32 = UInt32(SDL_RENDERER_ACCELERATED) #| UInt32(SDL_RENDERER_PRESENTVSYNC)
        renderer = llvm_SDL_CreateRenderer(window, Int32(-1), flags)
        if renderer == Ptr{SDL_Renderer}(C_NULL)
            printf(c"Failed to create renderer\n")
        end
    end
    llvm_set_renderer(renderer)
    if api != Ptr{ApiState}(C_NULL)
        api.window = window
    end

    nbytes::UInt32 = unsafe_trunc(UInt32, width * height) * UInt32(4)
    pixels::Ptr{UInt32} = Ptr{UInt32}(wasm_malloc(nbytes))
    texture::Ptr{SDL_Texture} = Ptr{SDL_Texture}(C_NULL)
    if !JG_USE_GPU
        texture = llvm_SDL_CreateTexture(
            renderer,
            UInt32(SDL_PIXELFORMAT_ARGB8888),
            Int32(SDL_TEXTUREACCESS_STREAMING),
            width,
            height,
        )
    end
    fb::Ptr{SoftFramebuffer} = Ptr{SoftFramebuffer}(wasm_malloc(UInt32(sizeof(SoftFramebuffer))))
    unsafe_store!(fb, SoftFramebuffer(pixels, texture, width, height))
    if texture != Ptr{SDL_Texture}(C_NULL)
        llvm_SDL_SetTextureBlendMode(texture, UInt32(SDL_BLENDMODE_BLEND))
    end
    llvm_set_framebuffer(fb)

    return Int32(-1)
end

function put_pixel(x::Int32, y::Int32, r::Int32, g::Int32, b::Int32, a::Int32)
    put_pixel(llvm_get_framebuffer(), x, y, pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b)))
    return
end

function put_pixel(x::Int32, y::Int32, color::UInt32)
    put_pixel(llvm_get_framebuffer(), x, y, color)
    return
end

function put_pixel(fb::Ptr{SoftFramebuffer}, x::Int32, y::Int32, color::UInt32)
    if fb == Ptr{SoftFramebuffer}(C_NULL)
        printf(w"Framebuffer is null\n")
        return
    end
    _put_pixel(fb, x, y, color)
    return
end

function _put_pixel(fb::Ptr{SoftFramebuffer}, x::Int32, y::Int32, color::UInt32)
    w::Int32 = fb.width
    h::Int32 = fb.height
    if x < Int32(0) || y < Int32(0) || x >= w || y >= h
        return
    end
    pixels::Ptr{UInt32} = fb.pixels
    if pixels == Ptr{UInt32}(C_NULL)
        return
    end
    unsafe_store!(fb_pixel_ptr(pixels, y * w + x), color)
    return
end


function line(ax::Int32, ay::Int32, bx::Int32, by::Int32, r::Int32, g::Int32, b::Int32, a::Int32)
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL)
        return
    end

    steep::Bool = abs(ax-bx) < abs(ay-by)
    if steep 
        ax, ay = ay, ax
        bx, by = by, bx
    end
    if ax > bx
        ax, bx = bx, ax
        ay, by = by, ay
    end

    color::UInt32 = pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b))
    
    x::Int32 = ax
    y::Int32 = ay
    ierror::Int32 = Int32(0)
    while x < bx
        # t::Float32 = Float32(x - ax) / Float32(bx - ax)
        # y::Int32 = f32_to_i32(Float32(ay) + Float32(by - ay) * t)
        
        if steep
            put_pixel(fb, y, x, color)
        else
            put_pixel(fb, x, y, color)
        end

        ierror += Int32(2) * abs(by-ay)
        y += (by > ay ? Int32(1) : Int32(-1)) * (ierror > bx - ax)
        ierror -= Int32(2) * (bx-ax) * (ierror > bx - ax)

        x += Int32(1)
    end
    return
end

# function triangle(ax::Int32, ay::Int32, bx::Int32, by::Int32, cx::Int32, cy::Int32, r::Int32, g::Int32, b::Int32, a::Int32)
#     if ay > by
#         ax, bx = bx, ax
#         ay, by = by, ay
#     end
#     if ay > cy
#         ax, cx = cx, ax
#         ay, cy = cy, ay
#     end
#     if by > cy
#         bx, cx = cx, bx
#         by, cy = cy, by
#     end
    
#     total_height::Int32 = cy - ay

#     color::UInt32 = pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b))

#     segment_height::Int32 = Int32(0)
#     x::Int32 = Int32(0)
#     y::Int32 = Int32(0)
#     x1::Int32 = Int32(0)
#     x2::Int32 = Int32(0)
#     if ay != by 
#         segment_height = by - ay 
#         y = ay

#         while y <= by 
#             x1 = ax + f32_to_i32(((Float32(cx) - Float32(ax))*(Float32(y) - Float32(ay)) / Float32(total_height)))
#             x2 = ax + f32_to_i32(((Float32(bx) - Float32(ax))*(Float32(y) - Float32(ay)) / Float32(segment_height)));
#             x = min(x1, x2)
#             while (x< max(x1,x2))  # draw a horizontal line
#                 put_pixel(x, y, color)

#                 x += Int32(1)
#             end

#             y += Int32(1)
#         end
#     end

#     if by != cy 
#         segment_height = cy - by 
#         y = by

#         while y <= cy 
#             x1 = ax + f32_to_i32(((Float32(cx) - Float32(ax))*(Float32(y) - Float32(ay)) / Float32(total_height)))
#             x2 = bx + f32_to_i32(((Float32(cx) - Float32(bx))*(Float32(y) - Float32(by)) / Float32(segment_height)));
#             x = min(x1, x2)
#             while (x< max(x1,x2))  # draw a horizontal line
#                 put_pixel(x, y, color)

#                 x += Int32(1)
#             end

#             y += Int32(1)
#         end
#     end

#     return
# end

function triangle_edge(ax::Int32, ay::Int32, bx::Int32, by::Int32, px::Int32, py::Int32)::Int32
    return (px - ax) * (by - ay) - (py - ay) * (bx - ax)
end

function triangle_area(ax::Int32, ay::Int32, bx::Int32, by::Int32, cx::Int32, cy::Int32)::Int32
    return triangle_edge(ax, ay, bx, by, cx, cy)
end

function triangle_covers(ax::Int32, ay::Int32, bx::Int32, by::Int32, cx::Int32, cy::Int32, px::Int32, py::Int32, area::Int32)::Int32
    w0::Int32 = triangle_edge(bx, by, cx, cy, px, py)
    w1::Int32 = triangle_edge(cx, cy, ax, ay, px, py)
    w2::Int32 = triangle_edge(ax, ay, bx, by, px, py)
    if area > Int32(0)
        if w0 >= Int32(0) && w1 >= Int32(0) && w2 >= Int32(0)
            return Int32(1)
        end
    elseif w0 <= Int32(0) && w1 <= Int32(0) && w2 <= Int32(0)
        return Int32(1)
    end
    return Int32(0)
end

function fill_span(pixels::Ptr{UInt32}, width::Int32, y::Int32, x0::Int32, x1::Int32, color::UInt32)
    if x1 <= x0
        return
    end
    row_ptr::Ptr{UInt32} = fb_pixel_ptr(pixels, y * width + x0)
    len::Int = Int(x1 - x0)
    i::Int = 0
    while i + 8 <= len
        _store_u32x8(row_ptr + i * 4, color)
        i += 8
    end
    while i + 4 <= len
        _store_u32x4(row_ptr + i * 4, color)
        i += 4
    end
    while i < len
        unsafe_store!(row_ptr, color, i + 1)
        i += 1
    end
    return
end

function triangle(ax::Int32, ay::Int32, bx::Int32, by::Int32, cx::Int32, cy::Int32, r::Int32, g::Int32, b::Int32, a::Int32)
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb == Ptr{SoftFramebuffer}(C_NULL)
        return
    end
    pixels::Ptr{UInt32} = fb.pixels
    if pixels == Ptr{UInt32}(C_NULL)
        return
    end
    area::Int32 = triangle_area(ax, ay, bx, by, cx, cy)
    if area == Int32(0)
        return
    end
    width::Int32 = fb.width
    height::Int32 = fb.height
    color::UInt32 = pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b))

    bbminx::Int32 = min(min(ax, bx), cx)
    bbminy::Int32 = min(min(ay, by), cy)
    bbmaxx::Int32 = max(max(ax, bx), cx)
    bbmaxy::Int32 = max(max(ay, by), cy)

    x_start::Int32 = max(Int32(0), bbminx)
    x_end::Int32 = min(width - Int32(1), bbmaxx)
    y_start::Int32 = max(Int32(0), bbminy)
    y_end::Int32 = min(height - Int32(1), bbmaxy)
    if x_start > x_end || y_start > y_end
        return
    end

    y::Int32 = y_start
    while y <= y_end
        x::Int32 = x_start
        while x <= x_end && triangle_covers(ax, ay, bx, by, cx, cy, x, y, area) == Int32(0)
            x += Int32(1)
        end
        span0::Int32 = x
        while x <= x_end && triangle_covers(ax, ay, bx, by, cx, cy, x, y, area) == Int32(1)
            x += Int32(1)
        end
        fill_span(pixels, width, y, span0, x, color)
        y += Int32(1)
    end
    return
end

function render_clear()
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    red::UInt8 = UInt8(0)
    green::UInt8 = UInt8(0)
    blue::UInt8 = UInt8(0)
    alpha::UInt8 = UInt8(255)
    scene::Ptr{Scene} = llvm_get_scene()
    if scene != Ptr{Scene}(C_NULL)
        cam::SceneCamera = scene.camera
        if cam.present == Int32(1)
            red = color_u8(cam.br)
            green = color_u8(cam.bg)
            blue = color_u8(cam.bb)
            alpha = color_u8(cam.ba)
        end
    end

    api::Ptr{ApiState} = llvm_get_api()
    fb_alpha::UInt8 = UInt8(0)
    if api != Ptr{ApiState}(C_NULL) && api.clear_set != Int32(0)
        clear_color_api::UInt32 = api.clear_color
        red = UInt8((clear_color_api >> 16) & UInt32(255))
        green = UInt8((clear_color_api >> 8) & UInt32(255))
        blue = UInt8(clear_color_api & UInt32(255))
        alpha = UInt8((clear_color_api >> 24) & UInt32(255))
        fb_alpha = alpha
    end
    clear_color::UInt32 = pack_argb(fb_alpha, red, green, blue)
    if JG_USE_GPU
        clear_color = UInt32(0)
    end
    if fb != Ptr{SoftFramebuffer}(C_NULL)
        pixels::Ptr{UInt32} = fb.pixels
        n::Int32 = fb.width * fb.height
        i::Int32 = Int32(0)
        while i < n
            unsafe_store!(fb_pixel_ptr(pixels, i), clear_color)
            i += Int32(1)
        end
    end

    renderer = llvm_get_renderer()
    llvm_SDL_SetRenderDrawColor(renderer, red, green, blue, alpha)
    llvm_SDL_RenderClear(renderer)
end

function framebuffer_resize(width::Int32, height::Int32)
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    renderer::Ptr{SDL_Renderer} = llvm_get_renderer()
    if fb == Ptr{SoftFramebuffer}(C_NULL) || renderer == Ptr{SDL_Renderer}(C_NULL)
        return
    end
    if width <= Int32(0) || height <= Int32(0)
        return
    end
    if fb.width == width && fb.height == height
        return
    end
    if fb.pixels != Ptr{UInt32}(C_NULL)
        wasm_free(Ptr{Cvoid}(fb.pixels))
    end
    if fb.texture != Ptr{SDL_Texture}(C_NULL)
        llvm_SDL_DestroyTexture(fb.texture)
    end
    nbytes::UInt32 = unsafe_trunc(UInt32, width * height) * UInt32(4)
    pixels::Ptr{UInt32} = Ptr{UInt32}(wasm_malloc(nbytes))
    texture::Ptr{SDL_Texture} = Ptr{SDL_Texture}(C_NULL)
    if !JG_USE_GPU
        texture = llvm_SDL_CreateTexture(
            renderer,
            UInt32(SDL_PIXELFORMAT_ARGB8888),
            Int32(SDL_TEXTUREACCESS_STREAMING),
            width,
            height,
        )
    end
    unsafe_store!(fb, SoftFramebuffer(pixels, texture, width, height))
    if texture != Ptr{SDL_Texture}(C_NULL)
        llvm_SDL_SetTextureBlendMode(texture, UInt32(SDL_BLENDMODE_BLEND))
    end
    return
end

function render_present()
    if JG_USE_GPU
        fb_gpu::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
        draw_fps()
        if fb_gpu != Ptr{SoftFramebuffer}(C_NULL) && fb_gpu.pixels != Ptr{UInt32}(C_NULL)
            llvm_jg_gpu_present(Ptr{Cvoid}(fb_gpu.pixels), fb_gpu.width, fb_gpu.height)
        else
            llvm_jg_gpu_present(Ptr{Cvoid}(C_NULL), Int32(0), Int32(0))
        end
        return
    end
    renderer = llvm_get_renderer()
    draw()
    fb::Ptr{SoftFramebuffer} = llvm_get_framebuffer()
    if fb != Ptr{SoftFramebuffer}(C_NULL)
        texture::Ptr{SDL_Texture} = fb.texture
        pixels::Ptr{UInt32} = fb.pixels
        if texture != Ptr{SDL_Texture}(C_NULL) && pixels != Ptr{UInt32}(C_NULL)
            pitch::Int32 = fb.width * Int32(4)
            llvm_SDL_UpdateTexture(texture, Ptr{SDL_Rect}(C_NULL), Ptr{Cvoid}(pixels), pitch)
            llvm_SDL_RenderCopy(renderer, texture, Ptr{SDL_Rect}(C_NULL), Ptr{SDL_Rect}(C_NULL))
        end
    end
    draw_fps()
    llvm_SDL_RenderPresent(renderer)
end

function renderer_slot(do_set::Int32, value::UInt64)::UInt64
    Base.llvmcall(("""
                   @g_renderer = global i64 0
                   define i64 @main(i32 %do_set, i64 %value) {
                       entry:
                       %set = icmp ne i32 %do_set, 0
                       br i1 %set, label %write, label %read
                       write:
                       store i64 %value, i64* @g_renderer
                       ret i64 %value
                       read:
                       %v = load i64, i64* @g_renderer
                       ret i64 %v
                       }
                       """, "main"), UInt64, Tuple{Int32, UInt64}, do_set, value)
end

function llvm_set_renderer(renderer::Ptr{SDL_Renderer})
    handle::UInt64 = reinterpret(UInt64, renderer)
    Base.llvmcall(("""
                   declare i64 @renderer_slot(i32, i64) nounwind

                   define void @main(i64 %value) {
                       entry:
                       call i64 @renderer_slot(i32 1, i64 %value)
                       ret void
                       }
                       """, "main"), Cvoid, Tuple{UInt64}, handle)
    return
end

function llvm_get_renderer()::Ptr{SDL_Renderer}
    handle::UInt64 = Base.llvmcall(("""
                                    declare i64 @renderer_slot(i32, i64) nounwind

                                    define i64 @main() {
                                        entry:
                                        %r = call i64 @renderer_slot(i32 0, i64 0)
                                        ret i64 %r
                                        }
                                        """, "main"), UInt64, Tuple{},)
    return reinterpret(Ptr{SDL_Renderer}, handle)
end

function fb_slot(do_set::Int32, value::UInt64)::UInt64
    Base.llvmcall(("""
                   @g_framebuffer = global i64 0
                   define i64 @main(i32 %do_set, i64 %value) {
                       entry:
                       %set = icmp ne i32 %do_set, 0
                       br i1 %set, label %write, label %read
                       write:
                       store i64 %value, i64* @g_framebuffer
                       ret i64 %value
                       read:
                       %v = load i64, i64* @g_framebuffer
                       ret i64 %v
                       }
                       """, "main"), UInt64, Tuple{Int32, UInt64}, do_set, value)
end

function llvm_set_framebuffer(fb::Ptr{SoftFramebuffer})
    handle::UInt64 = reinterpret(UInt64, fb)
    Base.llvmcall(("""
                   declare i64 @fb_slot(i32, i64) nounwind

                   define void @main(i64 %value) {
                       entry:
                       call i64 @fb_slot(i32 1, i64 %value)
                       ret void
                       }
                       """, "main"), Cvoid, Tuple{UInt64}, handle)
    return
end

function llvm_get_framebuffer()::Ptr{SoftFramebuffer}
    handle::UInt64 = Base.llvmcall(("""
                                    declare i64 @fb_slot(i32, i64) nounwind

                                    define i64 @main() {
                                        entry:
                                        %r = call i64 @fb_slot(i32 0, i64 0)
                                        ret i64 %r
                                        }
                                        """, "main"), UInt64, Tuple{},)
    return reinterpret(Ptr{SoftFramebuffer}, handle)
end
