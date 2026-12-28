""" CatmullClark subdivision for Makie plotting, with multithreaded CPU and GPU backends """
module CatmullClark

export catmullclarkstep, catmullclark, bestbackend, Point3f
export drawfaces, drawfaces!, displaycallback, getscene, setscene

using GeometryBasics
using GLMakie
using KernelAbstractions

const Face = Vector{Point3f}

# Indexed mesh. Face f uses corners[offsets[f]:offsets[f+1]-1].
# Coordinates live on the compute device; connectivity is built on the CPU.
struct Mesh{V}
    verts::V
    corners::Vector{Int32}
    offsets::Vector{Int32}
end

""" Upload a vector to the given backend and return the device array. """
function upload(backend, x::Vector{T}) where T
    y = KernelAbstractions.allocate(backend, T, length(x))
    KernelAbstractions.copyto!(backend, y, x)
    return y
end

""" Construct a Mesh from a list of faces.
    `backend` specifies the compute backend for vertex storage.
    `faces` is a collection of Face objects.
    Returns a Mesh with vertices uploaded to the backend.
"""
function Mesh(backend, faces)
    ids = Dict{Point3f, Int32}()
    verts = Point3f[]
    corners = Int32[]
    offsets = Int32[1]
    for face ∈ faces
        for p ∈ face
            push!(corners, get!(ids, p) do
                push!(verts, p)
                Int32(length(verts))
            end)
        end
        push!(offsets, length(corners) + 1)
    end
    return Mesh(upload(backend, verts), corners, offsets)
end

""" Convert a Mesh back to a list of faces on the CPU. """
function tofaces(m::Mesh)
    v = Array(m.verts)   # copy from device to CPU
    return Face[[v[m.corners[c]] for c ∈ m.offsets[f]:(m.offsets[f+1]-1)]
                for f ∈ 1:(length(m.offsets)-1)]
end

"""
    Group `vals` by `keys` (1:n) into compressed rows. Returns a tuple (start, data)
    where `start` is the starting index of each row and `data` contains the grouped values.
"""
function group(keys, vals, n)
    start = zeros(Int32, n + 1)
    start[1] = 1
    for k ∈ keys
        start[k+1] += 1
    end
    cumsum!(start, start)
    next = copy(start)
    data = Vector{Int32}(undef, length(vals))
    for (k, v) ∈ zip(keys, vals)
        data[next[k]] = v
        next[k] += 1
    end
    return start, data
end

""" Kernels. Each work item writes only its own output to avoid race conditions. """
@kernel function rowmean!(out, @Const(src), @Const(start), @Const(data))
    i = @index(Global)
    @inbounds begin
        s = zero(eltype(out))
        for k ∈ start[i]:(start[i+1]-1)
            s += src[data[k]]
        end
        out[i] = s / Float32(start[i+1] - start[i])
    end
end

""" Compute edge points for the Catmull-Clark subdivision. """
@kernel function edgepoints!(out, @Const(v), @Const(fp), @Const(a), @Const(b),
    @Const(f1), @Const(f2), @Const(nf))
    i = @index(Global)
    @inbounds begin
        s = v[a[i]] + v[b[i]]
        out[i] = nf[i] == 2 ? (s + fp[f1[i]] + fp[f2[i]]) / 4.0f0 :
                 nf[i] == 1 ? (s + fp[f1[i]]) / 3.0f0 : s / 2.0f0
    end
end

""" Compute new vertex points for the Catmull-Clark subdivision. """
@kernel function vertexpoints!(out, @Const(v), @Const(F), @Const(a), @Const(b),
    @Const(start), @Const(data))
    i = @index(Global)
    @inbounds begin
        R = zero(eltype(out))
        for k ∈ start[i]:(start[i+1]-1)
            e = data[k]
            R += (v[a[e]] + v[b[e]]) / 2.0f0
        end
        n = Float32(start[i+1] - start[i])
        out[i] = (F[i] + 2.0f0 * (R / n) + v[i] * (n - 3.0f0)) / n
    end
end

"""
    Perform one Catmull-Clark subdivision step on the given mesh `m`.
    Returns a new Mesh with updated vertices and connectivity.
"""
function step(m::Mesh)
    backend = get_backend(m.verts)
    (; corners, offsets) = m
    nv, nf, nc = length(m.verts), length(offsets) - 1, length(corners)

    ids = Dict{UInt64, Int32}()
    sizehint!(ids, nc)
    a, b, f1, f2, count = Int32[], Int32[], Int32[], Int32[], Int32[]
    celedge = Vector{Int32}(undef, nc)    # edge from each corner to the next one
    cornerface = Vector{Int32}(undef, nc)
    for f ∈ 1:nf, c ∈ offsets[f]:(offsets[f+1]-1)
        p = corners[c]
        q = corners[c+1 == offsets[f+1] ? offsets[f] : c+1]
        lo, hi = minmax(p, q)
        e = get!(ids, (UInt64(lo) << 32) | UInt64(hi)) do
            push!(a, lo)
            push!(b, hi)
            push!(f1, f)
            push!(f2, f)
            push!(count, 0)
            Int32(length(a))
        end
        count[e] += 1
        count[e] == 2 && (f2[e] = f)
        celedge[c] = e
        cornerface[c] = f
    end
    ne = length(a)

    da, db = upload(backend, a), upload(backend, b)
    vf = group(corners, cornerface, nv)
    ve = group(vcat(a, b), vcat(Int32(1):Int32(ne), Int32(1):Int32(ne)), nv)

    # New vertex order is moved vertices, then edge points, then face points.
    out = KernelAbstractions.allocate(backend, Point3f, nv + ne + nf)
    newv = view(out, 1:nv)
    ep = view(out, (nv+1):(nv+ne))
    fp = view(out, (nv+ne+1):(nv+ne+nf))
    F = KernelAbstractions.allocate(backend, Point3f, nv)

    rowmean!(backend)(fp, m.verts, upload(backend, offsets), upload(backend, corners); ndrange = nf)
    rowmean!(backend)(F, fp, upload(backend, vf[1]), upload(backend, vf[2]); ndrange = nv)
    edgepoints!(backend)(ep, m.verts, fp, da, db, upload(backend, f1),
        upload(backend, f2), upload(backend, count); ndrange = ne)
    vertexpoints!(backend)(newv, m.verts, F, da, db,
        upload(backend, ve[1]), upload(backend, ve[2]); ndrange = nv)
    KernelAbstractions.synchronize(backend)

    # One quad per old corner, keeping parent face's winding.
    newcorners = Vector{Int32}(undef, 4nc)
    Threads.@threads for f ∈ 1:nf
        for c ∈ offsets[f]:(offsets[f+1]-1)
            prev             = c == offsets[f] ? offsets[f+1]-1 : c-1
            newcorners[4c-3] = nv + celedge[prev]
            newcorners[4c-2] = corners[c]
            newcorners[4c-1] = nv + celedge[c]
            newcorners[4c]   = nv + ne + f
        end
    end
    return Mesh(out, newcorners, collect(Int32(1):Int32(4):Int32(4nc+1)))
