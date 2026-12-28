""" CatmullClark subdivision for Makie plotting """
module CatmullClark

export catmullclarkstep, catmullclark, Point3f
export drawfaces, drawfaces!, displaycallback, getscene, setscene


using Statistics
using GeometryBasics
using GLMakie
using Base.Threads

# Threshold for using parallel threading in the parallelforeach function.
const PARALLEL_THRESHOLD = 1024

# Point3f is the modern type for a 3-tuple of 32-bit floats.
# A Face is defined by the points that are its vertices.
Face = Vector{GeometryBasics.Point3f}

""" An Edge is a line segment, with points sorted for canonical representation. """
struct Edge
    p1::GeometryBasics.Point3f
    p2::GeometryBasics.Point3f
    Edge(a, b) = new(min(a, b), max(a, b))
end

""" Compute the midpoint of an edge. """
edgemidpoint(edge) = (edge.p1 + edge.p2) / 2.0f0

""" Get all faces that contain a given point. """
facesforpoint(p, faces) = [f for f in faces if p in f]

""" Get all faces that contain both points of a given edge. """
facesforedge(e, faces) = [f for f in faces if (e.p1 in f) && (e.p2 in f)]

""" Check if an edge is next to a hole (i.e., it belongs to fewer than 2 faces). """
nexttohole(edge, faces) = length(facesforedge(edge, faces)) < 2

""" Compute the new edge point for a given edge based on adjacent faces. """
function newedgepoint(edge, faces)
    adjacent = facesforedge(edge, faces)
    return edgepoint(edge, map(mean, adjacent), eachindex(adjacent))
end

""" Compute the edge point given the edge, face points, and their indices. """
function edgepoint(edge, facepoints, indices)
    p1, p2, len = edge.p1, edge.p2, length(indices)
    if len == 2
        return (p1 + p2 + facepoints[indices[1]] + facepoints[indices[2]]) / 4.0f0
    elseif len == 1
        return (p1 + p2 + facepoints[indices[1]]) / 3.0f0
    end
    return (p1 + p2) / 2.0f0
end

""" Get all edges for a given face. """
function edgesforface(face)
    len = length(face)
    indices = [1:len; 1]
    return [Edge(face[indices[i]], face[indices[i+1]]) for i in 1:len]
end

""" Get all edges connected to a given point across all faces. """
function edgesforpoint(p, faces)
    f = filter(x -> p in x, faces)
    return unique(filter(e -> p == e.p1 || p == e.p2, mapreduce(edgesforface, vcat, f)))
end

""" Get the points adjacent to a given point in a face. """
function adjacentpoints(point, face)
    a_idx = findfirst(isequal(point), face)
    if a_idx === nothing
        throw(ErrorException("point $point not in face $face"))
    end
    len = length(face)

    prev_idx = mod1(a_idx - 1, len)
    next_idx = mod1(a_idx + 1, len)

    return sort([face[prev_idx], face[next_idx]])
end

""" Get the edges adjacent to a given point in a face. """
adjacentedges(point, face) = [Edge(point, x) for x in adjacentpoints(point, face)]

""" Parallel foreach loop for larger meshes. Uses threading if appropriate. """ 
function parallelforeach(f, indices)
    if Threads.nthreads() == 1 || length(indices) < PARALLEL_THRESHOLD
        foreach(f, indices)
    else
        Threads.@threads for i in indices
            f(i)
        end
    end
end

