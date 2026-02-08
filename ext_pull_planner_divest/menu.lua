-- M+ Pull Planner: Menu
-- All menu elements with pp_ prefix

local control_panel_helper = require("common/utility/control_panel_helper")
local key_helper = require("common/utility/key_helper")

local M = {}
M.elements = {}

local initialized = false

local function init()
    if initialized then return end
    initialized = true

    -- Core
    M.elements.pp_enable = core.menu.checkbox(true, "pp_enable")
    M.elements.pp_enable_keybind = core.menu.keybind(0, true, "pp_enable_keybind")

    -- Visibility
    M.elements.pp_show_mob_markers = core.menu.checkbox(true, "pp_show_mob_markers")
    M.elements.pp_show_pack_circles = core.menu.checkbox(true, "pp_show_pack_circles")
    M.elements.pp_show_direction_arrow = core.menu.checkbox(true, "pp_show_direction_arrow")
    M.elements.pp_show_hud = core.menu.checkbox(true, "pp_show_hud")
    M.elements.pp_show_next_pull = core.menu.checkbox(true, "pp_show_next_pull")
    M.elements.pp_show_glow = core.menu.checkbox(true, "pp_show_glow")

    -- Controls
    M.elements.pp_next_pull_keybind = core.menu.keybind(0, false, "pp_next_pull_keybind")
    M.elements.pp_prev_pull_keybind = core.menu.keybind(0, false, "pp_prev_pull_keybind")
    M.elements.pp_reset_keybind = core.menu.keybind(0, false, "pp_reset_keybind")

    -- Discovery
    M.elements.pp_discovery_mode = core.menu.checkbox(false, "pp_discovery_mode")
    M.elements.pp_discovery_export = core.menu.keybind(0, false, "pp_discovery_export")

    -- Performance
    M.elements.pp_scan_interval = core.menu.slider_int(200, 2000, 500, "pp_scan_interval")
    M.elements.pp_debug_pull1 = core.menu.checkbox(false, "pp_debug_pull1")

    -- HUD position
    M.elements.pp_hud_x = core.menu.slider_int(0, 3840, 0, "pp_hud_x")
    M.elements.pp_hud_y = core.menu.slider_int(0, 2160, 0, "pp_hud_y")

    -- Arrow
    M.elements.pp_arrow_min_distance = core.menu.slider_int(5, 100, 15, "pp_arrow_min_distance")
end

function M.render_menu()
    init()

    if not M.elements.main_tree then
        M.elements.main_tree = core.menu.tree_node()
    end

    M.elements.main_tree:render("M+ Pull Planner", function()
        M.elements.pp_enable:render("Enabled", "Enable/disable pull planner")
        M.elements.pp_enable_keybind:render("Enable Toggle", "Toggle pull planner on/off")

        -- Visibility tree
        if not M.elements.vis_tree then
            M.elements.vis_tree = core.menu.tree_node()
        end
        M.elements.vis_tree:render("Visibility", function()
            M.elements.pp_show_mob_markers:render("Mob Markers", "Show text markers above mobs in current/next pull")
            M.elements.pp_show_glow:render("Mob Glow", "Highlight mobs with glow effect")
            M.elements.pp_show_pack_circles:render("Pack Circles", "Show 3D circles around packs")
            M.elements.pp_show_direction_arrow:render("Direction Arrow", "Show arrow pointing to current pull")
            M.elements.pp_show_hud:render("HUD Progress", "Show enemy forces progress bar")
            M.elements.pp_show_next_pull:render("Next Pull Preview", "Show next pull markers in yellow")
        end)

        -- Controls tree
        if not M.elements.ctrl_tree then
            M.elements.ctrl_tree = core.menu.tree_node()
        end
        M.elements.ctrl_tree:render("Controls", function()
            M.elements.pp_next_pull_keybind:render("Next Pull", "Jump to next pull")
            M.elements.pp_prev_pull_keybind:render("Previous Pull", "Jump to previous pull")
            M.elements.pp_reset_keybind:render("Reset Route", "Reset all pull progress")
            M.elements.pp_arrow_min_distance:render("Arrow Min Distance", "Only show arrow when further than this (yards)")
        end)

        -- Discovery tree
        if not M.elements.disc_tree then
            M.elements.disc_tree = core.menu.tree_node()
        end
        M.elements.disc_tree:render("Discovery Mode", function()
            M.elements.pp_discovery_mode:render("Enable Discovery", "Scan and log NPC data for route building")
            M.elements.pp_discovery_export:render("Export Data", "Press to export scanned NPC data to file")
        end)

        -- Performance tree
        if not M.elements.perf_tree then
            M.elements.perf_tree = core.menu.tree_node()
        end
        M.elements.perf_tree:render("Performance", function()
            M.elements.pp_scan_interval:render("Scan Interval (ms)", "How often to scan objects (lower = more responsive, higher = less CPU)")
            M.elements.pp_debug_pull1:render("Debug Pull 1 Logs", "Log sample clone refs for pull 1 on dungeon entry")
        end)

        -- HUD tree
        if not M.elements.hud_tree then
            M.elements.hud_tree = core.menu.tree_node()
        end
        M.elements.hud_tree:render("HUD Position", function()
            M.elements.pp_hud_x:render("HUD X (0=auto)", "Horizontal position of the progress bar")
            M.elements.pp_hud_y:render("HUD Y (0=auto)", "Vertical position of the progress bar")
        end)
    end)
end

function M.is_enabled()
    if not initialized then return false end
    local cb_ok, cb_val = pcall(function() return M.elements.pp_enable:get_state() end)
    if not cb_ok or not cb_val then return false end
    local kb_ok, kb_val = pcall(function() return M.elements.pp_enable_keybind:get_toggle_state() end)
    if kb_ok and not kb_val then return false end
    return true
end

function M.get(name)
    if not initialized then return nil end
    return M.elements[name]
end

-- ============================================================================
-- CONTROL PANEL
-- ============================================================================
function M.get_control_panel_elements()
    init()
    local cp = {}

    local function maybe_add(name, keybind, checkbox)
        if not keybind then return end
        local should_add = true
        if checkbox then
            local ok, val = pcall(function() return checkbox:get_state() end)
            if ok and not val then should_add = false end
        end
        if should_add then
            local display_name = name .. " (" .. key_helper:get_key_name(keybind:get_key_code()) .. ")"
            control_panel_helper:insert_toggle(cp, { name = display_name, keybind = keybind })
        end
    end

    maybe_add("[PullPlanner] Enabled", M.elements.pp_enable_keybind, M.elements.pp_enable)

    return cp
end

return M
