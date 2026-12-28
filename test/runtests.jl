using Test, CatmullClark, GLMakie, GeometryBasics, KernelAbstractions

struct FailingBackend <: KernelAbstractions.Backend end

function KernelAbstractions.allocate(::FailingBackend, ::Type{T}, dims::Tuple) where T
    error("simulated GPU failure")
end

function donutfaces()
    points = [
        [-2.0, -0.5, -2.0], [-2.0, -0.5, 2.0], [2.0, -0.5, -2.0], [2.0, -0.5, 2.0],
        [-1.0, -0.5, -1.0], [-1.0, -0.5, 1.0], [1.0, -0.5, -1.0], [1.0, -0.5, 1.0],
        [-2.0, 0.5, -2.0], [-2.0, 0.5, 2.0], [2.0,  0.5, -2.0], [2.0, 0.5, 2.0],
        [-1.0, 0.5, -1.0], [-1.0, 0.5, 1.0], [1.0, 0.5, -1.0], [1.0, 0.5, 1.0]]
    faces = [
        [4, 5, 1, 0], [3, 1, 5, 7], [0, 2, 6, 4], [2, 3, 7, 6],
        [8,  9, 13, 12], [15, 13, 9, 11], [12, 14, 10, 8], [14, 15, 11, 10],
        [0, 1, 9, 8], [1, 3, 11, 9], [2, 0, 8, 10], [3, 2, 10, 11],
        [12, 13, 5, 4], [13, 15, 7, 5], [14, 12, 4, 6], [15, 14, 6, 7]]
    return [map(x -> Point3f(points[x + 1]...), face) for face in faces]
end

@testset "subdivision                     " begin
    inputpoints = [
        [-1.0, -1.0, -1.0],
        [-1.0, -1.0, 1.0],
        [-1.0, 1.0, -1.0],
        [-1.0, 1.0, 1.0],
        [1.0, -1.0, -1.0],
        [1.0, -1.0, 1.0],
        [1.0, 1.0, -1.0],
        [1.0, 1.0, 1.0]]

    inputfaces = [
        [0, 4, 5, 1],
        [4, 6, 7, 5],
        [6, 2, 3, 7],
        [2, 0, 1, 3],
        [1, 5, 7, 3],
        [0, 2, 6, 4]]

    faces = [map(x -> Point3f(inputpoints[x]...), p .+ 1) for p in inputfaces]

    @test faces[3][4] == Point3f(1.0, 1.0, 1.0)

    dfaces = donutfaces()
    @test dfaces[1][1] == Point3f(-1.0, -0.5, -1.0)

    ## test cube
    corner = Point3f(1, 1, 1)
    first_step = catmullclarkstep(faces)
    @test length(first_step) == 24
    @test all(face -> length(face) == 4, first_step)
    moved_corner = Point3f(5 / 9, 5 / 9, 5 / 9)
    corner_faces = filter(face -> moved_corner in face, first_step)
    @test length(corner_faces) == 3
    corner_edges = [point for face in corner_faces for point in (face[1], face[3])]
    @test length(unique(corner_edges)) == 3
    @test all(point -> count(==(point), corner_edges) == 2, corner_edges)
    @test Set(corner_edges) == Set([Point3f(3 / 4, 3 / 4, 0),
                                    Point3f(3 / 4, 0, 3 / 4),
                                    Point3f(0, 3 / 4, 3 / 4)])
    @test count(face -> corner in face, faces) == 3
    @test count(face -> Point3f(3 / 4, 3 / 4, 0) in face, first_step) == 4
    @test first_step[1][1] == Point3f(-3 / 4, -3 / 4, 0)
    @test first_step[1][3] == Point3f(0, -3 / 4, -3 / 4)

    first_step_hole = catmullclarkstep(faces[2:end])
    @test faces[4][2] == Point3f(-1, -1, -1)
    hole_corner = first_step_hole[10][2]
    hole_corner_faces = filter(face -> hole_corner in face, first_step_hole)
    @test length(hole_corner_faces) == 2
    hole_corner_edges = [point for face in hole_corner_faces for point in (face[1], face[3])]
    @test length(unique(hole_corner_edges)) == 3
    @test Set(hole_corner_edges) == Set([Point3f(-1, -2 / 3, 0),
                                         Point3f(0, -2 / 3, -1),
                                         Point3f(-3 / 4, 0, -3 / 4)])

    newfaces_cube = catmullclark(faces, 2)

    @test length(newfaces_cube) == 96
    @test newfaces_cube[1][2][1] ≈ -0.6432292
    @test newfaces_cube[1][2][3] ≈ 0.0

    ## test torus
    newfaces_torus = catmullclark(dfaces, 1)
    @test length(newfaces_torus) == 64
    @test newfaces_torus[2][3][1] == -1.125
    @test newfaces_torus[2][3][2] == -0.5
    @test newfaces_torus[2][3][3] == 1.125

    ## test cube with hole
    newfaces_hole = catmullclark(faces[2:end], 2)
    @test length(newfaces_hole) == 80
    @test newfaces_hole[1][2][1] ≈ 0.86033946
    @test newfaces_hole[1][2][2] ≈ -0.41358027
    @test newfaces_hole[1][2][3] == 0.0

    @test isempty(catmullclarkstep(typeof(faces)()))
    @test catmullclark(faces, 0) === faces
