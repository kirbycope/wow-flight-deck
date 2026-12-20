-- Flight Deck game rules. Pure Lua 5.1, no WoW API, so tests/run_tests.lua can drive it from LuaJIT.
-- Everything stored in a run is a plain table of numbers, strings and booleans, so the run itself
-- is the SavedVariables entry and survives landing, logging out and /reload.

local _, ns = ...
ns = ns or {}

local L = {}
ns.Logic = L

L.RUN_VERSION = 3

-- Returns an integer in 1..n. Tests replace it with a seeded generator.
L.random = function(n) return math.random(n) end

-- Called with (run, won) when a run ends. Core sets it to keep the lifetime stats.
L.onRunEnd = nil

-- Called with a trinket definition that carries legacy achievement ids; true lets it into the shop.
-- Core sets it to ask the game. Left nil (the tests, the web demo), every such trinket stays locked.
L.isUnlocked = nil

function L.IsAvailable(def)
	if not def.legacy then return true end
	return L.isUnlocked ~= nil and L.isUnlocked(def) == true
end

L.HAND_SIZE = 8
L.HANDS_PER_LEG = 4
L.DISCARDS_PER_LEG = 3
L.MAX_SELECT = 5
L.MAX_TRINKETS = 5
L.ANTES = 8
L.START_SILVER = 4
L.REROLL_BASE = 5
L.INTEREST_STEP = 5
L.INTEREST_CAP = 5
L.MANUAL_COST = 3
L.SHOP_TRINKETS = 2
-- How many trinkets the shop remembers having offered. A trinket offered in the last few rolls, or
-- one of the same family (the suit gems), stays off the shelf until it drops out of this memory.
L.SHOP_MEMORY = 6
-- How often each rarity turns up in the shop, relative to the others.
L.RARITY_WEIGHT = { common = 5, uncommon = 3, rare = 2 }

L.SUIT_NAMES = { "Spades", "Hearts", "Clubs", "Diamonds" }
L.SUIT_SINGULAR = { "Spade", "Heart", "Club", "Diamond" }
L.SPADES, L.HEARTS, L.CLUBS, L.DIAMONDS = 1, 2, 3, 4

