# CatmullClark.jl

[![Documentation Status](https://img.shields.io/badge/docs-latest-blue.svg)](https://wherrera10.github.io/CatmullClark.jl/)
[![Build Status](https://github.com/wherrera10/CatmullClark.jl/workflows/CI/badge.svg)](https://github.com/wherrera10/CatmullClark.jl/actions)

![Subdivided donut mesh](docs/src/donut.png)

CatmullClark.jl smooths 3D polygon meshes using Catmull-Clark subdivision. It uses
KernelAbstractions for computation and GLMakie for optional visualization.

## Installation

```julia
using Pkg
Pkg.add(url="https://github.com/wherrera10/CatmullClark.jl")
```

The package requires Julia 1.10 or newer. It installs `GeometryBasics`, `GLMakie`,
and `KernelAbstractions`. A GPU package is optional. The module will fall back to
(multithreaded if available) CPU computation if a supported GPU core is not available.

## Meshes and subdivision

`Point3f` is exported and represents a 3D point with `Float32` coordinates. A face is
a `Vector{Point3f}` whose vertices are listed in order, with the last vertex connected back
to the first. The input and output are `Vector{Vector{Point3f}}`. Each face must have
at least three distinct, finite vertices, and an edge may belong to at most two faces.
Invalid input raises an `ArgumentError` when subdividing.

```julia
catmullclarkstep(faces; backend = bestbackend())
catmullclark(faces, iters, callback = nothing; backend = bestbackend())
```

`catmullclarkstep` performs one iteration. `catmullclark` performs `iters` iterations
and returns the final faces. If a callback is provided, it receives the faces after
each iteration, with the return value ignored. Zero or negative iterations return the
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
Julia with `julia --threads=auto`. Run `Threads.nthreads()` to report the number of Julia
threads available to the package.

## Visualization

```julia
drawfaces(faces, color)   # Creates a standalone Makie 3D scene
drawfaces!(faces, color)  # Plots into Makie's current scene
setscene(scene)           # Selects the scene for displaycallback
getscene()                # Returns the scene 
for displaycallback
displaycallback(faces)    # Plots into the selected scene and cycles colors
```

`drawfaces` returns a scene with a 3D camera; use `display(scene)` to display it.
`drawfaces!` uses Makie's current scene, while `displaycallback` uses the scene selected with
`setscene`. The callback does not pause between iterations, so if viewing of each step is desired
the programmed may want to add `sleep(sleepsecs)` to user code within the callback.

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

See [example/demo.jl](example/demo.jl) for more meshes, including a donut and a
cube with a missing face.