end

@testset "threaded subdivision            " begin
    grid = [[Point3f(x, y, 0), Point3f(x + 1, y, 0),
             Point3f(x + 1, y + 1, 0), Point3f(x, y + 1, 0)]
            for y in 0:31 for x in 0:31]
    original = deepcopy(grid)
    result = catmullclarkstep(grid)
    @test grid == original
    @test length(result) == 4 * length(grid)
    @test result == catmullclarkstep(grid)
    @test result[1] == [Point3f(1 / 6, 0.5, 0), Point3f(0.5, 0.5, 0),
                        Point3f(0.5, 1 / 6, 0), Point3f(0.5, 0.5, 0)]
    @test count(face -> Point3f(1, 0.5, 0) in face, result) == 4
    @test count(face -> Point3f(1, 1, 0) in face, result) == 4
    @test all(face -> length(face) == 4, result)
end

@testset "visualization and boundary edges" begin
    dfaces = donutfaces()

    # Create a scene and display the faces
    scene2 = drawfaces(dfaces, :black)
    setscene(scene2)
    @test getscene() === scene2
    @test scene2.parent === nothing
    @test scene2.camera_controls isa GLMakie.Makie.Camera3D
    @test length(scene2.plots) == 1
    @test scene2.plots[1] isa GLMakie.LineSegments
    sleep(1)

    # Perform a single subdivision step with the display callback
    subdivided = catmullclark(dfaces, 1, CatmullClark.displaycallback)
    @test length(subdivided) == 64
    @test length(scene2.plots) == 2
    @test scene2.plots[2] isa GLMakie.LineSegments
    @test length(CatmullClark.wireframe(subdivided)) == 2 * sum(length, subdivided)
    @test scene2.plots[1][1][] == CatmullClark.wireframe(dfaces)
    @test scene2.plots[2][1][] == CatmullClark.wireframe(subdivided)

    face = dfaces[2]
    @test face[1] == Point3f(2, -0.5, 2)
    @test face[2] == Point3f(-2, -0.5, 2)

    # The shared edge uses both face centers; in an isolated face it uses only one.
    shared_edge_point = Point3f(0, -3 / 8, 15 / 8)
    @test count(quad -> shared_edge_point in quad, subdivided) == 4
    isolated = catmullclarkstep([face])
    boundary_edge_point = Point3f(0, -0.5, 11 / 6)
    @test isolated[1][3] == boundary_edge_point
    @test isolated[2][1] == boundary_edge_point
    @test count(quad -> boundary_edge_point in quad, isolated) == 2
    @test count(quad -> Point3f(0, -0.5, 1.5) in quad, isolated) == 4
end

