-- Card backs: a design the player picks, always drawn in the colour of the leg being flown, so the
-- deck says at a glance how hard the leg is. Designs unlock as runs go further. No WoW API here.

local _, ns = ...

local B = {}
ns.CardBacks = B

-- One colour per leg, whatever the design: sky blue for the Low Glide, dusk violet for the High
-- Pass, crimson for the Storm Front.
B.LEG_COLORS = {
	{ 0.16, 0.30, 0.58 },
	{ 0.34, 0.20, 0.52 },
	{ 0.55, 0.11, 0.10 },
}

-- Each flight master's mount is a design: its crest in the medallion and a pattern on the field.
-- pattern names a texture, Media/back_<pattern>.tga.
B.LIST = {
	{ id = "gryphon", name = "Gryphon Roost", icon = "Ability_Mount_Gryphon_01", pattern = "lattice",
		need = "Yours from the start." },
	{ id = "wyvern", name = "Wind Rider", icon = "Ability_Mount_Wyvern_01", pattern = "scales", ante = 2,
		need = "Reach ante 2." },
	{ id = "bat", name = "Bat Rider", icon = "Ability_Hunter_Pet_Bat", pattern = "rays", ante = 4,
		need = "Reach ante 4." },
	{ id = "owl", name = "Night Owl", icon = "Ability_Hunter_Pet_Owl", pattern = "stars", ante = 6,
		need = "Reach ante 6." },
	{ id = "dragon", name = "Black Dragonflight", icon = "INV_Misc_Head_Dragon_Black", pattern = "flames", wins = 1,
		need = "Win a run." },
}

B.BY_ID = {}
for _, def in ipairs(B.LIST) do B.BY_ID[def.id] = def end

function B.Get(id)
	return B.BY_ID[id] or B.LIST[1]
end

function B.Color(leg)
	return B.LEG_COLORS[leg] or B.LEG_COLORS[1]
end

-- The furthest ante counts the run in progress too, so a design unlocks the moment you get there
-- rather than when the run ends.
function B.Unlocked(def, stats, run)
	local ante = math.max(stats and stats.bestAnte or 0, run and run.ante or 0)
	local wins = (stats and stats.wins or 0) + (run and run.phase == "won" and 1 or 0)
	return ante >= (def.ante or 0) and wins >= (def.wins or 0)
end

-- The designs that unlock on reaching this ante (for the "new card back" message).
function B.UnlockedAt(ante)
	local out = {}
	for _, def in ipairs(B.LIST) do
		if def.ante == ante then out[#out + 1] = def end
	end
	return out
end