"""
    catmullclarkstep(faces)

Perform a single step of Catmull-Clark subdivision of a surface.
The faces argument is a `Vector{Face}` of all the faces of the 3D object's surface.
Faces sharing an edge use the same edge point; shared edges count once when updating a vertex.
Independent work is threaded for larger meshes when Julia is started with multiple threads.
Returns: a `Vector` of the new faces.
"""
function catmullclarkstep(faces)
    points = Point3f[]
    pointindices = Dict{Point3f, Int}()
    pointfaces = Vector{Int}[]
    pointedges = Vector{Edge}[]
    edges = Edge[]
    edgeindices = Dict{Edge, Int}()
    facepoints = Vector{Point3f}(undef, length(faces))
    offsets = Vector{Int}(undef, length(faces))
    newfacecount = 0

    for (i, face) in enumerate(faces)
        facepoints[i] = mean(face)
        offsets[i] = newfacecount
        newfacecount += length(face)
        for p in face
            if !haskey(pointindices, p)
                pointindices[p] = length(points) + 1
                push!(points, p)
                push!(pointfaces, Int[])
                push!(pointedges, Edge[])
            end
            incident = pointfaces[pointindices[p]]
            if isempty(incident) || last(incident) != i
                push!(incident, i)
            end
        end
        for edge in edgesforface(face)
            if !haskey(edgeindices, edge)
                edgeindices[edge] = length(edges) + 1
                push!(edges, edge)
                push!(pointedges[pointindices[edge.p1]], edge)
                if edge.p1 != edge.p2
                    push!(pointedges[pointindices[edge.p2]], edge)
                end
            end
        end
    end

    edgefaces = Vector{Vector{Int}}(undef, length(edges))
    for (i, edge) in enumerate(edges)
        first = pointfaces[pointindices[edge.p1]]
        second = pointfaces[pointindices[edge.p2]]
        # Either endpoint can be used to find incident faces; the smaller list saves work.
        candidates, other = length(first) <= length(second) ? (first, edge.p2) : (second, edge.p1)
        edgefaces[i] = filter(j -> other in faces[j], candidates)
    end

    edgepoints = Vector{Point3f}(undef, length(edges))
    parallelforeach(eachindex(edges)) do i
        edgepoints[i] = edgepoint(edges[i], facepoints, edgefaces[i])
    end

    vertexpoints = Vector{Point3f}(undef, length(points))
    parallelforeach(eachindex(points)) do i
        p = points[i]
        F = mean([facepoints[j] for j in pointfaces[i]])
        pe = pointedges[i]
        R = mean(map(edgemidpoint, pe))
        n = length(pe)
        vertexpoints[i] = (F + 2 * R + p * (n - 3)) / n
    end

    newfaces = Vector{Face}(undef, newfacecount)
    parallelforeach(eachindex(faces)) do i
        face = faces[i]
        for (j, point) in enumerate(face)
            prev = face[mod1(j - 1, length(face))]
            next = face[mod1(j + 1, length(face))]
            if next < prev
                prev, next = next, prev
            end
            fp1 = edgepoints[edgeindices[Edge(point, prev)]]
            fp2 = edgepoints[edgeindices[Edge(point, next)]]
            newfaces[offsets[i] + j] = [fp1, vertexpoints[pointindices[point]], fp2, facepoints[i]]
        end
    end

    return newfaces
end

"""
    catmullclark(faces, iters, callback=(x)->nothing)

Perform a multistep Catmull-Clark subdivision of a surface.
Does `iters` iterations (steps). Will call a callback function
with the results of each iteration (step) if one is provided.
Returns: the faces of the final result.
"""
function catmullclark(faces, iters, callback = (x)->nothing)
    nextfaces = faces
    for _ in 1:iters
        nextfaces = catmullclarkstep(nextfaces)
        callback(nextfaces)
    end
    return nextfaces
end

# The following helper functions are used in graphics display with Makie.
facewrapped(face) = (f = deepcopy(face); push!(f, f[1]); f)
drawface(face, colr) = lines(facewrapped(face); color = colr)
drawface!(face, colr) = lines!(facewrapped(face); color = colr)

"""
    drawfaces!(faces, colr)
Draw a set of Faces using color colr and Makie.
Add the drawing to the existing scene.
"""
drawfaces!(faces, colr) = for f in faces drawface!(f, colr) end

"""
    drawfaces(faces, colr)
Draw a set of Faces using color colr and Makie.
Place this in a new scene (a new output window).
"""
function drawfaces(faces, colr)
    fig = Figure()
    ax = Axis3(fig[1, 1])

    Makie.with_updates_suspended(fig.layout) do
        for f in faces
            lines!(ax, facewrapped(f); color = colr)
        end
    end

    return ax.scene
end

const democolors = [:red, :green, :blue, :gold]
const iterconfig = Ref((0, length(democolors), Scene()))

"""
    setscene(scene)
Set the Scene for display using Makie.
"""
setscene(s) = iterconfig[] = (iterconfig[][1], iterconfig[][2], s)

"""
    getscene()
Get the Makie.jl Scene in use for display by the package.
"""
getscene() = iterconfig[][3]

"""
    displaycallback(faces)

Display a set of Faces using Makie. This can be used as a
callback to show the steps of the catmullclark function.
"""
function displaycallback(faces)
    idx, num_colors, scene = iterconfig[]
    drawfaces!(faces, democolors[idx%num_colors+1])
    iterconfig[] = (idx + 1, num_colors, scene)

    sleep(1)
end


end # module CatmullClark
