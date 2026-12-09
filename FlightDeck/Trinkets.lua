-- Trinkets: passive bonuses bought in the shop between legs. Each definition is static; the
-- instance saved in the run is just { id = "..." }, so state a trinket grows from lives in the run.
-- onCard(ctx, inst, card) runs for every scored, ungrounded card; onHand(ctx, inst) once per hand.
-- legacy = { achievement ids } keeps a trinket out of the shop until the account has earned any one
-- of them in the game's Legacy system; unlock is the line its tooltip shows saying so.

local _, ns = ...
ns = ns or {}
local L = ns.Logic

local function addMult(ctx, inst, n) L.Add(ctx, inst, nil, n) end
local function addChips(ctx, inst, n) L.Add(ctx, inst, n) end
local function timesMult(ctx, inst, x) L.Add(ctx, inst, nil, nil, x) end

local function add(def)
	assert(not L.TRINKETS[def.id], "duplicate trinket " .. def.id)
	L.TRINKETS[def.id] = def
	L.TRINKET_ORDER[#L.TRINKET_ORDER + 1] = def.id
end

local function suitGem(id, name, icon, suit)
	add({
		id = id, name = name, icon = icon, cost = 5,
		text = "Each scored " .. L.SUIT_SINGULAR[suit] .. " gives +3 Mult.",
		onCard = function(ctx, inst, card)
			if card.s == suit then addMult(ctx, inst, 3) end
		end,
	})
end

add({
	id = "lucky_copper", name = "Lucky Copper", icon = "INV_Misc_Coin_05", cost = 3,
	text = "+4 Mult.",
	onHand = function(ctx, inst) addMult(ctx, inst, 4) end,
})

suitGem("ruby_pendant", "Ruby Pendant", "INV_Misc_Gem_Ruby_01", L.HEARTS)
suitGem("topaz_band", "Topaz Band", "INV_Misc_Gem_Topaz_01", L.DIAMONDS)
suitGem("jade_idol", "Jade Idol", "INV_Misc_Gem_Emerald_01", L.CLUBS)
suitGem("shadowgem_shard", "Shadowgem Shard", "INV_Misc_Gem_Amethyst_01", L.SPADES)

add({
	id = "peacebloom_pouch", name = "Peacebloom Pouch", icon = "INV_Misc_Flower_02", cost = 4,
	text = "+40 Chips if the hand contains a Pair.",
	onHand = function(ctx, inst)
		if ctx.contains.PAIR then addChips(ctx, inst, 40) end
	end,
})

add({
	id = "silverleaf_satchel", name = "Silverleaf Satchel", icon = "INV_Misc_Herb_10", cost = 5,
	text = "+9 Mult if the hand contains Three of a Kind.",
	onHand = function(ctx, inst)
		if ctx.contains.THREE then addMult(ctx, inst, 9) end
	end,
})

add({
	id = "wind_rider_saddle", name = "Wind Rider Saddle", icon = "Ability_Mount_Wyvern_01", cost = 6,
	text = "+12 Mult if the hand contains a Straight.",
	onHand = function(ctx, inst)
		if ctx.contains.STRAIGHT then addMult(ctx, inst, 12) end
	end,
})

add({
	id = "gryphon_feather", name = "Gryphon Feather", icon = "Ability_Mount_Gryphon_01", cost = 6,
	text = "+10 Mult if the hand contains a Flush.",
	onHand = function(ctx, inst)
		if ctx.contains.FLUSH then addMult(ctx, inst, 10) end
	end,
})

add({
	id = "goblin_ledger", name = "Goblin Ledger", icon = "INV_Misc_Note_01", cost = 6,
	text = "+1 Mult for every 3 silver you carry.",
	current = function(run) return "+" .. math.floor(run.silver / 3) .. " Mult" end,
	onHand = function(ctx, inst)
		local n = math.floor(ctx.run.silver / 3)
		if n > 0 then addMult(ctx, inst, n) end
	end,
})

add({
	id = "flight_masters_whistle", name = "Flight Master's Whistle", icon = "INV_Misc_Horn_01", cost = 7,
	text = "x2 Mult on the last hand of a leg.",
	onHand = function(ctx, inst)
		if ctx.round and ctx.round.hands == 1 then timesMult(ctx, inst, 2) end
	end,
})

add({
	id = "thorium_gauntlets", name = "Thorium Gauntlets", icon = "INV_Gauntlets_04", cost = 6,
	text = "Each scored face card gives +30 Chips.",
	onCard = function(ctx, inst, card)
		if L.IsFace(card) then addChips(ctx, inst, 30) end
	end,
})

add({
	id = "elixir_of_giants", name = "Elixir of the Giants", icon = "INV_Potion_61", cost = 6,
	text = "Each scored Ace gives +20 Chips and +4 Mult.",
	onCard = function(ctx, inst, card)
		if card.r == 14 then L.Add(ctx, inst, 20, 4) end
	end,
})

add({
	id = "arcane_focus", name = "Arcane Focus", icon = "INV_Misc_Gem_Crystal_01", cost = 6,
	text = "+20 Mult if you play 3 or fewer cards.",
	onHand = function(ctx, inst)
		if #ctx.played <= 3 then addMult(ctx, inst, 20) end
	end,
})

add({
	id = "gnomish_gearbox", name = "Gnomish Gearbox", icon = "Trade_Engineering", cost = 5,
	text = "+1 Mult for every 2 discards used this run.",
	current = function(run) return "+" .. math.floor(run.discardsUsed / 2) .. " Mult" end,
	onHand = function(ctx, inst)
		local n = math.floor(ctx.run.discardsUsed / 2)
		if n > 0 then addMult(ctx, inst, n) end
	end,
})

add({
	id = "kodo_hide_cloak", name = "Kodo Hide Cloak", icon = "Trade_Leatherworking", cost = 4,
	text = "+80 Chips when you have no discards left.",
	onHand = function(ctx, inst)
		if ctx.round and ctx.round.discards == 0 then addChips(ctx, inst, 80) end
	end,
})

add({
	id = "travel_log", name = "Travel Log", icon = "INV_Misc_Map_01", cost = 6,
	text = "+1 Mult for every leg cleared this run.",
	current = function(run) return "+" .. run.legsCleared .. " Mult" end,
	onHand = function(ctx, inst)
		if ctx.run.legsCleared > 0 then addMult(ctx, inst, ctx.run.legsCleared) end
	end,
})

add({
	id = "black_lotus", name = "Black Lotus", icon = "INV_Misc_Herb_BlackLotus", cost = 10,
	text = "x2 Mult.",
	onHand = function(ctx, inst) timesMult(ctx, inst, 2) end,
})

add({
	id = "cartographers_spyglass", name = "Cartographer's Spyglass", icon = "INV_Misc_Spyglass_02", cost = 6,
	text = "+4 Mult for each different suit among the scored cards.",
	legacy = { 62353, 62355 },
	unlock = "Legacy: Explore Eastern Kingdoms or Explore Kalimdor",
	onHand = function(ctx, inst)
		local seen, n = {}, 0
		for _, card in ipairs(ctx.scoring) do
			if not seen[card.s] and not L.IsGrounded(ctx.run, card) then
				seen[card.s] = true
				n = n + 1
			end
		end
		if n > 0 then addMult(ctx, inst, 4 * n) end
	end,
})
