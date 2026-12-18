

"""
    TRANSFORMS

Vector of transform functions applied to the raw timeseries for display.
Index `t` corresponds to entry `t` in [`PLOT_FUNCS`](@ref) and [`NAMES`](@ref):

| t | Transform | Plot function | Display name |
|---|-----------|---------------|--------------|
| 1 | `identity` | `plot!` | original data |
| 2 | `denseg_ts` | `plot!` | denseg |
| 3 | `denseg_energy_spectrum` | `spectrumplot!` | denseg_energy_spectrum |
| 4 | `energy_spectrum` | `spectrumplot!` | original_energy_spectrum |
"""
const TRANSFORMS =
[identity,
denseg_ts,
denseg_energy_spectrum,
energy_spectrum]

"""
    PLOT_FUNCS

Plotting functions paired 1-to-1 with [`TRANSFORMS`](@ref): `plot!` for
timeseries views, `spectrumplot!` for spectrum views.
"""
const PLOT_FUNCS =
[plot!,
plot!,
spectrumplot!,
spectrumplot!]

"""
    NAMES

Human-readable labels for each transform view, used as the axis title.
Paired 1-to-1 with [`TRANSFORMS`](@ref) and [`PLOT_FUNCS`](@ref).
"""
const NAMES =
["original data",
"denseg",
"denseg_energy_spectrum",
"original_energy_spectrum"]

"""
    ALL_CATG

Sentinel string for the "show all categories" option in the class filter menu.
"""
const ALL_CATG = "-All-"

