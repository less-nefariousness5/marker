-- M+ Pull Planner: Route Template
-- Copy this file and fill in the data for your dungeon
-- NPC count values from keystone.guru or wowhead

local D = {}

D.instance_id = 0       -- from core.get_instance_id()
D.map_id = 0            -- from core.get_map_id()
D.name = "Template Dungeon"
D.total_count = 0       -- 100% enemy forces target (from keystone.guru)

-- MDT export string — paste from MDT addon (File > Export String)
-- This defines exact pull composition using clone references
-- D.mdt_export_string = "!WA..."

-- Pre-computed MDT→world coordinate transform
-- Run dungeon once, check log for calibration values, paste here for instant loading
-- D.transform = { a=0, b=0, c=0, d=0, e=0, f=0, z=0 }

-- NPC registry: [npc_id] = { name = "Name", count = N }
-- count = enemy forces value this mob gives when killed
D.npcs = {
    -- [12345] = { name = "Mob Name", count = 4 },
}

return D
