-- M+ Pull Planner: Coordinate Transform
-- Affine transform from MDT map-pixel coordinates to world coordinates
-- Auto-calibrated at runtime using unique mob matches as anchor points
--
-- world_x = a*mdt_x + b*mdt_y + c
-- world_y = d*mdt_x + e*mdt_y + f
-- world_z = average Z of calibration points

local M = {}

-- Calibration state
local points = {}       -- { {mx, my, wx, wy, wz}, ... }
local calibrated = false
local params = nil      -- {a, b, c, d, e, f}
local avg_z = 0

-- Forward declaration
local solve_affine

--- Reset the transform (call on dungeon change)
function M.reset()
    points = {}
    calibrated = false
    params = nil
    avg_z = 0
end

--- Load pre-computed transform parameters (instant calibration, no runtime discovery needed)
---@param t table {a, b, c, d, e, f, z} Affine coefficients and default Z
function M.set_precomputed(t)
    if not t or not t.a then return false end
    params = { a = t.a, b = t.b, c = t.c, d = t.d, e = t.e, f = t.f }
    avg_z = t.z or 0
    calibrated = true
    return true
end

--- Get current transform parameters (for exporting after runtime calibration)
---@return table|nil params {a, b, c, d, e, f, z} or nil if not calibrated
function M.get_params()
    if not calibrated or not params then return nil end
    return { a = params.a, b = params.b, c = params.c, d = params.d, e = params.e, f = params.f, z = avg_z }
end

--- Add a calibration point (from a unique mob match)
---@param mx number MDT x coordinate
---@param my number MDT y coordinate
---@param wx number World x coordinate
---@param wy number World y coordinate
---@param wz number World z coordinate
function M.add_point(mx, my, wx, wy, wz)
    -- Check for duplicate (same MDT position already added)
    for _, p in ipairs(points) do
        local dx = p[1] - mx
        local dy = p[2] - my
        if dx * dx + dy * dy < 1.0 then
            return -- Already have this point
        end
    end

    table.insert(points, { mx, my, wx, wy, wz })

    -- Try to calibrate with 3+ points
    if #points >= 3 and not calibrated then
        local ok = solve_affine()
        if ok then
            calibrated = true
            -- Log params so user can add them to route file for instant loading
            if params and core and core.log then
                core.log(string.format("[PullPlanner] Calibrated! Transform: a=%.6f, b=%.6f, c=%.6f, d=%.6f, e=%.6f, f=%.6f, z=%.2f",
                    params.a, params.b, params.c, params.d, params.e, params.f, avg_z))
            end
        end
    end
end

--- Check if the transform is calibrated (3+ non-collinear points)
---@return boolean
function M.is_calibrated()
    return calibrated
end

--- Get the number of calibration points collected
---@return number
function M.get_point_count()
    return #points
end

--- Transform MDT coordinates to world coordinates
---@param mx number MDT x coordinate
---@param my number MDT y coordinate
---@return number wx, number wy, number wz World coordinates
function M.to_world(mx, my)
    if not calibrated or not params then
        return 0, 0, 0
    end

    local wx = params.a * mx + params.b * my + params.c
    local wy = params.d * mx + params.e * my + params.f

    -- Z estimation: use nearest calibration point's Z, or avg_z if no points
    local best_z = avg_z
    if #points > 0 then
        local best_dist = math.huge
        for _, p in ipairs(points) do
            local dx = p[1] - mx
            local dy = p[2] - my
            local dist = dx * dx + dy * dy
            if dist < best_dist then
                best_dist = dist
                best_z = p[5]
            end
        end
    end

    return wx, wy, best_z
end

