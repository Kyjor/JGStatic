# Entry point for compile_library.jl (same pattern as sc-game/library.jl).
using StaticTools

include("common/constants.jl")
include("platform/structs.jl")

include("platform/llvm_functions.jl")
include("platform/llvm_bindings.jl")
include("common/wallocstring.jl")
#include("common/static_constants.jl")
include("common/static_structs.jl")
include("common/static_helpers.jl")
include("platform/hook_functions.jl")
include("scene/scene_json.jl")
include("scene/scene_load.jl")
include("scene/wireframe_model.jl")
include("engine/static_functions.jl")
include("scene/model3d.jl")
if !@isdefined(JG_USE_GPU)
    const JG_USE_GPU = false
end
if !@isdefined(JG_USE_BGFX)
    const JG_USE_BGFX = false
end
if JG_USE_GPU
    include("engine/render3d_gpu.jl")
else
    include("engine/render3d.jl")
end
