# Build the relocatable EEMIP_app application with PackageCompiler.
#
# Usage (from the package root):
#   julia --project=deployment deployment/build_app.jl
#
# Produces `deployment/app/` — a self-contained, relocatable app folder that
# can be moved anywhere on the machine (or to another machine with a
# compatible CPU/OS) and run without Julia installed:
#
#   deployment/app/bin/EEMIP_app /path/to/dataset
#
# (same call as `EEMIP_app.main([path])` in dev/test.jl)
#
# See https://julialang.github.io/PackageCompiler.jl/dev/apps.html
using PackageCompiler

const PKG_DIR = normpath(joinpath(@__DIR__, ".."))  # .../EEMIP_app
const APP_DIR = joinpath(@__DIR__, "app")            # .../deployment/app

create_app(PKG_DIR, APP_DIR;
    # bin/EEMIP_app <path> -> EEMIP_app.julia_main() -> main(ARGS), i.e. the same
    # call as `EEMIP_app.main([path])` in dev/test.jl. The value is the bare
    # function name inside the package module (PackageCompiler qualifies it
    # with the package name itself); the C wrapper calls it with no arguments,
    # so it must be the zero-arg `julia_main`
    executables = ["eemip_app" => "julia_main"],
    # bundle artifacts that are downloaded lazily so the app works offline
    include_lazy_artifacts = true,
    # full (non-incremental) sysimage; "generic" x86-64 target keeps the app
    # relocatable across machines (and keeps the build memory footprint low)
    incremental = false,
    cpu_target = "generic",
    # only bundle stdlibs the project actually uses -> smaller sysimage and
    # lower peak memory during compilation
    filter_stdlibs = true,
    force = true,
)

println("App built at: ", APP_DIR)
println("Run with:     ", joinpath(APP_DIR, "bin", "eemip_app"), " <path-to-dataset>")