"""
    eemp_inspect(ds::DatasetSettings, sort_by::String)

Interactive HDF5 dataset inspector. Opens the dataset described by `ds`,
displays a Makie figure with the timeseries at the current index, and lets
the user:

* browse datasets with `←` / `→` (wraps around),
* switch transform view with `↑` / `↓` (cycles through [`TRANSFORMS`](@ref)),
* filter by timeseries class via a dropdown menu,
* for registration data: filter timeseries by (part of) the time via a
  search text box — only datasets whose `time` contains the entered text
  are shown,
* edit the `class_ts` / `class_volt` of the current dataset via text boxes,
* save only the currently displayed plot axis as a PNG file via the
  **Export do PNG** button — the current view is re-plotted into a fresh
  figure on a hidden screen (so the live window is not disturbed) and the
  file is written next to the dataset file,
* quit with `q`.

The function **blocks** until the figure window is closed, then writes any
modified `class_ts` / `class_volt` columns back to the HDF5 file.

# Args
* `ds::DatasetSettings` — bundles path, data type, etape, analysis folder, and channel.
* `sort_by::String` — column name for initial sort (e.g. `"max_volt"` sorts descending;
  any other value keeps the original row order).

# Keyboard shortcuts
| Key | Action |
|-----|--------|
| `←` / `→` | previous / next dataset |
| `↑` / `↓` | next / previous transform |
| `q` | print save flags and quit |
"""
function eemp_inspect(ds::DatasetSettings, sort_by::String)

    path_to_hdf = get_dataset_path_hdf(ds)
    idr = get_idr(ds)

    h5open(path_to_hdf, "r+") do h5f

        pulse_metadata = h5_to_df(h5f, "", "pulse_metadata")

        if sort_by == "max_volt"
            sort_perm = sortperm(pulse_metadata, EEMIP_base.DataFrames.order(sort_by, rev=true))
        else
            sort_perm = collect(1:1:size(pulse_metadata)[1])
        end

        # -- permutation is observable so menu-filter changes propagate to all lifts
        perm = sort_perm

        # -- list of classes observable
        list_of_options = Observable(unique(pulse_metadata[!, :class_ts]))

        # -- data observable
        idx = Observable(1)

        # -- transform observable
        tidx = Observable(1)                       # transform index
        nT = length(TRANSFORMS)

        # -- save variables
        save_TS_class = false
        save_V_class = false

        # -- loading vector from data
        cache = LRU{String, UnivariateTimeseries{Float64}}(maxsize = LRU_CACHE_SIZE)
        current_ts = lift(idx) do i
            name = pulse_metadata[perm[i], :name]
            get!(cache, name) do
                read_timeseries(h5f, h5_joinpath("data", name))
            end
        end

        # -- Figure
        fig = Figure(size = (900, 600))
        set_theme!(theme_light())

        # -- header: file + dataset index + name
        Label(fig[1, 2],
        lift(idx) do i
            string(idr, " | [", i, "/", length(perm), "] | ",
             pulse_metadata[perm[i], timeseries_name_key(ds.data_type)])
        end;
        fontsize = 16, tellwidth = false)
        Label(fig[2, 2],
        lift(idx) do i
            string("Typ TS: ",
             pulse_metadata[perm[i], :class_ts], " | ", "Typ V: ", pulse_metadata[perm[i], :class_volt]," | ", "Max V: ", pulse_metadata[perm[i], :max_volt], " [V]")
        end;
        fontsize = 16, tellwidth = false)

        # -- axis
        ax = Axis(fig[3, 1:3];
        title = lift(idx, tidx) do i, t
            NAMES[t]
        end)

        # -- transform data
        transformed_data = map(eachindex(TRANSFORMS)) do t
            map(TRANSFORMS[t], current_ts)
        end

        function rebuild!(t::Int)
            foreach(p -> delete!(ax, p), plots(ax)[:])
            PLOT_FUNCS[t](ax, transformed_data[t])
        end

        on(tidx) do t
            rebuild!(t)
        end

        on(idx) do _
            ylims!(ax; low=nothing, high=nothing)
        end

        notify(tidx)

        # -- Keyboard handling
        on(events(fig).keyboardbutton) do event
            if event.action in (Keyboard.press, Keyboard.repeat)
                update = 0
                n = length(perm)
                if event.key == Keyboard.left
                    update = (idx[] - 2) % n + 1        # wrap left
                    idx[] = update <= 0 ? n : update
                elseif event.key == Keyboard.right
                    idx[] = (idx[]) % n + 1            # wrap right
                elseif event.key == Keyboard.up
                    tidx[] = tidx[] % nT + 1
                elseif event.key == Keyboard.down
                    update = (tidx[] - 2) % nT + 1
                    tidx[] = update <= 0 ? nT : update
                elseif event.key == Keyboard.q
                    println(save_TS_class)
                    println(save_V_class)
                    println("Quit")
                end
            end
            return Consume(false)
        end

        # -- combined filtering: class dropdown + time search (registration only)
        class_sel = Ref{Union{Nothing,String}}(nothing)
        time_query = Ref("")
        function apply_filters!()
            p = sort_perm
            if !isnothing(class_sel[]) && class_sel[] != ALL_CATG
                mask = pulse_metadata[!, :class_ts] .== class_sel[]
                p = p[mask[p]]
            end
            if !isempty(time_query[])
                mask = occursin.(time_query[], string.(pulse_metadata[!, :time]))
                p = p[mask[p]]
            end
            perm = p
            idx[] = 1
            notify(idx)   # force re-evaluation even if idx was already 1
        end

        # -- class types
        menu1 = Menu(fig[4, 1], options=lift(list_of_options) do s
            [s; ALL_CATG]
        end; default = ALL_CATG)

        on(menu1.selection) do selection
            class_sel[] = selection
            apply_filters!()
        end

        # -- time search (registration only): keep only datasets whose time contains the query
        if ds.data_type isa Registration
            tb_search = Textbox(fig[4, 2], placeholder = "Zadej čas!", tellwidth = false)
            on(tb_search.stored_string) do s
                time_query[] = s
                apply_filters!()
            end
        end

        # -- export only the plot axis as PNG (both data types): re-plot the currently
        # viewed transform into a fresh figure shown on its own hidden pooled screen.
        # (Saving a non-displayed figure through the singleton screen would tear down
        # this live window; `save` on the Axis itself is not supported.)
        btn_save = Button(fig[4, 3], label = "Export do PNG")
        on(btn_save.clicks) do _
            raw = string(idr, "_", pulse_metadata[perm[idx[]], :name], "_", NAMES[tidx[]])
            fname = replace(raw, r"[^A-Za-z0-9_.-]" => "_") * ".png"
            fpath = joinpath(dirname(path), fname)

            fig_png = Figure()
            ax_png = Axis(fig_png[1, 1]; title = string(pulse_metadata[perm[idx[]], :name], "_", NAMES[tidx[]]))
            PLOT_FUNCS[tidx[]](ax_png, transformed_data[tidx[]])
            screen_png = GLMakie.Screen(; visible = false)
            display(screen_png, fig_png)
            save(fpath, fig_png)
            close(screen_png)
            @info "Obrázek uložen: $fpath"
        end

        # -- Label
        Label(fig[5, 1],
        "←/→: change dataset, ↑/↓: transform";
        fontsize = 14, tellwidth = false)

        # -- change classes
        tb1 = Textbox(fig[5, 2], placeholder = "Change TS. class", tellwidth = false)

        on(tb1.stored_string) do s
            pulse_metadata[perm[idx[]], :class_ts] = s
            save_TS_class = true
            list_of_options[] = unique(pulse_metadata[!, :class_ts])
            notify(idx)
        end

        tb2 = Textbox(fig[5, 3], placeholder = "Change Volt. class", tellwidth = false)

        on(tb2.stored_string) do s
            pulse_metadata[perm[idx[]], :class_volt] = s
            save_V_class = true
            notify(idx)
        end

        DataInspector(;range = 5)

        colsize!(fig.layout, 1, Relative(1/3))
        colsize!(fig.layout, 2, Relative(1/3))
        colsize!(fig.layout, 3, Relative(1/3))

        block_until_screen_stops(display(fig))

        df_to_h5!(h5f, pulse_metadata,  "", "pulse_metadata", save_TS_class, save_V_class)
    end
end
