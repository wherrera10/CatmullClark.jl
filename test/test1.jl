@testset "test 1" begin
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

    donutpoints = [
        [-2.0, -0.5, -2.0], [-2.0, -0.5, 2.0], [2.0, -0.5, -2.0], [2.0, -0.5, 2.0],
        [-1.0, -0.5, -1.0], [-1.0, -0.5, 1.0], [1.0, -0.5, -1.0], [1.0, -0.5, 1.0],
        [-2.0, 0.5, -2.0], [-2.0, 0.5, 2.0], [2.0,  0.5, -2.0], [2.0, 0.5, 2.0],
        [-1.0, 0.5, -1.0], [-1.0, 0.5, 1.0], [1.0, 0.5, -1.0], [1.0, 0.5, 1.0]]

    donutfaceindices = [
        [4, 5, 1, 0], [3, 1, 5, 7], [0, 2, 6, 4], [2, 3, 7, 6],
        [8,  9, 13, 12], [15, 13, 9, 11], [12, 14, 10, 8], [14, 15, 11, 10],
        [0, 1, 9, 8], [1, 3, 11, 9], [2, 0, 8, 10], [3, 2, 10, 11],
        [12, 13, 5, 4], [13, 15, 7, 5], [14, 12, 4, 6], [15, 14, 6, 7]]

    dfaces = [map(x -> Point3f(donutpoints[x + 1]...), p) for p in donutfaceindices]

    @test dfaces[1][1] == Point3f(-1.0, -0.5, -1.0)

    ## test cube
    corner = Point3f(1, 1, 1)
    corner_edges = CatmullClark.edgesforpoint(corner, faces)
    @test length(corner_edges) == 3
    @test length(unique(corner_edges)) == 3
    @test length(CatmullClark.edgesforface(faces[1])) == 4
    @test CatmullClark.Edge(faces[1][end], faces[1][1]) in CatmullClark.edgesforface(faces[1])
    @test length(CatmullClark.edgesforpoint(Point3f(-1, -1, -1), faces[2:end])) == 3

    first_step = catmullclarkstep(faces)
    @test length(first_step) == 24
    @test count(face -> Point3f(5 / 9, 5 / 9, 5 / 9) in face, first_step) == 3
    @test count(face -> Point3f(3 / 4, 3 / 4, 0) in face, first_step) == 4

    newfaces_cube = catmullclark(faces, 2)

    @test length(newfaces_cube) == 96
    @test newfaces_cube[1][2][1] ≈ -0.6432292
    @test newfaces_cube[1][2][3] ≈ 0.0

    ## test torus
    newfaces_torus = catmullclark(dfaces, 1)
    @test length(newfaces_torus) == 64
    @test newfaces_torus[2][3][1] == -1.125
    @test newfaces_torus[2][3][3] == 0.0

    ## test cube with hole
    newfaces_hole = catmullclark(faces[2:end], 2)
    @test length(newfaces_hole) == 80
    @test newfaces_hole[1][2][1] ≈ 0.86033946
    @test newfaces_hole[1][2][2] ≈ -0.41358027
    @test newfaces_hole[1][2][3] == 0.0
end
