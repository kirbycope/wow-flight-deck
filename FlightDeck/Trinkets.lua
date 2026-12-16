-- Trinkets: passive bonuses bought in the shop between legs. Each definition is static; the
-- instance saved in the run is just { id = "..." }, so state a trinket grows from lives in the run.
-- onCard(ctx, inst, card) runs for every scored, ungrounded card; onHand(ctx, inst) once per hand.
-- legacy = { achievement ids } keeps a trinket out of the shop until the account has earned any one
-- of them in the game's Legacy system; unlock is the line its tooltip shows saying so.
-- rarity (common, uncommon or rare; common when left out) sets how often the shop offers it, by
-- L.RARITY_WEIGHT. Trinkets that share a family (the suit gems) are never on the shelf together.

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

-- A grounded card triggers nothing, so the suit trinkets skip it.
local function countSuit(ctx, cards, suit)
	local n = 0
	for _, card in ipairs(cards) do
		if card.s == suit and not L.IsGrounded(ctx.run, card) then n = n + 1 end
	end
	return n
end

add({
	id = "lucky_copper", name = "Lucky Copper", icon = "INV_Misc_Coin_05", cost = 3,
	text = "+4 Mult.",
	onHand = function(ctx, inst) addMult(ctx, inst, 4) end,
})

-- The suit gems: one per suit, each with its own way of paying.
add({
	id = "ruby_pendant", name = "Ruby Pendant", icon = "INV_Misc_Gem_Ruby_01", cost = 5, family = "gem",
	text = "Each scored Heart gives +3 Mult.",
	onCard = function(ctx, inst, card)
		if card.s == L.HEARTS then addMult(ctx, inst, 3) end
	end,
})

add({
	id = "topaz_band", name = "Topaz Band", icon = "INV_Misc_Gem_Topaz_01", cost = 5, family = "gem",
	text = "Each scored Diamond gives +30 Chips.",
	onCard = function(ctx, inst, card)
		if card.s == L.DIAMONDS then addChips(ctx, inst, 30) end
	end,
})

add({
	id = "jade_idol", name = "Jade Idol", icon = "INV_Misc_Gem_Emerald_01", cost = 6, family = "gem",
	rarity = "uncommon",
	text = "x1.5 Mult if two or more scored cards are Clubs.",
	onHand = function(ctx, inst)
		if countSuit(ctx, ctx.scoring, L.CLUBS) >= 2 then timesMult(ctx, inst, 1.5) end
	end,
})

add({
	id = "shadowgem_shard", name = "Shadowgem Shard", icon = "INV_Misc_Gem_Amethyst_01", cost = 6, family = "gem",
	rarity = "uncommon",
	text = "+4 Mult for each Spade left in your hand.",
	onHand = function(ctx, inst)
		local n = ctx.round and countSuit(ctx, ctx.round.hand, L.SPADES) or 0
		if n > 0 then addMult(ctx, inst, 4 * n) end
	end,
})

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
	rarity = "uncommon",
	text = "+12 Mult if the hand contains a Straight.",
	onHand = function(ctx, inst)
		if ctx.contains.STRAIGHT then addMult(ctx, inst, 12) end
	end,
})

add({
	id = "gryphon_feather", name = "Gryphon Feather", icon = "Ability_Mount_Gryphon_01", cost = 6,
	rarity = "uncommon",
	text = "+10 Mult if the hand contains a Flush.",
	onHand = function(ctx, inst)
		if ctx.contains.FLUSH then addMult(ctx, inst, 10) end
	end,
})

add({
	id = "goblin_ledger", name = "Goblin Ledger", icon = "INV_Misc_Note_01", cost = 6,
	rarity = "uncommon",
	text = "+1 Mult for every 3 silver you carry.",
	current = function(run) return "+" .. math.floor(run.silver / 3) .. " Mult" end,
	onHand = function(ctx, inst)
		local n = math.floor(ctx.run.silver / 3)
		if n > 0 then addMult(ctx, inst, n) end
	end,
})

add({
	id = "flight_masters_whistle", name = "Flight Master's Whistle", icon = "INV_Misc_Horn_01", cost = 7,
	rarity = "rare",
	text = "x2 Mult on the last hand of a leg.",
	onHand = function(ctx, inst)
		if ctx.round and ctx.round.hands == 1 then timesMult(ctx, inst, 2) end
	end,
})

add({
	id = "thorium_gauntlets", name = "Thorium Gauntlets", icon = "INV_Gauntlets_04", cost = 6,
	rarity = "uncommon",
	text = "Each scored face card gives +30 Chips.",
	onCard = function(ctx, inst, card)
		if L.IsFace(card) then addChips(ctx, inst, 30) end
	end,
})

