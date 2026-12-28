# CatmullClark.jl

![Subdivided donut mesh](donut.png)

CatmullClark.jl smooths 3D polygon meshes using Catmull-Clark subdivision. It uses
KernelAbstractions for computation and GLMakie for optional visualization.

## Installation

```julia
using Pkg
Pkg.add(url="https://github.com/wherrera10/CatmullClark.jl")
```

The package requires Julia 1.10 or newer. It installs `GeometryBasics`, `GLMakie`,
and `KernelAbstractions`. A GPU package is optional; CPU computation works without one.

## Meshes and subdivision

`Point3f` is exported and represents a 3D point with `Float32` coordinates. A face is
a `Vector{Point3f}` whose vertices are listed in order; the last vertex connects back
to the first. The input and output are `Vector{Vector{Point3f}}`. Each face must have
at least three distinct, finite vertices, and an edge may belong to at most two faces.
Invalid input raises an `ArgumentError` when subdividing.

```julia
catmullclarkstep(faces; backend = bestbackend())
catmullclark(faces, iters, callback = nothing; backend = bestbackend())
```

`catmullclarkstep` performs one iteration. `catmullclark` performs `iters` iterations
and returns the final faces. If a callback is provided, it receives the faces after
each iteration; its return value is ignored. Zero or negative iterations return the
original input unchanged. Each iteration produces one quadrilateral for every original
corner, so quad meshes produce four times as many faces, while triangle meshes produce
three times as many.

The default `bestbackend()` selects a usable GPU if its package is available in the
active Julia environment: Metal on Apple platforms, or CUDA then AMDGPU on other
platforms. It falls back to the CPU backend when no usable GPU is found. To force CPU
computation, import `CPU` from KernelAbstractions:

```julia
using CatmullClark, KernelAbstractions

result = catmullclarkstep(faces; backend = CPU())
```

The CPU backend and threaded connectivity construction can benefit from starting
Julia with `julia --threads=auto`; `Threads.nthreads()` reports the number of Julia
threads available.

## Visualization

```julia
drawfaces(faces, color)   # Creates a standalone Makie 3D scene
drawfaces!(faces, color)  # Plots into Makie's current scene
setscene(scene)           # Selects the scene for displaycallback
getscene()                # Returns the scene selected for displaycallback
displaycallback(faces)    # Plots into the selected scene and cycles colors
```

`drawfaces` returns a scene with a 3D camera; use `display(scene)` to display it.
`drawfaces!` uses Makie's current scene, while `displaycallback` uses the scene selected with
`setscene`. The callback does not pause between iterations; add `sleep` to your own
callback if desired.

## Example

```julia
using GLMakie, CatmullClark

points = [
    Point3f(-1, -1, -1), Point3f(1, -1, -1),
    Point3f(1, 1, -1), Point3f(-1, 1, -1),
    Point3f(-1, -1, 1), Point3f(1, -1, 1),
    Point3f(1, 1, 1), Point3f(-1, 1, 1),
]
faces = [
    points[[1, 4, 3, 2]], points[[5, 6, 7, 8]],
    points[[1, 2, 6, 5]], points[[2, 3, 7, 6]],
    points[[3, 4, 8, 7]], points[[4, 1, 5, 8]],
]

scene = drawfaces(faces, :black)
display(scene)
setscene(scene)
result = catmullclark(faces, 3, displaycallback)
```


## Notes

### How many iterations do I need?

    Generally, two iterations is enough to provide a nicely rounded figure
    if starting from one with sharp corners. If a high resolution smoothing
    is desired, up to 5 or more iterations may be likely required. More
    iterations will take longer rendering times before the output is ready.

    A caveat: large numbers of iterations may take exponential time for completion.


### Do I have a choice of display method other than Makie?

    We think the best choice for OpenGL 3D graphing in Julia is currently Makie.

    Other methods can certainly be used, as long as the method can use the output
    from catmullclarkstep, which is a vector of faces, which are vectors of 3D
    point values defined as type Point{3, Float32}:

    julia> using GeometryTypes

    julia> a = [Point3f0(1, 2, 3), Point3f0(4, 5, 6)]
    2-element Array{Point{3,Float32},1}:
     [1.0, 2.0, 3.0]
     [4.0, 5.0, 6.0]

     The output of catmullclark can thus be used as a Vector{Vector{Vector{Float32}}},
     where the innermost vectors are always 3 floating point values.




## Another Example

See the demo.jl file in the /examples subdirectory, listed here:

    using Makie, CatmullClark

    const inputpoints = [
        [-1.0, -1.0, -1.0],
        [-1.0, -1.0, 1.0],
        [-1.0, 1.0, -1.0],
        [-1.0, 1.0, 1.0],
        [1.0, -1.0, -1.0],
        [1.0, -1.0, 1.0],
        [1.0, 1.0, -1.0],
        [1.0, 1.0, 1.0]
    ]

    const inputfaces = [
        [0, 4, 5, 1],
        [4, 6, 7, 5],
        [6, 2, 3, 7],
        [2, 0, 1, 3],
        [1, 5, 7, 3],
        [0, 2, 6, 4]
    ]

    const donutpoints = [
        [-2.0, -0.5, -2.0], [-2.0, -0.5, 2.0], [2.0, -0.5, -2.0], [2.0, -0.5, 2.0],
        [-1.0, -0.5, -1.0], [-1.0, -0.5, 1.0], [1.0, -0.5, -1.0], [1.0, -0.5, 1.0],
        [-2.0, 0.5, -2.0], [-2.0, 0.5, 2.0], [2.0,  0.5, -2.0], [2.0, 0.5, 2.0],
        [-1.0, 0.5, -1.0], [-1.0, 0.5, 1.0], [1.0, 0.5, -1.0], [1.0, 0.5, 1.0]]

    donutfaceindices = [
        [4, 5, 1, 0], [3, 1, 5, 7], [0, 2, 6, 4], [2, 3, 7, 6],
        [8,  9, 13, 12], [15, 13, 9, 11], [12, 14, 10, 8], [14, 15, 11, 10],
        [0, 1, 9, 8], [1, 3, 11, 9], [2, 0, 8, 10], [3, 2, 10, 11],
        [12, 13, 5, 4], [13, 15, 7, 5], [14, 12, 4, 6], [15, 14, 6, 7]]

    const faces = [map(x -> Point3f0(inputpoints[x]), p .+ 1) for p in inputfaces]
    const donutfaces = [map(x -> Point3f0(donutpoints[x]), p .+ 1) for p in donutfaceindices]

    # cube, rounds toward a shpere
    scene = drawfaces(faces, :black)
    display(scene)
    setscene(scene)
    sleep(1)
    catmullclark(faces, 3, CatmullClark.displaycallback)

    # torus
    scene2 = drawfaces(donutfaces, :black)
    display(scene2)
    setscene(scene2)
    sleep(1)
    catmullclark(donutfaces, 3, CatmullClark.displaycallback)

    # if a face missing in cube, we get a cuplike shape, flat at missing face.
    sleep(3)
    scene3 = drawfaces(faces[2:end], :black)
    display(scene3)
    setscene(scene3)
    sleep(2)
    catmullclark(faces[2:end], 3, CatmullClark.displaycallback)


    println("Press Enter to continue", readline())




## Functions Reference

```@autodocs
Modules = [CatmullClark]
Public = true
Private = true
```

