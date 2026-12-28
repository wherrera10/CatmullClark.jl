using Documenter, CatmullClark

makedocs(sitename = "CatmullClark Module Documentation", format = Documenter.HTML(prettyurls = false))

deploydocs(
    repo = "github.com/wherrera10/CatmullClark.jl.git",
    devbranch = "master",
)
