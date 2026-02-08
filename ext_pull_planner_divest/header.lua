-- M+ Pull Planner
-- Visual mob marking, route tracking, and discovery mode for Mythic+ dungeons

local plugin = {
    name = "M+ Pull Planner",
    version = "1.0.0",
    author = "Divest",
    load = true,
}

local local_player = core.object_manager.get_local_player()
if not local_player or not local_player:is_valid() then
    plugin.load = false
    return plugin
end

return plugin
