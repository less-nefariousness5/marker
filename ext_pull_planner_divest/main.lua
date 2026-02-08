-- M+ Pull Planner: Main
-- Callback registration, dungeon detection, module orchestration

local core = _G.core

local menu = require("menu")
local dungeon_data = require("dungeon_data")
local mob_scanner = require("mob_scanner")
local route_engine = require("route_engine")
local renderer = require("renderer")
local discovery = require("discovery")
local coord_transform = require("coord_transform")

-- State
local current_instance_id = 0
local current_dungeon = nil
local last_dungeon_check = 0
local DUNGEON_CHECK_INTERVAL = 2.0  -- seconds

local MODE_NONE = 0
local MODE_ROUTE = 1
local MODE_DISCOVERY = 2
local active_mode = MODE_NONE

local function is_transform_sane(t)
    return t
        and type(t.a) == "number"
        and type(t.b) == "number"
        and type(t.c) == "number"
        and type(t.d) == "number"
        and type(t.e) == "number"
        and type(t.f) == "number"
        and type(t.z) == "number"
end

local function can_use_precomputed_transform(dungeon)
    if not dungeon or not dungeon.transform then return false end
    if not is_transform_sane(dungeon.transform) then
        core.log("[PullPlanner] Ignoring invalid pre-computed transform (missing numbers)")
        return false
    end
    if dungeon.mdt and dungeon.mdt_dungeon_index and dungeon.mdt.dungeon_index
        and dungeon.mdt_dungeon_index ~= dungeon.mdt.dungeon_index then
        core.log("[PullPlanner] Ignoring pre-computed transform due to MDT index mismatch")
        return false
    end
    return true
end

-- ============================================================================
-- DUNGEON DETECTION
-- ============================================================================

local function detect_dungeon()
    local now = core.time()
    if now - last_dungeon_check < DUNGEON_CHECK_INTERVAL then return end
    last_dungeon_check = now

    local inst_id = core.get_instance_id()

    if inst_id == current_instance_id then return end

    -- Instance changed
    local old_id = current_instance_id
    current_instance_id = inst_id

    -- Cleanup old state
    if old_id ~= 0 then
        renderer.cleanup_glow()
        mob_scanner.reset()
        route_engine.reset()
        discovery.reset()
        coord_transform.reset()
        current_dungeon = nil
        active_mode = MODE_NONE
    end

    -- Try to load new dungeon
    if inst_id ~= 0 then
        if dungeon_data.is_supported(inst_id) then
            current_dungeon = dungeon_data.get_dungeon_data(inst_id)
            if current_dungeon then
                -- Initialize clone-based scanning
                mob_scanner.reset()

                if current_dungeon.pulls and current_dungeon.mdt then
                    -- Load pre-computed transform if available (instant calibration)
                    if can_use_precomputed_transform(current_dungeon) then
                        coord_transform.set_precomputed(current_dungeon.transform)
                        core.log("[PullPlanner] Loaded pre-computed transform — instant calibration")
                    end

                    -- Full MDT clone-based mode
                    mob_scanner.set_pull_data(current_dungeon.pulls, current_dungeon.mdt, current_dungeon.npcs)

                    -- Optional debug: log pull 1 preview on entry
                    local debug_el = menu.get("pp_debug_pull1")
                    if debug_el then
                        local ok, enabled = pcall(function() return debug_el:get_state() end)
                        if ok and enabled then
                            dungeon_data.log_pull_preview(current_dungeon.pulls, current_dungeon.mdt, 1, 10)
                        end
                    end

                    -- Count total pulls from decoded data
                    local max_pull = 0
                    for idx, _ in pairs(current_dungeon.pulls) do
                        if idx > max_pull then max_pull = idx end
                    end
                    route_engine.initialize(current_dungeon, max_pull)
                    core.log("[PullPlanner] Loaded MDT clone route for: " .. (current_dungeon.name or "Unknown") .. " (" .. max_pull .. " pulls)")
                else
                    -- Fallback: no MDT data available
                    route_engine.initialize(current_dungeon, 0)
                    core.log("[PullPlanner] Loaded route (no MDT data) for: " .. (current_dungeon.name or "Unknown"))
                end

                active_mode = MODE_ROUTE
            end
        else
            -- Inside an instance with no route — default to discovery mode
            active_mode = MODE_DISCOVERY
            core.log("[PullPlanner] No route for instance " .. tostring(inst_id) .. " — discovery mode active")
        end
    end
