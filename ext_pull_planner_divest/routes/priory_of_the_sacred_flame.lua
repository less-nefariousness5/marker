-- M+ Pull Planner: Priory of the Sacred Flame
-- Total count: 960 (Season 2)
-- Route defined by MDT export string (exact clone references)

local D = {}

D.instance_id = 2649
D.map_id = 2309
D.name = "Priory of the Sacred Flame"
D.total_count = 960

-- MDT export string — paste from MDT addon export
-- This defines the exact pull composition using clone references
D.mdt_export_string = "!nA12UXjmq0VOScFbd8AuLQAAfnvKNTwmy2sJdKYcPB6d73EngJVaEvQwPzHXJNZzUzmfqFIw0Z(fVA8S8XCWHOznD07Pf1RkkaXPha0C48Z3bZqhW0CK8f1Q5yP4EAE88QFB68iD(NY49EchdpKA8ucE(LpWtJY93200wnjgFxV1)W5pRF8TsXeFgPQPHbE34NM6oX77(s9fPtbkxDMlKXxBFN0SrJHpojeAwnY5V02DIMhn)2qBZ43BAoZvPe5gEvAPt2X9pfhweiJaBeXgbqzdr9OYOKzrMumU83to5aTdXlRcCXdSOd6OcPuvu1l6hOfmueQbVXgZUZSCoYWxOdWqlJt0Wt2dVlH1Xaztm4WiaHXtNTbfGrgcHTjqizFugazeYSztIyj7UHpPE8PQSeuwpBdwBt0EC8QXwCGyljJ98AelnJXM3A8Ywj7ZrUofb9l06(h0(iFbhvdJpjxHUeHIIQCcAi4M2YQaysIJ)IdwmUvh9OUX5J2HtY9)ZXoJkeZ4rYAXBrq2xz1nPRrxDcpdOkcP7JoIb)4arsSzvIh72cODccS0wTcfWr3kFIZiCmYPV1LpjgpLUhhf3268mpN3qi4kLZxBGHWBw3baCDjW94K4n9N6GkkaxCkFWaPUTbIj6jCq0sJpmqZMTFaSo0H3U(SY4nh3Uf(1Hl0gkzjskIuvX9mcfS7mlep8Zn52ddWECp8Gu8MMPvkLvwYktDbZlJB)kamjq4LgAuux584bkqa5)9cygUzzKbe4GlODSaANlGR5PKahCI3WtBMnhTV0KuNKu79DgiAVt9OuAaGWbME9pFMqyOSYL7tOVbqXetWFJlmZkJ8ls5JdT9dVF94Dxp(60PRhBgA5D1cPMFp1w981Jd9tJCAXl1TZ37OzGZ)zVO(H(2oEnLz1OVDbJFAQvOUFHgNP2A5fC(XFfpWexU81pl1r)ha"

-- Pre-computed MDT→world coordinate transform (captured from runtime calibration)
-- Run the dungeon once, check log for "[PullPlanner] Calibrated! Transform: ..." then paste values here
-- Once set, all mob positions are predicted instantly on dungeon entry (no calibration delay)
D.transform = { a=-0.172410, b=1.297964, c=3476.226050, d=-1.436858, e=0.022744, f=2116.309326, z=540.32 }

D.npcs = {
    -- Mini-bosses / Lieutenants (50 count each)
    [212826] = { name = "Guard Captain Suleyman", count = 50 },
    [212827] = { name = "High Priest Aemya", count = 50 },
    [212831] = { name = "Forge Master Damian", count = 50 },
    [217658] = { name = "Sir Braunpyke", count = 50 },
    [239833] = { name = "Elaena Emberlanz", count = 50 },
    [239836] = { name = "Sergeant Shaynemail", count = 50 },

    -- Standard trash - Sanctified Grounds (floor 1)
    [206694] = { name = "Fervent Sharpshooter", count = 6 },
    [206696] = { name = "Arathi Knight", count = 25 },
    [206697] = { name = "Devout Priest", count = 6 },
    [206698] = { name = "Fanatical Conjuror", count = 6 },
    [206699] = { name = "War Lynx", count = 6 },
    [206705] = { name = "Arathi Footman", count = 3 },
    [206710] = { name = "Lightspawn", count = 18 },

    -- Standard trash - Cathedral (floor 2)
    [206704] = { name = "Ardent Paladin", count = 14 },
    [207949] = { name = "Zealous Templar", count = 10 },
    [212835] = { name = "Risen Footman", count = 4 },
    [212838] = { name = "Arathi Neophyte", count = 1 },
    [221760] = { name = "Risen Mage", count = 6 },
}

return D
