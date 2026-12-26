const SDL_EVENT_BYTES = UInt32(56)
const SDL_EVENT_QUIT = UInt32(256)
const SDL_EVENT_KEYDOWN = UInt32(768)
const SDL_EVENT_KEYUP = UInt32(769)
const SDL_EVENT_MOUSEMOTION = UInt32(1024)
const SDL_EVENT_MOUSEBUTTONDOWN = UInt32(1025)
const SDL_EVENT_MOUSEBUTTONUP = UInt32(1026)
const SDL_EVENT_MOUSEWHEEL = UInt32(1027)
const SDL_EVENT_WINDOW = UInt32(512)
const SDL_WINDOWEVENT_RESIZED = UInt8(5)
const SDL_WINDOWEVENT_SIZE_CHANGED = UInt8(6)
const SDL_WINDOWEVENT_FOCUS_GAINED = UInt8(12)
const SDL_WINDOWEVENT_FOCUS_LOST = UInt8(13)

function poll_events()::Int32
    event_ptr::Ptr{SDL_Event} = Ptr{SDL_Event}(wasm_malloc(SDL_EVENT_BYTES))
    quit::Int32 = Int32(0)
    while llvm_SDL_PollEvent(event_ptr) != Int32(0)
        event_type::UInt32 = event_ptr.type
        key::Int32 = Int32(0)
        if event_type == SDL_EVENT_QUIT
            # Emscripten may deliver spurious QUIT before the first present TODO: handle
            quit = Int32(1)
        elseif event_type == SDL_EVENT_KEYDOWN
            key = Int32(event_ptr.key.keysym.sym)
            api_note_key(key, Int32(1))
            llvm_game_key_pressed(key)
        elseif event_type == SDL_EVENT_KEYUP
            key = Int32(event_ptr.key.keysym.sym)
            api_note_key(key, Int32(0))
            llvm_game_key_released(key)
        elseif event_type == SDL_EVENT_MOUSEMOTION
            bytes::Ptr{UInt8} = Ptr{UInt8}(event_ptr)
            mx::Int32 = unsafe_load(Ptr{Int32}(bytes + 20))
            my::Int32 = unsafe_load(Ptr{Int32}(bytes + 24))
            state::Ptr{ApiState} = api_state()
            if state != Ptr{ApiState}(C_NULL)
                state.mouse_x = mx
                state.mouse_y = my
            end
            llvm_game_mouse_moved(mx, my)
        elseif event_type == SDL_EVENT_MOUSEBUTTONDOWN
            bytes = Ptr{UInt8}(event_ptr)
            button::Int32 = Int32(unsafe_load(bytes + 16))
            mx = unsafe_load(Ptr{Int32}(bytes + 20))
            my = unsafe_load(Ptr{Int32}(bytes + 24))
            state = api_state()
            if state != Ptr{ApiState}(C_NULL)
                state.mouse_x = mx
                state.mouse_y = my
                if button >= Int32(1) && button <= Int32(3)
                    state.mouse_buttons = state.mouse_buttons | (Int32(1) << (button - Int32(1)))
                end
            end
            llvm_game_mouse_pressed(button, mx, my)
        elseif event_type == SDL_EVENT_MOUSEBUTTONUP
            bytes = Ptr{UInt8}(event_ptr)
            button = Int32(unsafe_load(bytes + 16))
            mx = unsafe_load(Ptr{Int32}(bytes + 20))
            my = unsafe_load(Ptr{Int32}(bytes + 24))
            state = api_state()
            if state != Ptr{ApiState}(C_NULL)
                state.mouse_x = mx
                state.mouse_y = my
                if button >= Int32(1) && button <= Int32(3)
                    state.mouse_buttons = state.mouse_buttons & ~(Int32(1) << (button - Int32(1)))
                end
            end
            llvm_game_mouse_released(button, mx, my)
        elseif event_type == SDL_EVENT_MOUSEWHEEL
            bytes = Ptr{UInt8}(event_ptr)
            wx::Int32 = unsafe_load(Ptr{Int32}(bytes + 16))
            wy::Int32 = unsafe_load(Ptr{Int32}(bytes + 20))
            state = api_state()
            if state != Ptr{ApiState}(C_NULL)
                state.wheel_x = wx
                state.wheel_y = wy
            end
            llvm_game_wheel_moved(wx, wy)
        elseif event_type == SDL_EVENT_WINDOW
            bytes = Ptr{UInt8}(event_ptr)
            kind::UInt8 = unsafe_load(bytes + 12)
            if kind == SDL_WINDOWEVENT_RESIZED || kind == SDL_WINDOWEVENT_SIZE_CHANGED
                ww::Int32 = unsafe_load(Ptr{Int32}(bytes + 16))
                wh::Int32 = unsafe_load(Ptr{Int32}(bytes + 20))
                framebuffer_resize(ww, wh)
                llvm_game_resized(ww, wh)
            elseif kind == SDL_WINDOWEVENT_FOCUS_GAINED
                llvm_game_focus(Int32(1))
            elseif kind == SDL_WINDOWEVENT_FOCUS_LOST
                llvm_game_focus(Int32(0))
            end
        end
    end
    wasm_free(Ptr{Cvoid}(event_ptr))
    if api_wants_quit() != Int32(0)
        return Int32(1)
    end
    return quit
end