local RANK_NAMES = { [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }

-- Lowest to highest.
L.HAND_TYPES = { "HIGH", "PAIR", "TWO_PAIR", "THREE", "STRAIGHT", "FLUSH", "FULL_HOUSE", "FOUR", "STRAIGHT_FLUSH" }

L.HAND_INFO = {
	HIGH           = { name = "High Card",       chips = 5,   mult = 1, lvChips = 10, lvMult = 1 },
	PAIR           = { name = "Pair",            chips = 10,  mult = 2, lvChips = 15, lvMult = 1 },
	TWO_PAIR       = { name = "Two Pair",        chips = 20,  mult = 2, lvChips = 20, lvMult = 1 },
	THREE          = { name = "Three of a Kind", chips = 30,  mult = 3, lvChips = 20, lvMult = 2 },
	STRAIGHT       = { name = "Straight",        chips = 30,  mult = 4, lvChips = 30, lvMult = 3 },
	FLUSH          = { name = "Flush",           chips = 35,  mult = 4, lvChips = 15, lvMult = 2 },
	FULL_HOUSE     = { name = "Full House",      chips = 40,  mult = 4, lvChips = 25, lvMult = 2 },
	FOUR           = { name = "Four of a Kind",  chips = 60,  mult = 7, lvChips = 30, lvMult = 3 },
	STRAIGHT_FLUSH = { name = "Straight Flush",  chips = 100, mult = 8, lvChips = 40, lvMult = 4 },
}

-- Three legs per ante; the third is always a storm.
L.LEGS = {
	{ name = "Low Glide",   scale = 1.0, reward = 3, icon = "INV_Feather_04" },
	{ name = "High Pass",   scale = 1.5, reward = 4, icon = "Ability_Hunter_EagleEye" },
	{ name = "Storm Front", scale = 2.0, reward = 5, icon = "Spell_Nature_StormReach", storm = true },
}

L.ANTE_BASE = { 300, 800, 2000, 5000, 11000, 20000, 35000, 50000 }

-- A grounded card still counts toward the hand type but adds no chips and triggers no trinkets.
L.STORMS = {
	{ id = "crimson",    name = "Crimson Squall", text = "Hearts are grounded.",      suit = 2, icon = "Spell_Shadow_BloodBoil" },
	{ id = "gilded",     name = "Gilded Gale",    text = "Diamonds are grounded.",    suit = 4, icon = "INV_Misc_Gem_Topaz_01" },
	{ id = "thorn",      name = "Thornwind",      text = "Clubs are grounded.",       suit = 3, icon = "Spell_Nature_Thorns" },
	{ id = "black",      name = "Black Squall",   text = "Spades are grounded.",      suit = 1, icon = "Spell_Shadow_ShadowBolt" },
	{ id = "turbulence", name = "Turbulence",     text = "Face cards are grounded.",  faces = true, icon = "Spell_Nature_Cyclone" },
	{ id = "headwind",   name = "Headwind",       text = "One fewer hand this leg.",  hands = -1, icon = "Spell_Frost_WindWalkOn" },
	{ id = "downdraft",  name = "Downdraft",      text = "No discards this leg.",     noDiscards = true, icon = "Spell_Nature_EarthBind" },
}

-- Trinkets.lua fills these.
L.TRINKETS = {}
L.TRINKET_ORDER = {}

---------------------------------------------------------------------------------------------------
-- Cards

function L.RankName(r)
	return RANK_NAMES[r] or tostring(r)
end

function L.CardName(card)
	return L.RankName(card.r) .. " of " .. L.SUIT_NAMES[card.s]
end

function L.CardChips(card)
	if card.r == 14 then return 11 end
	if card.r >= 11 then return 10 end
	return card.r
end

function L.IsFace(card)
	return card.r >= 11 and card.r <= 13
end

function L.NewDeck()
	local deck = {}
	for s = 1, 4 do
		for r = 2, 14 do
			deck[#deck + 1] = { r = r, s = s }
		end
	end
	return deck
end

local function copyCard(c)
	return { r = c.r, s = c.s }
end

function L.Shuffle(t)
	for i = #t, 2, -1 do
		local j = L.random(i)
		t[i], t[j] = t[j], t[i]
	end
	return t
end

function L.StormById(id)
	for _, st in ipairs(L.STORMS) do
		if st.id == id then return st end
	end
	return nil
end

function L.IsGrounded(run, card)
	local round = run and run.round
	if not round or not round.storm then return false end
	local st = L.StormById(round.storm)
	if not st then return false end
	if st.suit and card.s == st.suit then return true end
	if st.faces and L.IsFace(card) then return true end
	return false
end

---------------------------------------------------------------------------------------------------
-- Hand evaluation

-- Returns handType, scoringIndices (ascending, into `cards`), contains (set of hand types present).
function L.Evaluate(cards)
	local n = #cards
	if n == 0 then return nil end

	local byRank = {}
	for i, c in ipairs(cards) do
		byRank[c.r] = byRank[c.r] or {}
		table.insert(byRank[c.r], i)
	end
	local groups = {}
	for r, idx in pairs(byRank) do
		groups[#groups + 1] = { r = r, idx = idx }
	end
	table.sort(groups, function(a, b)
		if #a.idx ~= #b.idx then return #a.idx > #b.idx end
		return a.r > b.r
	end)

	local flush, straight = false, false
	if n == 5 then
		flush = true
		for i = 2, 5 do
			if cards[i].s ~= cards[1].s then flush = false break end
		end
		if #groups == 5 then
			local hi, second, lo = groups[1].r, groups[2].r, groups[5].r
			if hi - lo == 4 then
				straight = true
			elseif hi == 14 and second == 5 and lo == 2 then
				straight = true -- A-2-3-4-5
			end
		end
	end

	local c1 = #groups[1].idx
	local c2 = groups[2] and #groups[2].idx or 0
	local all = {}
	for i = 1, n do all[i] = i end

	local hand, scoring
	if straight and flush then
		hand, scoring = "STRAIGHT_FLUSH", all
	elseif c1 == 4 then
		hand, scoring = "FOUR", groups[1].idx
	elseif c1 == 3 and c2 >= 2 then
		hand, scoring = "FULL_HOUSE", all
	elseif flush then
		hand, scoring = "FLUSH", all
	elseif straight then
		hand, scoring = "STRAIGHT", all
	elseif c1 == 3 then
		hand, scoring = "THREE", groups[1].idx
	elseif c1 == 2 and c2 == 2 then
		scoring = {}
		for _, i in ipairs(groups[1].idx) do scoring[#scoring + 1] = i end
		for _, i in ipairs(groups[2].idx) do scoring[#scoring + 1] = i end
		hand = "TWO_PAIR"
	elseif c1 == 2 then
		hand, scoring = "PAIR", groups[1].idx
	else
		hand, scoring = "HIGH", { groups[1].idx[1] }
	end

	local copy = {}
	for i, v in ipairs(scoring) do copy[i] = v end
	table.sort(copy)

	local contains = {
		HIGH = true,
		PAIR = c1 >= 2,
		TWO_PAIR = c1 >= 2 and c2 >= 2,
		THREE = c1 >= 3,
		FOUR = c1 >= 4,
		FULL_HOUSE = c1 >= 3 and c2 >= 2,
		FLUSH = flush,
		STRAIGHT = straight,
		STRAIGHT_FLUSH = straight and flush,
	}
	return hand, copy, contains
end

function L.HandBase(run, hand)
	local info = L.HAND_INFO[hand]
	local lv = (run and run.levels and run.levels[hand]) or 1
	return info.chips + (lv - 1) * info.lvChips, info.mult + (lv - 1) * info.lvMult, lv
end

---------------------------------------------------------------------------------------------------
-- Scoring. The ctx handed to trinkets is transient and never saved. Every change to chips or mult
-- is also appended to ctx.steps, in order, so the window can replay the hand one beat at a time:
--   { kind = "card",     card = i, chips = n }            a scored card adding its chips
--   { kind = "grounded", card = i }                       a scored card the storm grounded
--   { kind = "trinket",  slot = k, id = ..., card = i?,   a trinket firing, on a card or the hand
--     chips = n?, mult = n?, xmult = x? }
-- Each step also carries chipsAfter and multAfter, the running totals once it has applied.

local function step(ctx, st)
	st.chipsAfter, st.multAfter = ctx.chips, ctx.mult
	ctx.steps[#ctx.steps + 1] = st
end

-- What trinkets call to change the score. Any of chips, mult and xmult may be nil.
function L.Add(ctx, inst, chips, mult, xmult)
	if chips then ctx.chips = ctx.chips + chips end
	if mult then ctx.mult = ctx.mult + mult end
	if xmult then ctx.mult = ctx.mult * xmult end
	ctx.fired[inst.id] = true
	step(ctx, { kind = "trinket", slot = ctx.slot, id = inst.id, card = ctx.cardIndex,
		chips = chips, mult = mult, xmult = xmult })
end

local function triggerAll(run, field, ctx, card)
	for k, inst in ipairs(run.trinkets) do
		local def = L.TRINKETS[inst.id]
		if def and def[field] then
			ctx.slot = k
			if card then def[field](ctx, inst, card) else def[field](ctx, inst) end
		end
	end
	ctx.slot = nil
end

function L.Score(run, cards)
	local hand, scoringIdx, contains = L.Evaluate(cards)
	local chips, mult = L.HandBase(run, hand)
	local ctx = {
		run = run, round = run.round, hand = hand, contains = contains, played = cards,
		scoring = {}, chips = chips, mult = mult, baseChips = chips, baseMult = mult,
		fired = {}, steps = {},
	}
	for _, i in ipairs(scoringIdx) do ctx.scoring[#ctx.scoring + 1] = cards[i] end

	for _, i in ipairs(scoringIdx) do
		local card = cards[i]
		ctx.cardIndex = i
		if L.IsGrounded(run, card) then
			step(ctx, { kind = "grounded", card = i })
		else
			local n = L.CardChips(card)
			ctx.chips = ctx.chips + n
			step(ctx, { kind = "card", card = i, chips = n })
			triggerAll(run, "onCard", ctx, card)
		end
	end
	ctx.cardIndex = nil
	triggerAll(run, "onHand", ctx)

	ctx.total = math.floor(ctx.chips * ctx.mult + 0.5)
	return ctx, scoringIdx
end

---------------------------------------------------------------------------------------------------
-- Run flow

function L.NewRun()
	local levels = {}
	for _, h in ipairs(L.HAND_TYPES) do levels[h] = 1 end
	local run = {
		version = L.RUN_VERSION,
		ante = 1,
		leg = 1,
		silver = L.START_SILVER,
		levels = levels,
		trinkets = {},
		deck = L.NewDeck(),
		discardsUsed = 0,
		legsCleared = 0,
		handsPlayed = 0,
		bestHand = 0,
		-- Counts for the end-of-run board.
		tally = { played = 0, discarded = 0, bought = 0, rerolls = 0, hands = {} },
		sortMode = "rank",
		-- Trinket ids the shop offered lately, oldest first, at most L.SHOP_MEMORY.
		recent = {},
		rerollCost = L.REROLL_BASE,
		phase = "play",
	}
	L.StartLeg(run)
	return run
end

function L.IsValidRun(run)
	return type(run) == "table" and run.version == L.RUN_VERSION and type(run.deck) == "table"
		and type(run.levels) == "table" and type(run.trinkets) == "table" and type(run.recent) == "table"
end

function L.Target(run)
	return math.floor(L.ANTE_BASE[run.ante] * L.LEGS[run.leg].scale)
end

function L.StartLeg(run)
	local legDef = L.LEGS[run.leg]
	local round = {
		target = L.Target(run),
		score = 0,
		hands = L.HANDS_PER_LEG,
		discards = L.DISCARDS_PER_LEG,
		hand = {},
		pile = {},
	}
	if legDef.storm then
		local st = L.STORMS[L.random(#L.STORMS)]
		round.storm = st.id
		if st.hands then round.hands = round.hands + st.hands end
		if st.noDiscards then round.discards = 0 end
	end
	for i, c in ipairs(run.deck) do round.pile[i] = copyCard(c) end
	L.Shuffle(round.pile)
	run.round = round
	run.shop = nil
	run.phase = "play"
	L.Draw(run)
end

function L.SortHand(run)
	local mode = run.sortMode
	table.sort(run.round.hand, function(a, b)
		if mode == "suit" then
			if a.s ~= b.s then return a.s < b.s end
			return a.r > b.r
		end
		if a.r ~= b.r then return a.r > b.r end
		return a.s < b.s
	end)
end

function L.Draw(run)
	local round = run.round
	while #round.hand < L.HAND_SIZE and #round.pile > 0 do
		table.insert(round.hand, table.remove(round.pile))
	end
	L.SortHand(run)
end

-- sel is a list of indices into run.round.hand.
function L.ValidSelection(run, sel)
	if type(sel) ~= "table" or #sel < 1 or #sel > L.MAX_SELECT then return false end
	local seen = {}
	for _, i in ipairs(sel) do
		if type(i) ~= "number" or i < 1 or i > #run.round.hand or seen[i] then return false end
		seen[i] = true
	end
	return true
end

local function takeSelected(round, sel)
	local sorted = {}
	for i, v in ipairs(sel) do sorted[i] = v end
	table.sort(sorted)
	local picked = {}
	for _, i in ipairs(sorted) do picked[#picked + 1] = round.hand[i] end
	for k = #sorted, 1, -1 do table.remove(round.hand, sorted[k]) end
	return picked
end

-- Cards chosen, in hand order, without removing them. For the live preview.
function L.Selected(run, sel)
	local sorted = {}
	for i, v in ipairs(sel) do sorted[i] = v end
	table.sort(sorted)
	local cards = {}
	for _, i in ipairs(sorted) do cards[#cards + 1] = run.round.hand[i] end
	return cards
end

local function endRun(run, won)
	run.phase = won and "won" or "lost"
	if L.onRunEnd then L.onRunEnd(run, won) end
end

local function clearLeg(run)
	local round = run.round
	local legDef = L.LEGS[run.leg]
	local interest = math.min(L.INTEREST_CAP, math.floor(run.silver / L.INTEREST_STEP))
	local payout = { leg = legDef.reward, hands = round.hands, interest = interest }
	payout.total = payout.leg + payout.hands + payout.interest
	run.silver = run.silver + payout.total
	run.lastPayout = payout
	run.legsCleared = run.legsCleared + 1

	if run.leg == #L.LEGS then
		if run.ante >= L.ANTES then
			endRun(run, true)
			return
		end
		run.ante = run.ante + 1
		run.leg = 1
	else
		run.leg = run.leg + 1
	end
	run.phase = "shop"
	run.rerollCost = L.REROLL_BASE
	L.RollShop(run)
end

-- Returns a result table, or nil and a reason.
function L.Play(run, sel)
	if run.phase ~= "play" then return nil, "No leg in progress." end
	local round = run.round
	if round.hands <= 0 then return nil, "No hands left." end
	if not L.ValidSelection(run, sel) then return nil, "Select one to five cards." end

	local cards = takeSelected(round, sel)
	local ctx, scoringIdx = L.Score(run, cards)
	round.hands = round.hands - 1
	round.score = round.score + ctx.total
	run.handsPlayed = run.handsPlayed + 1
	if ctx.total > run.bestHand then run.bestHand = ctx.total end
	run.tally.played = run.tally.played + #cards
	run.tally.hands[ctx.hand] = (run.tally.hands[ctx.hand] or 0) + 1

	local result = {
		hand = ctx.hand, chips = ctx.chips, mult = ctx.mult, total = ctx.total,
		baseChips = ctx.baseChips, baseMult = ctx.baseMult, level = run.levels[ctx.hand] or 1,
		cards = cards, scoringIdx = scoringIdx, fired = ctx.fired, steps = ctx.steps,
		scoreBefore = round.score - ctx.total,
	}
	if round.score >= round.target then
		result.cleared = true
		clearLeg(run)
	elseif round.hands <= 0 then
		endRun(run, false)
	else
		L.Draw(run)
	end
	return result
end

function L.Discard(run, sel)
	if run.phase ~= "play" then return nil, "No leg in progress." end
	local round = run.round
	if round.discards <= 0 then return nil, "No discards left." end
	if not L.ValidSelection(run, sel) then return nil, "Select one to five cards." end
	local cards = takeSelected(round, sel)
	round.discards = round.discards - 1
	run.discardsUsed = run.discardsUsed + 1
	run.tally.discarded = run.tally.discarded + #cards
	L.Draw(run)
	return cards
end

---------------------------------------------------------------------------------------------------
-- Trinkets and the shop

function L.HasTrinket(run, id)
	for _, inst in ipairs(run.trinkets) do
		if inst.id == id then return true end
	end
	return false
end

function L.SellValue(inst)
	local def = L.TRINKETS[inst.id]
	return math.max(1, math.floor((def and def.cost or 2) / 2))
end

function L.Weight(def)
	return L.RARITY_WEIGHT[def.rarity or "common"] or 1
end

-- Picks n ids from pool by weight, never two of one family.
local function pickWeighted(pool, n)
	local picked, families = {}, {}
	while #picked < n and #pool > 0 do
		local total = 0
		for _, id in ipairs(pool) do total = total + L.Weight(L.TRINKETS[id]) end
		local roll, at = L.random(total), #pool
		for i, id in ipairs(pool) do
			roll = roll - L.Weight(L.TRINKETS[id])
			if roll <= 0 then at = i break end
		end
		local id = table.remove(pool, at)
		local fam = L.TRINKETS[id].family
		if not (fam and families[fam]) then
			picked[#picked + 1] = id
			if fam then families[fam] = true end
		end
	end
	return picked
end

function L.RollShop(run)
	local recentIds, recentFams = {}, {}
	for _, id in ipairs(run.recent) do
		recentIds[id] = true
		local def = L.TRINKETS[id]
		if def and def.family then recentFams[def.family] = true end
	end
	local fresh, all = {}, {}
	for _, id in ipairs(L.TRINKET_ORDER) do
		local def = L.TRINKETS[id]
		if not L.HasTrinket(run, id) and L.IsAvailable(def) then
			all[#all + 1] = id
			if not recentIds[id] and not (def.family and recentFams[def.family]) then fresh[#fresh + 1] = id end
		end
	end
	-- Late in a run with a full memory the fresh pool can run short; then anything not owned will do.
	local picked = pickWeighted(#fresh >= L.SHOP_TRINKETS and fresh or all, L.SHOP_TRINKETS)
	local items = {}
	for _, id in ipairs(picked) do
		items[#items + 1] = { kind = "trinket", id = id, cost = L.TRINKETS[id].cost }
		table.insert(run.recent, id)
	end
	while #run.recent > L.SHOP_MEMORY do table.remove(run.recent, 1) end
	items[#items + 1] = { kind = "manual", hand = L.HAND_TYPES[L.random(#L.HAND_TYPES)], cost = L.MANUAL_COST }
	run.shop = { items = items }
end

function L.Reroll(run)
	if run.phase ~= "shop" then return false, "The shop is closed." end
	if run.silver < run.rerollCost then return false, "Not enough silver." end
	run.silver = run.silver - run.rerollCost
	run.rerollCost = run.rerollCost + 1
	run.tally.rerolls = run.tally.rerolls + 1
	L.RollShop(run)
	return true
end

function L.Buy(run, i)
	if run.phase ~= "shop" then return false, "The shop is closed." end
	local item = run.shop.items[i]
	if not item or item.sold then return false, "Nothing there." end
	if run.silver < item.cost then return false, "Not enough silver." end
	if item.kind == "trinket" then
		if #run.trinkets >= L.MAX_TRINKETS then
			return false, "Your trinket bag is full. Shift-click a trinket to sell it."
		end
		table.insert(run.trinkets, { id = item.id })
	else
		run.levels[item.hand] = (run.levels[item.hand] or 1) + 1
	end
	run.silver = run.silver - item.cost
	run.tally.bought = run.tally.bought + 1
	item.sold = true
	return true
end

function L.Sell(run, idx)
	if run.phase ~= "shop" and run.phase ~= "play" then return false end
	local inst = run.trinkets[idx]
	if not inst then return false end
	run.silver = run.silver + L.SellValue(inst)
	table.remove(run.trinkets, idx)
	return true
end

-- Takes the item at `from` out of a list and puts it back at `to`, shifting the ones between, the way
-- a dragged card or trinket lands. Returns false, changing nothing, for a place outside the list.
local function moveItem(list, from, to)
	if type(list) ~= "table" or type(from) ~= "number" or type(to) ~= "number" then return false end
	local n = #list
	if from < 1 or from > n or to < 1 or to > n or from % 1 ~= 0 or to % 1 ~= 0 then return false end
	if from ~= to then table.insert(list, to, table.remove(list, from)) end
	return true
end

-- Puts a hand card somewhere else in the hand. The order lasts until the next draw sorts the hand.
function L.MoveCard(run, from, to)
	if run.phase ~= "play" then return false end
	return moveItem(run.round.hand, from, to)
end

-- Puts a trinket in another slot. Trinkets fire in slot order, so this changes how a hand scores.
function L.MoveTrinket(run, from, to)
	if run.phase ~= "shop" and run.phase ~= "play" then return false end
	return moveItem(run.trinkets, from, to)
end

function L.LeaveShop(run)
	if run.phase ~= "shop" then return false end
	L.StartLeg(run)
	return true
end

-- Name shown for an upcoming or current leg.
-- The poker hand played most this run, and how many times (nil before the first hand).
function L.MostPlayed(run)
	local best, n
	for _, h in ipairs(L.HAND_TYPES) do
		local c = run.tally.hands[h]
		if c and (not n or c > n) then best, n = h, c end
	end
	return best, n
end

-- The token for the leg in play: the storm's own if there is one, else the leg's.
function L.LegIcon(run)
	local st = run.round and run.round.storm and L.StormById(run.round.storm)
	return st and st.icon or L.LEGS[run.leg].icon
end

function L.LegName(run)
	return L.LEGS[run.leg].name
end

return L
