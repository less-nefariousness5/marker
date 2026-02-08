-- M+ Pull Planner: Renderer
-- All 3D/2D drawing: mob markers, pull circles, direction arrow, HUD, glow

local vec2 = require("common/geometry/vector_2")
local vec3 = require("common/geometry/vector_3")
local color = require("common/color")

local M = {}

-- Glow tracking
local glowed_guids = {}  -- set of refs currently glowed

-- Colors
local COLOR_CURRENT_GREEN = color.new(50, 255, 50, 255)
local COLOR_CURRENT_GREEN_DIM = color.new(50, 255, 50, 120)
local COLOR_NEXT_YELLOW = color.new(255, 230, 50, 255)
local COLOR_NEXT_YELLOW_DIM = color.new(255, 230, 50, 80)
local COLOR_HUD_BG = color.new(0, 0, 0, 180)
local COLOR_HUD_FILL = color.new(50, 200, 50, 220)
local COLOR_HUD_FILL_DONE = color.new(50, 255, 50, 255)
local COLOR_HUD_TEXT = color.white(255)
local COLOR_ARROW = color.new(50, 200, 255, 220)
local COLOR_ARROW_DIM = color.new(50, 200, 255, 120)
local COLOR_CALIBRATING = color.new(255, 180, 50, 200)

-- Outlined text helper
local function draw_text_outlined_2d(text, pos, size, text_color)
    local outline = color.black(220)
    core.graphics.text_2d(text, vec2.new(pos.x - 1, pos.y), size, outline, false, 0)
    core.graphics.text_2d(text, vec2.new(pos.x + 1, pos.y), size, outline, false, 0)
    core.graphics.text_2d(text, vec2.new(pos.x, pos.y - 1), size, outline, false, 0)
    core.graphics.text_2d(text, vec2.new(pos.x, pos.y + 1), size, outline, false, 0)
    core.graphics.text_2d(text, pos, size, text_color, false, 0)
end

-- ============================================================================
-- A) MOB MARKERS
-- ============================================================================

function M.render_mob_markers(scanner, engine, dungeon, menu)
    local show_markers = true
    local show_glow = true
    local show_next = true

    local markers_el = menu.get("pp_show_mob_markers")
    if markers_el then
        local ok, val = pcall(function() return markers_el:get_state() end)
        if ok then show_markers = val end
    end
    local glow_el = menu.get("pp_show_glow")
    if glow_el then
        local ok, val = pcall(function() return glow_el:get_state() end)
        if ok then show_glow = val end
    end
    local next_el = menu.get("pp_show_next_pull")
    if next_el then
        local ok, val = pcall(function() return next_el:get_state() end)
        if ok then show_next = val end
    end

    local new_glowed = {}
    local pull_index = engine.get_current_pull_index()
    local current_pull = engine.get_current_pull()
    local next_pull = engine.get_next_pull()

    -- Current pull mobs
    if current_pull then
        local living = scanner.get_living_mobs_for_pull(pull_index)
        for _, obj in ipairs(living) do
            if show_glow then
                pcall(function() obj:set_glow(true) end)
                new_glowed[obj] = true
            end

            if show_markers then
                pcall(function()
                    local pos = obj:get_position()
                    if pos then
                        local label = string.format("#%d", pull_index)
                        local above = vec3.new(pos.x, pos.y, pos.z + 2.2)
                        core.graphics.text_3d(label, above, 14, COLOR_CURRENT_GREEN, true, 0)
                    end
                end)
            end
        end
    end

    -- Next pull mobs
    if show_next and next_pull then
        local next_idx = pull_index + 1
        local living = scanner.get_living_mobs_for_pull(next_idx)
        for _, obj in ipairs(living) do
            if show_glow then
                pcall(function() obj:set_glow(true) end)
                new_glowed[obj] = true
            end

            if show_markers then
                pcall(function()
                    local pos = obj:get_position()
                    if pos then
                        local label = string.format("#%d", next_idx)
                        local above = vec3.new(pos.x, pos.y, pos.z + 2.2)
                        core.graphics.text_3d(label, above, 12, COLOR_NEXT_YELLOW, true, 0)
                    end
                end)
            end
        end
    end

    -- Glow cleanup: remove glow from mobs no longer in active/next set
    for ref, _ in pairs(glowed_guids) do
        if not new_glowed[ref] then
            pcall(function()
                if ref:is_valid() then
                    ref:set_glow(false)
                end
            end)
        end
    end

    glowed_guids = new_glowed
