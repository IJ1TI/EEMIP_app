"""
    block_until_screen_stops(screen::GLMakie.Screen{GLMakie.GLFW.Window})

Blocks execution until the given Makie `screen` window is closed by the user,
polling every 100 ms. Prints `"closed"` when the window closes.
"""
function block_until_screen_stops(screen::GLMakie.Screen{GLMakie.GLFW.Window})
    while isopen(screen)
        sleep(0.1)
    end
    println("closed")
end

"""
    timeseries_name_key(::Calibration)

Returns the metadata column used as the timeseries display name for
calibration data: `:name`.
"""
function timeseries_name_key(::Calibration)
    return :name
end

"""
    timeseries_name_key(::Registration)

Returns the metadata column used as the timeseries display name for
registration data: `:time`.
"""
function timeseries_name_key(::Registration)
    return :time
end