-- Solve the 6-parameter affine system using the first 3 points (Cramer's rule)
-- With 4+ points, uses least-squares via normal equations
solve_affine = function()
    local n = #points
    if n < 3 then return false end

    -- Check for collinearity with first 3 points
    local p1, p2, p3 = points[1], points[2], points[3]
    local cross = (p2[1] - p1[1]) * (p3[2] - p1[2]) - (p2[2] - p1[2]) * (p3[1] - p1[1])
    if math.abs(cross) < 0.01 then
        return false -- Collinear points, can't solve
    end

    -- Compute average Z
    local sum_z = 0
    for _, p in ipairs(points) do
        sum_z = sum_z + p[5]
    end
    avg_z = sum_z / n

    if n == 3 then
        -- Exact solution via Cramer's rule
        -- System: [mx1 my1 1] [a]   [wx1]
        --         [mx2 my2 1] [b] = [wx2]
        --         [mx3 my3 1] [c]   [wx3]
        local det = p1[1] * (p2[2] - p3[2]) - p1[2] * (p2[1] - p3[1]) + (p2[1] * p3[2] - p3[1] * p2[2])

        if math.abs(det) < 1e-10 then
            return false
        end

        local inv_det = 1.0 / det

        -- Solve for world_x = a*mdt_x + b*mdt_y + c
        local a = (p1[3] * (p2[2] - p3[2]) - p1[2] * (p2[3] - p3[3]) + (p2[3] * p3[2] - p3[3] * p2[2])) * inv_det
        local b = (p1[1] * (p2[3] - p3[3]) - p1[3] * (p2[1] - p3[1]) + (p2[1] * p3[3] - p3[1] * p2[3])) * inv_det
        local c = (p1[1] * (p2[2] * p3[3] - p3[2] * p2[3]) - p1[2] * (p2[1] * p3[3] - p3[1] * p2[3]) + p1[3] * (p2[1] * p3[2] - p3[1] * p2[2])) * inv_det

        -- Solve for world_y = d*mdt_x + e*mdt_y + f
        local d = (p1[4] * (p2[2] - p3[2]) - p1[2] * (p2[4] - p3[4]) + (p2[4] * p3[2] - p3[4] * p2[2])) * inv_det
        local e = (p1[1] * (p2[4] - p3[4]) - p1[4] * (p2[1] - p3[1]) + (p2[1] * p3[4] - p3[1] * p2[4])) * inv_det
        local f = (p1[1] * (p2[2] * p3[4] - p3[2] * p2[4]) - p1[2] * (p2[1] * p3[4] - p3[1] * p2[4]) + p1[4] * (p2[1] * p3[2] - p3[1] * p2[2])) * inv_det

        params = { a = a, b = b, c = c, d = d, e = e, f = f }
        return true
    else
        -- Least squares via normal equations (4+ points)
        -- A^T * A * x = A^T * b  for each axis
        local s_xx, s_xy, s_x, s_yy, s_y, s_1 = 0, 0, 0, 0, 0, 0
        local s_wx_x, s_wx_y, s_wx = 0, 0, 0
        local s_wy_x, s_wy_y, s_wy = 0, 0, 0

        for _, p in ipairs(points) do
            local mx, my, wx, wy = p[1], p[2], p[3], p[4]
            s_xx = s_xx + mx * mx
            s_xy = s_xy + mx * my
            s_x  = s_x  + mx
            s_yy = s_yy + my * my
            s_y  = s_y  + my
            s_1  = s_1  + 1

            s_wx_x = s_wx_x + wx * mx
            s_wx_y = s_wx_y + wx * my
            s_wx   = s_wx   + wx

            s_wy_x = s_wy_x + wy * mx
            s_wy_y = s_wy_y + wy * my
            s_wy   = s_wy   + wy
        end

        -- 3x3 system: [s_xx s_xy s_x] [a]   [s_wx_x]
        --             [s_xy s_yy s_y] [b] = [s_wx_y]
        --             [s_x  s_y  s_1] [c]   [s_wx  ]
        local det = s_xx * (s_yy * s_1 - s_y * s_y)
                  - s_xy * (s_xy * s_1 - s_y * s_x)
                  + s_x  * (s_xy * s_y - s_yy * s_x)

        if math.abs(det) < 1e-10 then
            return false
        end

        local inv_det = 1.0 / det

        -- Solve for world_x coefficients
        local a = ((s_yy * s_1 - s_y * s_y) * s_wx_x + (s_x * s_y - s_xy * s_1) * s_wx_y + (s_xy * s_y - s_yy * s_x) * s_wx) * inv_det
        local b = ((s_y * s_x - s_xy * s_1) * s_wx_x + (s_xx * s_1 - s_x * s_x) * s_wx_y + (s_xy * s_x - s_xx * s_y) * s_wx) * inv_det  -- fixed: was s_x*s_y, now s_y*s_x (same)
        local c_val = ((s_xy * s_y - s_yy * s_x) * s_wx_x + (s_xy * s_x - s_xx * s_y) * s_wx_y + (s_xx * s_yy - s_xy * s_xy) * s_wx) * inv_det

        -- Solve for world_y coefficients (same matrix, different RHS)
        local d = ((s_yy * s_1 - s_y * s_y) * s_wy_x + (s_x * s_y - s_xy * s_1) * s_wy_y + (s_xy * s_y - s_yy * s_x) * s_wy) * inv_det
        local e = ((s_y * s_x - s_xy * s_1) * s_wy_x + (s_xx * s_1 - s_x * s_x) * s_wy_y + (s_xy * s_x - s_xx * s_y) * s_wy) * inv_det
        local f = ((s_xy * s_y - s_yy * s_x) * s_wy_x + (s_xy * s_x - s_xx * s_y) * s_wy_y + (s_xx * s_yy - s_xy * s_xy) * s_wy) * inv_det

        params = { a = a, b = b, c = c_val, d = d, e = e, f = f }
        return true
    end
end

return M