end

-- ============================================================================
-- B) PULL CIRCLES (predicted positions from MDT data)
-- ============================================================================

function M.render_pull_circles(scanner, engine, dungeon, menu)
    local show_el = menu.get("pp_show_pack_circles")
    if show_el then
        local ok, val = pcall(function() return show_el:get_state() end)
        if ok and not val then return end
    end

    local pull_index = engine.get_current_pull_index()
    local next_idx = pull_index + 1

    -- Draw circle at centroid of current pull's predicted positions
    local current_centroid = scanner.get_centroid_for_pull(pull_index, dungeon)
    if current_centroid then
        core.graphics.circle_3d(current_centroid, 12, COLOR_CURRENT_GREEN_DIM, 2.0, 3.0)
    end

    -- Draw circle at centroid of next pull
    local next_centroid = scanner.get_centroid_for_pull(next_idx, dungeon)
    if next_centroid then
        core.graphics.circle_3d(next_centroid, 12, COLOR_NEXT_YELLOW_DIM, 1.5, 4.0)
    end
end

-- ============================================================================
-- C) DIRECTION ARROW
-- ============================================================================

function M.render_direction_arrow(scanner, engine, dungeon, menu)
    local show_el = menu.get("pp_show_direction_arrow")
    if show_el then
        local ok, val = pcall(function() return show_el:get_state() end)
        if ok and not val then return end
    end

    local pull_index = engine.get_current_pull_index()
    local current_pull = engine.get_current_pull()
    if not current_pull then return end

    local target_pos = scanner.get_centroid_for_pull(pull_index, dungeon)
    if not target_pos then return end

    local player = core.object_manager.get_local_player()
    if not player then return end
    local player_pos = nil
    pcall(function() player_pos = player:get_position() end)
    if not player_pos then return end

    local dist = player_pos:dist_to(target_pos)

    -- Check min distance
    local min_dist = 15
    local min_el = menu.get("pp_arrow_min_distance")
    if min_el then
        local ok, val = pcall(function() return min_el:get() end)
        if ok and val then min_dist = val end
    end

    if dist < min_dist then return end

    -- Draw 3D line on ground from player toward target
    local dir = vec3.new(target_pos.x - player_pos.x, target_pos.y - player_pos.y, 0)
    local len = dir:length()
    if len < 0.1 then return end

    local norm = vec3.new(dir.x / len, dir.y / len, 0)
    local line_start = vec3.new(player_pos.x + norm.x * 2, player_pos.y + norm.y * 2, player_pos.z)
    local line_end_dist = math.min(len, 30) -- cap line length at 30 yards
    local line_end = vec3.new(player_pos.x + norm.x * line_end_dist, player_pos.y + norm.y * line_end_dist, player_pos.z)

    core.graphics.line_3d(line_start, line_end, COLOR_ARROW_DIM, 2.0, 3.0, false)

    -- 2D arrowhead at target screen position (or edge of screen)
    local screen_pos = core.graphics.w2s(target_pos)
    local screen_size = core.graphics.get_screen_size()

    if screen_pos and screen_size then
        -- Target is on screen
        local arrow_size = 12
        local perp_x = -norm.y
        local perp_y = norm.x

        local tip = screen_pos
        local base1 = vec2.new(tip.x - norm.x * arrow_size * 2 + perp_x * arrow_size,
                               tip.y - norm.y * arrow_size * 2 + perp_y * arrow_size)
        local base2 = vec2.new(tip.x - norm.x * arrow_size * 2 - perp_x * arrow_size,
                               tip.y - norm.y * arrow_size * 2 - perp_y * arrow_size)

        core.graphics.triangle_2d_filled(tip, base1, base2, COLOR_ARROW)

        -- Distance text
        local dist_text = string.format("%.0f yd", dist)
        draw_text_outlined_2d(dist_text, vec2.new(tip.x, tip.y + 16), 13, COLOR_ARROW)
    else
        -- Off-screen: draw arrow at edge of screen
        if screen_size then
            local center_x = screen_size.x / 2
            local center_y = screen_size.y / 2

            local dx = norm.x
            local dy = -norm.y  -- screen Y is inverted

            local edge_margin = 60
            local max_x = center_x - edge_margin
            local max_y = center_y - edge_margin

            local scale = math.min(max_x / (math.abs(dx) + 0.001), max_y / (math.abs(dy) + 0.001))
            local edge_x = center_x + dx * scale
            local edge_y = center_y + dy * scale

            local arrow_size = 14
            local perp_dx = -dy
            local perp_dy = dx

            local tip = vec2.new(edge_x, edge_y)
            local base1 = vec2.new(edge_x - dx * arrow_size * 2 + perp_dx * arrow_size,
                                   edge_y - dy * arrow_size * 2 + perp_dy * arrow_size)
            local base2 = vec2.new(edge_x - dx * arrow_size * 2 - perp_dx * arrow_size,
                                   edge_y - dy * arrow_size * 2 - perp_dy * arrow_size)

            core.graphics.triangle_2d_filled(tip, base1, base2, COLOR_ARROW)

            local dist_text = string.format("%.0f yd", dist)
            draw_text_outlined_2d(dist_text, vec2.new(edge_x - 15, edge_y + 18), 13, COLOR_ARROW)
        end
    end