add({
	id = "elixir_of_giants", name = "Elixir of the Giants", icon = "INV_Potion_61", cost = 6,
	rarity = "uncommon",
	text = "Each scored Ace gives +20 Chips and +4 Mult.",
	onCard = function(ctx, inst, card)
		if card.r == 14 then L.Add(ctx, inst, 20, 4) end
	end,
})

add({
	id = "arcane_focus", name = "Arcane Focus", icon = "INV_Misc_Gem_Crystal_01", cost = 6,
	rarity = "uncommon",
	text = "+12 Mult if you play 3 or fewer cards.",
	onHand = function(ctx, inst)
		if #ctx.played <= 3 then addMult(ctx, inst, 12) end
	end,
})

add({
	id = "gnomish_gearbox", name = "Gnomish Gearbox", icon = "Trade_Engineering", cost = 5,
	rarity = "uncommon",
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
	id = "travel_log", name = "Travel Log", icon = "INV_Misc_Map_01", cost = 5,
	text = "+1 Mult for every leg cleared this run.",
	current = function(run) return "+" .. run.legsCleared .. " Mult" end,
	onHand = function(ctx, inst)
		if ctx.run.legsCleared > 0 then addMult(ctx, inst, ctx.run.legsCleared) end
	end,
})

add({
	id = "black_lotus", name = "Black Lotus", icon = "INV_Misc_Herb_BlackLotus", cost = 10,
	rarity = "rare",
	text = "x2 Mult.",
	onHand = function(ctx, inst) timesMult(ctx, inst, 2) end,
})

add({
	id = "cartographers_spyglass", name = "Cartographer's Spyglass", icon = "INV_Misc_Spyglass_02", cost = 6,
	rarity = "uncommon",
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

add({
	id = "kobold_candle", name = "Kobold Candle", icon = "INV_Misc_Candle_01", cost = 4,
	text = "Each scored 2, 3, 4 or 5 gives +4 Mult.",
	onCard = function(ctx, inst, card)
		if card.r <= 5 then addMult(ctx, inst, 4) end
	end,
})

add({
	id = "reserve_rations", name = "Reserve Rations", icon = "INV_Misc_Food_19", cost = 4,
	text = "+3 Mult for each discard you have left.",
	onHand = function(ctx, inst)
		local n = ctx.round and ctx.round.discards or 0
		if n > 0 then addMult(ctx, inst, 3 * n) end
	end,
})

add({
	id = "travelers_pack", name = "Traveler's Pack", icon = "INV_Misc_Bag_07", cost = 4,
	text = "+5 Mult for each empty trinket slot.",
	current = function(run) return "+" .. 5 * (L.MAX_TRINKETS - #run.trinkets) .. " Mult" end,
	onHand = function(ctx, inst)
		local n = L.MAX_TRINKETS - #ctx.run.trinkets
		if n > 0 then addMult(ctx, inst, 5 * n) end
	end,
})

add({
	id = "gladiators_medallion", name = "Gladiator's Medallion", icon = "INV_Jewelry_TrinketPVP_01", cost = 6,
	rarity = "uncommon",
	text = "+4 Chips for every hand played this run.",
	current = function(run) return "+" .. 4 * run.handsPlayed .. " Chips" end,
	onHand = function(ctx, inst)
		if ctx.run.handsPlayed > 0 then addChips(ctx, inst, 4 * ctx.run.handsPlayed) end
	end,
})

-- The round's score is still 0 until its first hand is counted.
add({
	id = "hearthstone", name = "Hearthstone", icon = "INV_Misc_Rune_01", cost = 7,
	rarity = "rare",
	text = "x2 Mult on the first hand of a leg.",
	onHand = function(ctx, inst)
		if ctx.round and ctx.round.score == 0 then timesMult(ctx, inst, 2) end
	end,
})

-- Copies whatever sits in the next slot, firing as itself. A mirror beside a mirror copies nothing.
local function mirrored(run)
	for k, inst in ipairs(run.trinkets) do
		if inst.id == "scrying_mirror" then
			local next = run.trinkets[k + 1]
			local def = next and L.TRINKETS[next.id]
			if def and next.id ~= "scrying_mirror" then return def end
			return nil
		end
	end
end

add({
	id = "scrying_mirror", name = "Scrying Mirror", icon = "INV_Misc_Orb_01", cost = 8,
	rarity = "rare",
	text = "Copies the trinket in the slot to its right.",
	current = function(run)
		local def = mirrored(run)
		return def and ("copying " .. def.name) or "nothing to copy"
	end,
	onCard = function(ctx, inst, card)
		local def = mirrored(ctx.run)
		if def and def.onCard then def.onCard(ctx, inst, card) end
	end,
	onHand = function(ctx, inst)
		local def = mirrored(ctx.run)
		if def and def.onHand then def.onHand(ctx, inst) end
	end,
})
