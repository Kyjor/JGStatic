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

function open_window(name::Ptr{UInt8})::Int32
    width::Int32 = Int32(64)
    height::Int32 = Int32(64)
    scene::Ptr{Scene} = llvm_get_scene()
    if scene != Ptr{Scene}(C_NULL)
        cam::SceneCamera = scene.camera
        if cam.present == Int32(1) && cam.sx > 0.0 && cam.sy > 0.0
            width = f64_to_i32(cam.sx)
            height = f64_to_i32(cam.sy)
        end
    end
    window::Ptr{SDL_Window} = llvm_SDL_CreateWindow(name, Int32(0), Int32(0), width, height, UInt32(0))
    if window == Ptr{SDL_Window}(C_NULL)
        printf(c"Failed to create window\n")
        msg_ptr = wasm_malloc(UInt32(100))
        msg = llvm_SDL_GetErrorMsg(msg_ptr, Int32(100))
        printf(c"Error: %s\n", msg)
        wasm_free(Ptr{Cvoid}(msg_ptr))
    end

    flags::UInt32 = UInt32(SDL_RENDERER_ACCELERATED) #| UInt32(SDL_RENDERER_PRESENTVSYNC)
    renderer::Ptr{SDL_Renderer} = llvm_SDL_CreateRenderer(window, Int32(-1), flags)
    if renderer == Ptr{SDL_Renderer}(C_NULL)
        printf(c"Failed to create renderer\n")
    end
    llvm_set_renderer(renderer)

    nbytes::UInt32 = unsafe_trunc(UInt32, width * height) * UInt32(4)
    pixels::Ptr{UInt32} = Ptr{UInt32}(wasm_malloc(nbytes))
    texture::Ptr{SDL_Texture} = llvm_SDL_CreateTexture(
        renderer,
        UInt32(SDL_PIXELFORMAT_ARGB8888),
        Int32(SDL_TEXTUREACCESS_STREAMING),
        width,
        height,
    )
    fb::Ptr{SoftFramebuffer} = Ptr{SoftFramebuffer}(wasm_malloc(UInt32(sizeof(SoftFramebuffer))))
    unsafe_store!(fb, SoftFramebuffer(pixels, texture, width, height))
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

function triangle(ax::Int32, ay::Int32, bx::Int32, by::Int32, cx::Int32, cy::Int32, r::Int32, g::Int32, b::Int32, a::Int32)
    if ay > by
        ax, bx = bx, ax
        ay, by = by, ay
    end
    if ay > cy
        ax, cx = cx, ax
        ay, cy = cy, ay
    end
    if by > cy
        bx, cx = cx, bx
        by, cy = cy, by
    end
    
    total_height::Int32 = cy - ay

    color::UInt32 = pack_argb(color_u8(a), color_u8(r), color_u8(g), color_u8(b))
    if ay != by 
        segment_height::Int32 = by - ay 
        y::Int32 = ay

        while y <= by 
            x1::Int32 = ax + f32_to_i32(((Float32(cx) - Float32(ax))*(Float32(y) - Float32(ay)) / Float32(total_height)))
            x2::Int32 = ax + f32_to_i32(((Float32(bx) - Float32(ax))*(Float32(y) - Float32(ay)) / Float32(segment_height)));
            x = min(x1, x2)
            while (x< max(x1,x2))  # draw a horizontal line
                put_pixel(x, y, color)

                x += Int32(1)
            end

            y += Int32(1)
        end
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

    clear_color::UInt32 = pack_argb(alpha, red, green, blue)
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

function render_present()
    renderer = llvm_get_renderer()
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