end

""" Return a backend if the GPU package is installed and finds a usable device. """
function trygpu(package, constructor)
    id = Base.identify_package(package)
    id === nothing && return nothing
    try
        gpu = Base.require(id)
        # invokelatest in case the GPU package may have been loaded on demand
        Base.invokelatest(getproperty(gpu, :functional)) || return nothing
        return Base.invokelatest(getproperty(gpu, constructor))
    catch err
        err isa InterruptException && rethrow()
        @warn "Could not use $package" exception = err
        return nothing
    end
end

""" Return the first working GPU backend, or CPU() if there is none. """
function bestbackend()
    candidates = Sys.isapple() ? [("Metal", :MetalBackend)] :
                 [("CUDA", :CUDABackend), ("AMDGPU", :ROCBackend)]
    for (package, constructor) ∈ candidates
        backend = trygpu(package, constructor)
        backend === nothing || return backend
    end
    return CPU()
end

""" Run `f(mesh)`; if it fails on a GPU, move the mesh to the CPU and run it there. """
function withfallback(f, mesh)
    try
        return f(mesh)
    catch err
        (err isa InterruptException || get_backend(mesh.verts) isa typeof(CPU())) && rethrow()
        @warn "GPU failed; continuing on the CPU" exception = err
        verts = upload(CPU(), Array(mesh.verts))
        return f(Mesh(verts, mesh.corners, mesh.offsets))
    end
end

""" Initialize a mesh with given `backend` and `faces`. Fallback to CPU if no GPU available. """
function startmesh(backend, faces)
    try
        return Mesh(backend, faces)
    catch err
        (err isa InterruptException || backend isa typeof(CPU())) && rethrow()
        @warn "GPU failed; using the CPU" exception = err
        return Mesh(CPU(), faces)
    end
end

""" Perform Catmull-Clark subdivision on `faces` for `iters` iterations. """
function subdivide(faces, iters, callback, backend)
    mesh = startmesh(backend, faces)
    result = faces
    for i ∈ 1:iters
        mesh = withfallback(step, mesh)
        if callback !== nothing
            result = tofaces(mesh)
            callback(result)
        end
    end
    return callback === nothing ? tofaces(mesh) : result
end

"""
    catmullclark(faces, iters, callback = nothing; backend = bestbackend())

Perform `iters` subdivision steps, on a GPU if one is usable, else on the CPU.
Pass `backend = CPU()` (or a GPU backend) to choose yourself.
"""
function catmullclark(faces, iters, callback = nothing; backend = bestbackend())
    iters <= 0 && return faces
    return Base.invokelatest(subdivide, faces, iters, callback, backend)
end

"""
    catmullclarkstep(faces; backend = bestbackend())

One Catmull-Clark subdivision step. Returns the new faces.
"""
catmullclarkstep(faces; backend = bestbackend()) = catmullclark(faces, 1; backend)

""" Run all faces in one line plot separated by NaN points, as it is faster """
function wireframe(faces)
    pts = Point3f[]
    for f ∈ faces
        append!(pts, f)
        push!(pts, f[1], Point3f(NaN, NaN, NaN))
    end
    return pts
end

"""Add a wireframe of `faces` in color `colr` to the current scene."""
drawfaces!(faces, colr) = lines!(wireframe(faces); color = colr)

"""Draw a wireframe of `faces` in a new figure and return its scene."""
function drawfaces(faces, colr)
    fig = Figure()
    ax = Axis3(fig[1, 1])
    lines!(ax, wireframe(faces); color = colr)
    return ax.scene
end

# Demo parameters for display callback
const democolors = [:red, :green, :blue, :gold]
const iterconfig = Ref((0, length(democolors), Scene()))

"""Set the Scene for display using Makie."""
setscene(s) = iterconfig[] = (iterconfig[][1], iterconfig[][2], s)

"""Get the Makie Scene in use for display by the package."""
getscene() = iterconfig[][3]

"""Display faces; use as a callback to show each step of `catmullclark`."""
function displaycallback(faces)
    idx, num_colors, scene = iterconfig[]
    drawfaces!(faces, democolors[idx%num_colors+1])
    iterconfig[] = (idx + 1, num_colors, scene)
    sleep(1)
end


end # module CatmullClark
