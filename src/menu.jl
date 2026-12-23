const TOG_MEAS_TYPE = ["registrace", "kalibrace"]
const TOG_FILE_DIR = ["Soubor", "Etapa"]

const sort_options = Dict("kalibrace"=>["name", "max_volt"], "registrace"=>["name", "max_volt"])

"""
    CLASS_ALG_NAMES

String names of all available classification algorithms, used as options in
the classification-algorithm dropdown menu.
"""
const CLASS_ALG_PAIRS = Dict(
    "FreqInterval" => FreqInterval(),
)

"""
    eemp_menu(path::String)

Launches the interactive EEMP `dataset` browser GUI rooted at `path`.

The window provides:
* a toggle to switch between calibration (`"kalibrace"`) and registration
  (`"registrace"`) data,
* dropdown menus to select etape (stage), analysis folder, channel (CH1/CH2),
  and sort order,
* an **Inspekce dat** button that opens [`eemp_inspect`](@ref) for the
  selected dataset,
* a **Klasifikace dat** button that runs [`eemp_classify`](@ref) with the
  selected algorithm on the selected dataset (registration only).

The function blocks until the menu window is closed while no graph window is
open. If the menu window is closed while an inspection graph is open, the
menu figure is reopened once the graph figure is terminated by the user.
"""
function eemp_menu(path::String)

    cond = Base.Condition()
    graph_win_open = Ref(false)
    reopen_menu = Ref(false)
    quit = Ref(false)

    menu_fig = Figure(size = (900, 600))
    
    # -- TOGGLE DATA TYPE 
    data_type = Observable{String}[TOG_MEAS_TYPE[1]]
    toggle_data_type = Toggle(menu_fig[1, 2], active = false)
    Label(menu_fig[1, 1], TOG_MEAS_TYPE[1])
    Label(menu_fig[1, 3], TOG_MEAS_TYPE[2])
    
    update_data_type(bl::Bool) = bl ? TOG_MEAS_TYPE[2] : TOG_MEAS_TYPE[1]
    data_type = lift(update_data_type, toggle_data_type.active)
    
    # -- DatasetSettings  
    ds = DatasetSettings(path, data_type[], "", "", "", nothing)

    # -- CHOICE OF DATA
    menu1 = Menu(menu_fig[2, 1], options=["..."])
    menu2 = Menu(menu_fig[2, 2:3], options=["..."])

    # -- ORDER MENU
    menu4 = Menu(menu_fig[3, 2], options=sort_options[data_type[]])

    on(data_type, priority = 1) do type
        buff_path = joinpath(path, type)
        folders = isdir(buff_path) ? filter(x -> isdir(joinpath(buff_path, x)), readdir(buff_path)) : String[]
        menu1.options = isempty(folders) ? ["??"] : folders
        isempty(folders) && @warn "Directory `$buff_path` does not exist or does not have any etape folders!"

        menu4.options = sort_options[type]
        ds.data_type = parse(MeasType, type)

        notify(menu1.selection)
    end

    on(menu1.selection) do selection
        if isnothing(selection) || selection == "??"
            ds.etape = "??"
            menu2.options = ["??"]
        else
            ds.etape = selection
            buff_path = get_etape_path(ds)
            files = isdir(buff_path) ? filter(x -> endswith(x, ".h5d"), readdir(buff_path)) : String[]
            menu2.options = isempty(files) ? ["??"] : replace.(files, ".h5d" => "")
            isempty(files) && @warn "Directory `$buff_path` does not exist or does not have any .h5d file"
        end
        notify(menu2.selection)
    end

    on(menu2.selection) do selection
        if isnothing(selection) || selection == "??"
            ds.anal = "??"
            ds.mp_idr = "??"
        else
            update_by_hdf_filename!(ds, selection)
        end 
    end 

    # TS Type choice

    # -- INSPECT DATA

    btn_inspect = Button(menu_fig[3, 1], label="Inspekce dat")

    on(btn_inspect.clicks) do _
        sort_by = menu4.selection[]
        if isnothing(sort_by) || any(occursin.("??", [ds.etape, ds.anal, ds.mp_idr]))
            return
        end

        graph_win_open[] = true
        eemp_inspect(ds, sort_by)
        graph_win_open[] = false
        # graph figure was terminated by the user: ask the main loop to reopen the menu
        reopen_menu[] = true
        lock(cond) do
            notify(cond)
        end
        sleep(0.2)

    end

    on(events(menu_fig).window_open) do isopen
        if !isopen && !graph_win_open[]
            quit[] = true
            lock(cond) do
                notify(cond)
            end
        end
    end


    ## -- WORKING WITH DATA 

    toggle_work_on_etape = Toggle(menu_fig[4, 2], active = false)
    Label(menu_fig[4, 1], TOG_FILE_DIR[1])
    Label(menu_fig[4, 3], TOG_FILE_DIR[2])
    
    # -- CLASSIFY 

    menu5 = Menu(menu_fig[5, 2], options=collect(keys(CLASS_ALG_PAIRS)))

    btn_class = Button(menu_fig[5, 1], label="Klasifikace dat")

    on(btn_class.clicks) do _

        alg_type_str = menu5.selection[]

        if ds.data_type == Calibration() || isnothing(alg_type_str)
            return
        end

        buff = btn_class.buttoncolor[]
        btn_class.buttoncolor[] = btn_class.labelcolor_active[]
        if !toggle_work_on_etape.active[] && !(any(occursin.("??", [ds.etape, ds.anal, ds.mp_idr])))
            classify(ds, CLASS_ALG_PAIRS[alg_type_str])
        elseif toggle_work_on_etape.active[] && ds.etape != "??"
            @info "Working on whole etape"
            for file in get_etape_content(ds)
                update_by_hdf_filename!(ds, file)   
                classify(ds, FreqInterval())
            end 
        end 
        btn_class.buttoncolor[] = buff
    end

    # -- XLSX export 
    btn_XLSX = Button(menu_fig[5, 3], label="Export do XLSX")

    on(btn_XLSX.clicks) do _

        buff = btn_XLSX.buttoncolor[]
        btn_XLSX.buttoncolor[] = btn_XLSX.labelcolor_active[]
        
        if !toggle_work_on_etape.active[] && !(any(occursin.("??", [ds.etape, ds.anal, ds.mp_idr])))
            export_to_xlsx(ds, get_xlsx_path(ds))
        elseif toggle_work_on_etape.active[] && ds.etape != "??"
            @info "Working on whole etape!"
            for file in get_etape_content(ds)
                update_by_hdf_filename!(ds, file)   
                export_to_xlsx(ds, get_xlsx_path(ds))
            end 
        end 
        @info "XLSX exported"
        btn_XLSX.buttoncolor[] = buff
    end

    notify(data_type)

    colsize!(menu_fig.layout, 1, Relative(1/3))
    colsize!(menu_fig.layout, 2, Relative(1/3))
    colsize!(menu_fig.layout, 3, Relative(1/3))

    display(menu_fig)

    while true
        lock(cond) do
            while !quit[] && !reopen_menu[]
                wait(cond)
            end
        end
        quit[] && break
        reopen_menu[] = false
        # graph figure is gone: bring the menu figure (back)
        display(menu_fig)
    end

end

