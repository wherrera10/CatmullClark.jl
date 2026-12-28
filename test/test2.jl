@testset "test 2" begin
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

    # Updated to use Point3f
    donutfaces = [map(x -> Point3f(donutpoints[x + 1]...), p) for p in donutfaceindices]

    # Create a scene and display the faces
    scene2 = drawfaces(donutfaces, :black)
    setscene(scene2)
    @test getscene() === scene2
    sleep(1)

    # Perform a single subdivision step with the display callback
    subdivided = catmullclark(donutfaces, 1, CatmullClark.displaycallback)
    @test length(subdivided) == 64

    face = donutfaces[2]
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