end

-- ============================================================================
-- D) HUD PROGRESS BAR
-- ============================================================================

function M.render_hud(scanner, engine, menu)
    local show_el = menu.get("pp_show_hud")
    if show_el then
        local ok, val = pcall(function() return show_el:get_state() end)
        if ok and not val then return end
    end

    local info = engine.get_count_info(scanner)

    local screen = core.graphics.get_screen_size()
    if not screen then return end

    -- Position
    local bar_width = 300
    local bar_height = 24
    local x = screen.x / 2 - bar_width / 2
    local y = 40

    local hud_x_el = menu.get("pp_hud_x")
    local hud_y_el = menu.get("pp_hud_y")
    if hud_x_el then
        local ok, val = pcall(function() return hud_x_el:get() end)
        if ok and val and val > 0 then x = val end
    end
    if hud_y_el then
        local ok, val = pcall(function() return hud_y_el:get() end)
        if ok and val and val > 0 then y = val end
    end

    -- Background
    core.graphics.rect_2d_filled(vec2.new(x, y), bar_width, bar_height, COLOR_HUD_BG, 4)

    -- Fill
    if info.total > 0 then
        local fill_pct = math.min(info.pct / 100.0, 1.0)
        local fill_width = bar_width * fill_pct
        local fill_color = info.pct >= 100 and COLOR_HUD_FILL_DONE or COLOR_HUD_FILL

        if fill_width > 0 then
            core.graphics.rect_2d_filled(vec2.new(x, y), fill_width, bar_height, fill_color, 4)
        end
    end

    -- Border
    core.graphics.rect_2d(vec2.new(x, y), bar_width, bar_height, color.white(100), 1, 4)

    -- Text
    local text
    if info.total > 0 then
        text = string.format("%d/%d (%.1f%%) | Pull %d/%d",
            info.killed, info.total, info.pct, info.pull_index, info.total_pulls)
    else
        text = string.format("Pull %d/%d | No route count data",
            info.pull_index, info.total_pulls)
    end

    local text_x = x + bar_width / 2 - core.graphics.get_text_width(text, 13, 0) / 2
    local text_y = y + bar_height / 2 - 7

    draw_text_outlined_2d(text, vec2.new(text_x, text_y), 13, COLOR_HUD_TEXT)

    -- Calibration status (below the bar)
    if scanner and not scanner.is_calibrated() then
        local cal_count = scanner.get_calibration_count()
        local cal_text = string.format("Calibrating %d/3...", cal_count)
        local cal_x = x + bar_width / 2 - core.graphics.get_text_width(cal_text, 11, 0) / 2
        draw_text_outlined_2d(cal_text, vec2.new(cal_x, y + bar_height + 4), 11, COLOR_CALIBRATING)
    end
end

-- ============================================================================
-- E) GLOW CLEANUP (call on dungeon exit / disable)
-- ============================================================================

function M.cleanup_glow()
    for ref, _ in pairs(glowed_guids) do
        pcall(function()
            if ref:is_valid() then
                ref:set_glow(false)
            end
        end)
    end
    glowed_guids = {}
end

-- ============================================================================
-- MASTER RENDER
-- ============================================================================

function M.render(scanner, engine, dungeon, menu)
    if not dungeon then return end

    pcall(M.render_mob_markers, scanner, engine, dungeon, menu)
    pcall(M.render_pull_circles, scanner, engine, dungeon, menu)
    pcall(M.render_direction_arrow, scanner, engine, dungeon, menu)
    pcall(M.render_hud, scanner, engine, menu)
end

return M
