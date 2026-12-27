# Extra SDL/TTF/mixer/libc calls used by the public game API.

function llvm_Mix_LoadMUS(file::Ptr{UInt8})::Ptr{Cvoid}
    return Base.llvmcall(("""
        declare i8* @Mix_LoadMUS(i8*) nounwind
        define i8* @main(i8* %file) {
        entry:
            %r = call i8* @Mix_LoadMUS(i8* %file)
            ret i8* %r
        }
    """, "main"), Ptr{Cvoid}, Tuple{Ptr{UInt8}}, file)
end

function llvm_Mix_PlayMusic(music::Ptr{Cvoid}, loops::Int32)::Int32
    return Base.llvmcall(("""
        declare i32 @Mix_PlayMusic(i8*, i32) nounwind
        define i32 @main(i8* %music, i32 %loops) {
        entry:
            %r = call i32 @Mix_PlayMusic(i8* %music, i32 %loops)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Ptr{Cvoid}, Int32}, music, loops)
end

function llvm_Mix_HaltMusic()::Int32
    return Base.llvmcall(("""
        declare i32 @Mix_HaltMusic() nounwind
        define i32 @main() {
        entry:
            %r = call i32 @Mix_HaltMusic()
            ret i32 %r
        }
    """, "main"), Int32, Tuple{})
end

function llvm_Mix_PauseMusic()
    Base.llvmcall(("""
        declare void @Mix_PauseMusic() nounwind
        define void @main() {
        entry:
            call void @Mix_PauseMusic()
            ret void
        }
    """, "main"), Cvoid, Tuple{})
    return
end

function llvm_Mix_ResumeMusic()
    Base.llvmcall(("""
        declare void @Mix_ResumeMusic() nounwind
        define void @main() {
        entry:
            call void @Mix_ResumeMusic()
            ret void
        }
    """, "main"), Cvoid, Tuple{})
    return
end

function llvm_Mix_VolumeMusic(volume::Int32)::Int32
    return Base.llvmcall(("""
        declare i32 @Mix_VolumeMusic(i32) nounwind
        define i32 @main(i32 %volume) {
        entry:
            %r = call i32 @Mix_VolumeMusic(i32 %volume)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Int32}, volume)
end

function llvm_Mix_Pause(channel::Int32)
    Base.llvmcall(("""
        declare void @Mix_Pause(i32) nounwind
        define void @main(i32 %channel) {
        entry:
            call void @Mix_Pause(i32 %channel)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32}, channel)
    return
end

function llvm_Mix_HaltChannel(channel::Int32)::Int32
    return Base.llvmcall(("""
        declare i32 @Mix_HaltChannel(i32) nounwind
        define i32 @main(i32 %channel) {
        entry:
            %r = call i32 @Mix_HaltChannel(i32 %channel)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Int32}, channel)
end

function llvm_TTF_Init()::Int32
    return Base.llvmcall(("""
        declare i32 @TTF_Init() nounwind
        define i32 @main() {
        entry:
            %r = call i32 @TTF_Init()
            ret i32 %r
        }
    """, "main"), Int32, Tuple{})
end

function llvm_TTF_OpenFont(file::Ptr{UInt8}, size::Int32)::Ptr{Cvoid}
    return Base.llvmcall(("""
        declare i8* @TTF_OpenFont(i8*, i32) nounwind
        define i8* @main(i8* %file, i32 %size) {
        entry:
            %r = call i8* @TTF_OpenFont(i8* %file, i32 %size)
            ret i8* %r
        }
    """, "main"), Ptr{Cvoid}, Tuple{Ptr{UInt8}, Int32}, file, size)
end

function llvm_ttf_render(font::Ptr{Cvoid}, text::Ptr{UInt8}, r::UInt8, g::UInt8, b::UInt8, a::UInt8)::Ptr{SDL_Surface}
    return Base.llvmcall(("""
        declare i8* @jg_ttf_render(i8*, i8*, i8, i8, i8, i8) nounwind
        define i8* @main(i8* %font, i8* %text, i8 %r, i8 %g, i8 %b, i8 %a) {
        entry:
            %s = call i8* @jg_ttf_render(i8* %font, i8* %text, i8 %r, i8 %g, i8 %b, i8 %a)
            ret i8* %s
        }
    """, "main"), Ptr{SDL_Surface}, Tuple{Ptr{Cvoid}, Ptr{UInt8}, UInt8, UInt8, UInt8, UInt8}, font, text, r, g, b, a)
end

function llvm_jg_threads_set(count::Int32)
    Base.llvmcall(("""
        declare void @jg_threads_set(i32) nounwind
        define void @main(i32 %count) {
        entry:
            call void @jg_threads_set(i32 %count)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32}, count)
    return
end

function llvm_jg_threads_count()::Int32
    return Base.llvmcall(("""
        declare i32 @jg_threads_count() nounwind
        define i32 @main() {
        entry:
            %n = call i32 @jg_threads_count()
            ret i32 %n
        }
    """, "main"), Int32, Tuple{})
end

function llvm_jg_threads_run(kind::Int32, bands::Int32)
    Base.llvmcall(("""
        declare void @jg_threads_run(i32, i32) nounwind
        define void @main(i32 %kind, i32 %bands) {
        entry:
            call void @jg_threads_run(i32 %kind, i32 %bands)
            ret void
        }
    """, "main"), Cvoid, Tuple{Int32, Int32}, kind, bands)
    return
end

function llvm_ttf_size(font::Ptr{Cvoid}, text::Ptr{UInt8}, w::Ptr{Int32}, h::Ptr{Int32})::Int32
    return Base.llvmcall(("""
        declare i32 @jg_ttf_size(i8*, i8*, i32*, i32*) nounwind
        define i32 @main(i8* %font, i8* %text, i32* %w, i32* %h) {
        entry:
            %r = call i32 @jg_ttf_size(i8* %font, i8* %text, i32* %w, i32* %h)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Ptr{Cvoid}, Ptr{UInt8}, Ptr{Int32}, Ptr{Int32}}, font, text, w, h)
end

function llvm_SDL_ConvertSurfaceFormat(surface::Ptr{SDL_Surface}, format::UInt32)::Ptr{SDL_Surface}
    return Base.llvmcall(("""
        declare i8* @SDL_ConvertSurfaceFormat(i8*, i32, i32) nounwind
        define i8* @main(i8* %surface, i32 %format) {
        entry:
            %r = call i8* @SDL_ConvertSurfaceFormat(i8* %surface, i32 %format, i32 0)
            ret i8* %r
        }
    """, "main"), Ptr{SDL_Surface}, Tuple{Ptr{SDL_Surface}, UInt32}, surface, format)
end

function llvm_fwrite(buf::Ptr{UInt8}, size::Int64, count::Int64, file::Ptr{Cvoid})::Int64
    return Base.llvmcall(("""
        declare i64 @fwrite(i8*, i64, i64, i8*) nounwind
        define i64 @main(i8* %buf, i64 %size, i64 %count, i8* %file) {
        entry:
            %r = call i64 @fwrite(i8* %buf, i64 %size, i64 %count, i8* %file)
            ret i64 %r
        }
    """, "main"), Int64, Tuple{Ptr{UInt8}, Int64, Int64, Ptr{Cvoid}}, buf, size, count, file)
end

function llvm_getenv(name::Ptr{UInt8})::Ptr{UInt8}
    return Base.llvmcall(("""
        declare i8* @getenv(i8*) nounwind
        define i8* @main(i8* %name) {
        entry:
            %r = call i8* @getenv(i8* %name)
            ret i8* %r
        }
    """, "main"), Ptr{UInt8}, Tuple{Ptr{UInt8}}, name)
end

function llvm_sqrt(x::Float64)::Float64
    return Base.llvmcall(("""
        declare double @llvm.sqrt.f64(double) nounwind
        define double @main(double %x) {
        entry:
            %r = call double @llvm.sqrt.f64(double %x)
            ret double %r
        }
    """, "main"), Float64, Tuple{Float64}, x)
end

function llvm_SDL_SetHint(name::Ptr{UInt8}, value::Ptr{UInt8})::Int32
    return Base.llvmcall(("""
        declare i32 @SDL_SetHint(i8*, i8*) nounwind
        define i32 @main(i8* %name, i8* %value) {
        entry:
            %r = call i32 @SDL_SetHint(i8* %name, i8* %value)
            ret i32 %r
        }
    """, "main"), Int32, Tuple{Ptr{UInt8}, Ptr{UInt8}}, name, value)
end

function llvm_SDL_SetWindowTitle(window::Ptr{SDL_Window}, title::Ptr{UInt8})
    Base.llvmcall(("""
        declare void @SDL_SetWindowTitle(i8*, i8*) nounwind
        define void @main(i8* %window, i8* %title) {
        entry:
            call void @SDL_SetWindowTitle(i8* %window, i8* %title)
            ret void
        }
    """, "main"), Cvoid, Tuple{Ptr{SDL_Window}, Ptr{UInt8}}, window, title)
    return
end