@testset "wireframe edges                 " begin
    a, b, c, d = [Point3f(p...) for p in
        ((0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0))]
    @test CatmullClark.wireframe([[a, b, c], [a, c, d]]) ==
        [a, b, b, c, c, a, a, c, c, d, d, a]
    @test isempty(CatmullClark.wireframe(Vector{Point3f}[]))

    scene = drawfaces([[a, b, c], [a, c, d]], :black)
    @test scene.plots[1] isa GLMakie.LineSegments
    @test scene.plots[1][1][] == CatmullClark.wireframe([[a, b, c], [a, c, d]])
    @test length(scene.plots) == 1

    fig = Figure()
    ax = Axis3(fig[1, 1])
    plot = drawfaces!([[a, b, c]], :black)
    @test plot in ax.scene.plots
    @test plot isa GLMakie.LineSegments
    @test plot[1][] == CatmullClark.wireframe([[a, b, c]])
end

@testset "mesh validation                 " begin
    a, b, c, d, e = [Point3f(p...) for p in
        ((0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 1))]
    face = [a, b, c]

    @test isempty(catmullclarkstep(Vector{Point3f}[]; backend = CPU()))
    @test length(catmullclarkstep([face]; backend = CPU())) == 3
    @test_throws r"face 1.*at least three" catmullclarkstep([Point3f[]]; backend = CPU())
    @test_throws r"face 1.*at least three" catmullclarkstep([[a, b]]; backend = CPU())
    @test_throws r"face 2.*repeats vertex" catmullclarkstep([face, [a, b, c, a]]; backend = CPU())
    @test_throws r"face 1.*repeats vertex" catmullclarkstep([[a, b, a]]; backend = CPU())
    @test_throws r"face 1.*non-finite" catmullclarkstep([[a, b, Point3f(NaN, 0, 0)]]; backend = CPU())
    @test_throws r"face 1.*at least three" CatmullClark.wireframe([Point3f[]])
    @test_throws r"face 1.*repeats vertex" CatmullClark.wireframe([[a, b, a]])

    manifold = [face, [b, a, d]]
    @test length(catmullclarkstep(manifold; backend = CPU())) == 6
    nonmanifold = [face, [b, a, d], [a, b, e]]
    @test_throws r"edge.*more than two faces" catmullclarkstep(nonmanifold; backend = CPU())
    @test_throws r"edge.*more than two faces" CatmullClark.Mesh(FailingBackend(), nonmanifold)
end

@testset "backend fallback                " begin
    a, b, c = Point3f(0, 0, 0), Point3f(1, 0, 0), Point3f(0, 1, 0)
    faces = [[a, b, c]]
    mesh = CatmullClark.Mesh(CPU(), faces)

    @test_throws r"face 1.*at least three" CatmullClark.startmesh(FailingBackend(), [Point3f[]])
    @test_logs (:warn, r"GPU failed") begin
        @test CatmullClark.startmesh(FailingBackend(), faces).corners == mesh.corners
    end
    @test_throws r"ordinary failure" CatmullClark.withfallback(mesh) do _
        error("ordinary failure")
    end
    @test_throws ArgumentError CatmullClark.withfallback(mesh) do _
        throw(ArgumentError("invalid operation"))
    end
    @test_throws InterruptException CatmullClark.withfallback(mesh) do _
        throw(InterruptException())
    end
    @test_throws r"simulated GPU failure" CatmullClark.backendcall(CPU(), () -> error("simulated GPU failure"))

    calls = Ref(0)
    @test_logs (:warn, r"GPU failed") begin
        @test CatmullClark.withfallback(mesh) do _
            calls[] += 1
            if calls[] == 1
                CatmullClark.backendcall(FailingBackend(), () -> error("simulated GPU failure"))
            end
            :retried
        end == :retried
    end
    @test calls[] == 2
    @test_logs begin
        @test_throws r"ordinary failure" CatmullClark.withfallback(mesh) do _
            error("ordinary failure")
        end
    end
end

@testset "display callback scene          " begin
    previous = getscene()
    previous_config = CatmullClark.iterconfig[]
    try
        scene = Scene()
        setscene(scene)
        faces = [[Point3f(0, 0, 0), Point3f(1, 0, 0), Point3f(0, 1, 0)]]
        @test isempty(scene.plots)
        plot = displaycallback(faces)
        @test length(scene.plots) == 1
        @test plot in scene.plots
        @test getscene() === scene
        @test CatmullClark.iterconfig[][1] == previous_config[1] + 1
    finally
        CatmullClark.iterconfig[] = previous_config
        @test getscene() === previous
    end
end