end

-- ============================================================================
-- KEYBIND HANDLING (debounced via get_state)
-- ============================================================================

local kb_was_down = {}  -- tracks previous frame state for edge detection

local function is_keybind_just_pressed(name)
    local kb = menu.get(name)
    if not kb then return false end

    local ok, down = pcall(function() return kb:get_state() end)
    local is_down = ok and down

    local was_down = kb_was_down[name]
    kb_was_down[name] = is_down

    return is_down and not was_down
end

local function handle_keybinds()
    -- Discovery export
    if is_keybind_just_pressed("pp_discovery_export") then
        discovery.export(menu)
    end

    -- Only handle route keybinds in route mode
    if active_mode ~= MODE_ROUTE then return end

    if is_keybind_just_pressed("pp_next_pull_keybind") then
        route_engine.next_pull()
        core.log("[PullPlanner] Jumped to pull " .. tostring(route_engine.get_current_pull_index()))
    end

    if is_keybind_just_pressed("pp_prev_pull_keybind") then
        route_engine.prev_pull()
        core.log("[PullPlanner] Jumped to pull " .. tostring(route_engine.get_current_pull_index()))
    end

    if is_keybind_just_pressed("pp_reset_keybind") then
        mob_scanner.reset()
        coord_transform.reset()
        -- Re-initialize with MDT data if available
        if current_dungeon and current_dungeon.pulls and current_dungeon.mdt then
            if can_use_precomputed_transform(current_dungeon) then
                coord_transform.set_precomputed(current_dungeon.transform)
            end
            mob_scanner.set_pull_data(current_dungeon.pulls, current_dungeon.mdt, current_dungeon.npcs)
        end
        route_engine.reset()
        core.log("[PullPlanner] Route reset")
    end
end

-- ============================================================================
-- UPDATE CALLBACK
-- ============================================================================

local function on_update()
    if not menu.is_enabled() then return end

    local player = core.object_manager.get_local_player()
    if not player then return end
    local ok_valid, is_valid = pcall(function() return player:is_valid() end)
    if not ok_valid or not is_valid then return end

    -- Detect dungeon changes
    detect_dungeon()

    -- Check discovery mode toggle
    local disc_el = menu.get("pp_discovery_mode")
    local disc_enabled = false
    if disc_el then
        local ok, val = pcall(function() return disc_el:get_state() end)
        if ok then disc_enabled = val end
    end

    if disc_enabled then
        active_mode = MODE_DISCOVERY
        discovery.scan(menu)
    elseif active_mode == MODE_DISCOVERY then
        -- Switched off discovery, go back to route if available
        if current_dungeon then
            active_mode = MODE_ROUTE
        else
            active_mode = MODE_NONE
        end
    end

    -- Route mode scanning
    if active_mode == MODE_ROUTE and current_dungeon then
        mob_scanner.set_active_pull_index(route_engine.get_current_pull_index())
        mob_scanner.scan(current_dungeon, menu)
        route_engine.update(mob_scanner)
    end

    -- Handle keybinds
    handle_keybinds()
end

-- ============================================================================
-- RENDER CALLBACK
-- ============================================================================

local function on_render()
    if not menu.is_enabled() then
        renderer.cleanup_glow()
        return
    end

    if active_mode == MODE_DISCOVERY then
        pcall(discovery.render_hud)
        pcall(discovery.render_mob_labels)
    elseif active_mode == MODE_ROUTE and current_dungeon then
        renderer.render(mob_scanner, route_engine, current_dungeon, menu)
    end
end

-- ============================================================================
-- MENU CALLBACK
-- ============================================================================

local function on_render_menu()
    local ok, err = pcall(menu.render_menu)
    if not ok then
        core.log("[PullPlanner] Menu Error: " .. tostring(err))
    end
end

-- ============================================================================
-- CONTROL PANEL CALLBACK
-- ============================================================================

local function on_render_control_panel()
    if not menu.is_enabled() then
        return {}
    end
    return menu.get_control_panel_elements()
end

-- ============================================================================
-- INITIALIZATION
-- ============================================================================

core.register_on_update_callback(on_update)
core.register_on_render_callback(on_render)
core.register_on_render_menu_callback(on_render_menu)
core.register_on_render_control_panel_callback(on_render_control_panel)

core.log("[PullPlanner] M+ Pull Planner v2.0.0 (MDT Clone-Based) - Loaded")
