-- Flight Deck tests. Run from the repository root with LuaJIT (Lua 5.1, the same dialect as WoW):
--     luajit tests/run_tests.lua
-- The rules tests load Logic.lua and Trinkets.lua bare. The client tests load every file the TOC
-- lists into a stub of the WoW API (tests/wow_stub.lua) and drive a flight through the events.

package.path = "./tests/?.lua;" .. package.path

local passed, failed = 0, 0
local current = ""

local function test(name, fn)
	current = name
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL  " .. name .. "\n      " .. tostring(err))
	end
end

local function eq(a, b, msg)
	if a ~= b then
		error((msg or "expected equal") .. ": got " .. tostring(a) .. ", expected " .. tostring(b), 2)
	end
end

local function truthy(v, msg)
	if not v then error(msg or "expected true", 2) end
end

-- Park-Miller, so every run of the suite deals the same cards.
local function seeded(seed)
	local state = seed
	return function(n)
		state = (state * 16807) % 2147483647
		return (state % n) + 1
	end
end

local function loadRules()
	local ns = {}
	assert(loadfile("FlightDeck/Logic.lua"))("FlightDeck", ns)
	assert(loadfile("FlightDeck/Trinkets.lua"))("FlightDeck", ns)
	ns.Logic.random = seeded(12345)
	return ns.Logic, ns
end

local function C(spec)
	-- "AS" ace of spades, "TH" ten of hearts, "2C", "KD"
	local ranks = { T = 10, J = 11, Q = 12, K = 13, A = 14 }
	local suits = { S = 1, H = 2, C = 3, D = 4 }
	local r = ranks[spec:sub(1, 1)] or tonumber(spec:sub(1, 1))
	return { r = r, s = suits[spec:sub(2, 2)] }
end

local function hand(...)
	local t = {}
	for i, s in ipairs({ ... }) do t[i] = C(s) end
	return t
end

---------------------------------------------------------------------------------------------------
-- Hand evaluation

do
	local L = loadRules()
	local cases = {
		{ { "AS" }, "HIGH", 1 },
		{ { "2S", "9H", "KD" }, "HIGH", 1 },
		{ { "9S", "9H" }, "PAIR", 2 },
		{ { "9S", "9H", "4C", "4D", "KS" }, "TWO_PAIR", 4 },
		{ { "7S", "7H", "7C" }, "THREE", 3 },
		{ { "5S", "6H", "7C", "8D", "9S" }, "STRAIGHT", 5 },
		{ { "AS", "2H", "3C", "4D", "5S" }, "STRAIGHT", 5 },
		{ { "TS", "JH", "QC", "KD", "AS" }, "STRAIGHT", 5 },
		{ { "2H", "7H", "9H", "JH", "KH" }, "FLUSH", 5 },
		{ { "QS", "QH", "QC", "4D", "4S" }, "FULL_HOUSE", 5 },
		{ { "8S", "8H", "8C", "8D", "2S" }, "FOUR", 4 },
		{ { "5D", "6D", "7D", "8D", "9D" }, "STRAIGHT_FLUSH", 5 },
	}
	for _, c in ipairs(cases) do
		test("evaluate " .. table.concat(c[1], " ") .. " is " .. c[2], function()
			local h, scoring = L.Evaluate(hand(unpack(c[1])))
			eq(h, c[2], "hand type")
			eq(#scoring, c[3], "scoring cards")
		end)
	end

	test("a wrapped run Q-K-A-2-3 is not a straight", function()
		eq(L.Evaluate(hand("QS", "KH", "AC", "2D", "3S")), "HIGH")
	end)

	test("four cards of one suit are not a flush", function()
		eq(L.Evaluate(hand("2H", "7H", "9H", "JH")), "HIGH")
	end)

	test("high card scores only the highest card", function()
		local cards = hand("2S", "KD", "9H")
		local _, scoring = L.Evaluate(cards)
		eq(cards[scoring[1]].r, 13)
	end)

	test("a pair played with kickers scores only the pair", function()
		local cards = hand("9S", "3D", "9H", "KC")
		local _, scoring = L.Evaluate(cards)
		eq(#scoring, 2)
		eq(cards[scoring[1]].r, 9)
		eq(cards[scoring[2]].r, 9)
	end)

	test("contains reports the smaller hands inside a full house", function()
		local _, _, contains = L.Evaluate(hand("QS", "QH", "QC", "4D", "4S"))
		truthy(contains.PAIR and contains.TWO_PAIR and contains.THREE and contains.FULL_HOUSE)
		truthy(not contains.FLUSH and not contains.STRAIGHT and not contains.FOUR)
	end)
end

---------------------------------------------------------------------------------------------------
-- Scoring

do
	local L = loadRules()

	local function fresh()
		local run = L.NewRun()
		run.round.storm = nil
		return run
	end

	test("pair of kings scores (10 + 10 + 10) x 2", function()
		local ctx = L.Score(fresh(), hand("KS", "KH", "3C"))
		eq(ctx.chips, 30)
		eq(ctx.mult, 2)
		eq(ctx.total, 60)
	end)

	test("aces count eleven chips", function()
		eq(L.Score(fresh(), hand("AS")).chips, 16)
	end)

	test("a tome levels the hand base", function()
		local run = fresh()
		run.levels.PAIR = 3
		local chips, mult, lv = L.HandBase(run, "PAIR")
		eq(chips, 40)
		eq(mult, 4)
		eq(lv, 3)
	end)

	test("a storm grounds its suit: no chips, no trinket trigger", function()
		local run = fresh()
		run.round.storm = "crimson"
		run.trinkets = { { id = "ruby_pendant" } }
		local ctx = L.Score(run, hand("9H", "9S"))
		eq(ctx.hand, "PAIR")
		eq(ctx.chips, 19, "only the spade scores")
		eq(ctx.mult, 2, "the grounded heart does not trigger the pendant")
	end)

	test("turbulence grounds face cards", function()
		local run = fresh()
		run.round.storm = "turbulence"
		truthy(L.IsGrounded(run, C("QS")))
		truthy(not L.IsGrounded(run, C("AS")))
	end)

	test("additive trinkets apply before multipliers in slot order", function()
		local run = fresh()
		run.trinkets = { { id = "lucky_copper" }, { id = "black_lotus" } }
		local ctx = L.Score(run, hand("KS", "KH"))
		eq(ctx.mult, 12, "(2 + 4) x 2")
		run.trinkets = { { id = "black_lotus" }, { id = "lucky_copper" } }
		eq(L.Score(run, hand("KS", "KH")).mult, 8, "2 x 2 + 4")
	end)

	test("suit gems fire per scored card", function()
		local run = fresh()
		run.trinkets = { { id = "ruby_pendant" } }
		local ctx = L.Score(run, hand("2H", "7H", "9H", "JH", "KH"))
		eq(ctx.mult, 4 + 15)
		truthy(ctx.fired.ruby_pendant)
	end)

	test("scoring steps replay the hand in order and end on the totals", function()
		local run = fresh()
		run.round.storm = "turbulence"
		run.trinkets = { { id = "thorium_gauntlets" }, { id = "lucky_copper" } }
		local ctx = L.Score(run, hand("KS", "KH", "7C", "7D", "2S"))
		local kinds = {}
		for _, st in ipairs(ctx.steps) do kinds[#kinds + 1] = st.kind end
		eq(table.concat(kinds, " "), "grounded grounded card card trinket")
		local last = ctx.steps[#ctx.steps]
		eq(last.slot, 2)
		eq(last.mult, 4)
		eq(last.chipsAfter, ctx.chips)
		eq(last.multAfter, ctx.mult)
		eq(ctx.steps[3].chips, 7)
	end)

	test("a trinket firing on a card names the card", function()
		local run = fresh()
		run.trinkets = { { id = "elixir_of_giants" } }
		local ctx = L.Score(run, hand("AS", "AH"))
		eq(#ctx.steps, 4)
		eq(ctx.steps[2].kind, "trinket")
		eq(ctx.steps[2].card, 1)
		eq(ctx.steps[2].chips, 20)
		eq(ctx.steps[2].mult, 4)
		eq(ctx.steps[2].slot, 1)
	end)

	test("the whistle only doubles the last hand", function()
		local run = fresh()
		run.trinkets = { { id = "flight_masters_whistle" } }
		run.round.hands = 2
		eq(L.Score(run, hand("KS", "KH")).mult, 2)
		run.round.hands = 1
		eq(L.Score(run, hand("KS", "KH")).mult, 4)
	end)

	test("each suit gem pays its own way", function()
		local run = fresh()
		local base = L.Score(run, hand("2D", "7D", "9D", "JD", "KD"))
		run.trinkets = { { id = "topaz_band" } }
		local ctx = L.Score(run, hand("2D", "7D", "9D", "JD", "KD"))
		eq(ctx.chips - base.chips, 150, "+30 Chips a Diamond")
		eq(ctx.mult, base.mult)

		run.trinkets = { { id = "jade_idol" } }
		eq(L.Score(run, hand("KC", "KH")).mult, 2, "one Club is not enough")
		eq(L.Score(run, hand("KC", "KH", "QC", "QH")).mult, 3, "two Clubs: x1.5")
		run.round.storm = "thorn"
		eq(L.Score(run, hand("KC", "KH", "QC", "QH")).mult, 2, "grounded Clubs do not count")
		run.round.storm = nil

		run.trinkets = { { id = "shadowgem_shard" } }
		run.round.hand = hand("2S", "9S", "4H", "QS")
		eq(L.Score(run, hand("KC", "KH")).mult, 2 + 12, "three Spades held")
		run.round.hand = {}
		eq(L.Score(run, hand("KC", "KH")).mult, 2, "none held")
	end)

	test("Arcane Focus gives +12 Mult to three cards or fewer", function()
		local run = fresh()
		run.trinkets = { { id = "arcane_focus" } }
		eq(L.Score(run, hand("KS", "KH", "3C")).mult, 14)
		eq(L.Score(run, hand("KS", "KH", "3C", "5D")).mult, 2)
	end)

	test("Kobold Candle lights up the low cards", function()
		local run = fresh()
		run.trinkets = { { id = "kobold_candle" } }
		eq(L.Score(run, hand("5S", "5H", "6C")).mult, 2 + 8, "two fives score, the six is a kicker")
		eq(L.Score(run, hand("KS", "KH")).mult, 2)
	end)

	test("Reserve Rations pays for the discards still in hand", function()
		local run = fresh()
		run.trinkets = { { id = "reserve_rations" } }
		run.round.discards = 3
		eq(L.Score(run, hand("KS", "KH")).mult, 2 + 9)
		run.round.discards = 0
		eq(L.Score(run, hand("KS", "KH")).mult, 2)
	end)

	test("Traveler's Pack pays for empty slots", function()
		local run = fresh()
		run.trinkets = { { id = "travelers_pack" } }
		eq(L.Score(run, hand("KS", "KH")).mult, 2 + 5 * (L.MAX_TRINKETS - 1))
		eq(L.TRINKETS.travelers_pack.current(run), "+20 Mult")
		run.trinkets = { { id = "travelers_pack" }, { id = "kodo_hide_cloak" }, { id = "travel_log" },
			{ id = "goblin_ledger" }, { id = "gnomish_gearbox" } }
		truthy(not L.Score(run, hand("KS", "KH")).fired.travelers_pack, "a full bag pays nothing")
	end)

	test("Gladiator's Medallion grows with every hand played", function()
		local run = fresh()
		run.trinkets = { { id = "gladiators_medallion" } }
		local plain = L.Score(fresh(), hand("KS", "KH")).chips
		run.handsPlayed = 10
		eq(L.Score(run, hand("KS", "KH")).chips - plain, 40)
		eq(L.TRINKETS.gladiators_medallion.current(run), "+40 Chips")
	end)

	test("the Hearthstone only doubles the first hand of a leg", function()
		local run = fresh()
		run.trinkets = { { id = "hearthstone" } }
		eq(L.Score(run, hand("KS", "KH")).mult, 4)
		run.round.score = 60
		eq(L.Score(run, hand("KS", "KH")).mult, 2)
	end)

	test("the Scrying Mirror copies the trinket to its right", function()
		local run = fresh()
		run.trinkets = { { id = "scrying_mirror" }, { id = "lucky_copper" } }
		local ctx = L.Score(run, hand("KS", "KH"))
		eq(ctx.mult, 2 + 4 + 4)
		truthy(ctx.fired.scrying_mirror and ctx.fired.lucky_copper)
		eq(ctx.steps[#ctx.steps - 1].slot, 1, "the copy fires from the mirror's slot")
		eq(L.TRINKETS.scrying_mirror.current(run), "copying Lucky Copper")

		run.trinkets = { { id = "scrying_mirror" }, { id = "ruby_pendant" } }
		eq(L.Score(run, hand("KH", "QH")).mult, 1 + 3 + 3, "high card: the one scored Heart, twice")

		run.trinkets = { { id = "lucky_copper" }, { id = "scrying_mirror" } }
		eq(L.Score(run, hand("KS", "KH")).mult, 2 + 4, "nothing to its right")
		eq(L.TRINKETS.scrying_mirror.current(run), "nothing to copy")
	end)

	for _, id in ipairs(L.TRINKET_ORDER) do
		test("trinket " .. id .. " is complete and scores without error", function()
			local def = L.TRINKETS[id]
			truthy(def.name and def.text and def.icon and def.cost, "name, text, icon, cost")
			truthy(def.onCard or def.onHand, "has an effect")
			truthy(L.RARITY_WEIGHT[def.rarity or "common"], "a known rarity")
			local run = fresh()
			run.trinkets = { { id = id } }
			run.silver = 12
			run.discardsUsed = 6
			run.legsCleared = 4
			run.round.discards = 0
			run.round.hands = 1
			for _, cards in ipairs({ hand("AS", "AH", "AC", "KD", "KS"), hand("5S", "6H", "7C", "8D", "9S"),
				hand("2H", "7H", "9H", "JH", "KH"), hand("QS"), hand("2C", "2D", "2S") }) do
				local ctx = L.Score(run, cards)
				truthy(ctx.total >= 0)
			end
			if def.current then truthy(type(def.current(run)) == "string") end
		end)
	end
end

---------------------------------------------------------------------------------------------------
-- Run flow

do
	local L = loadRules()

	test("a new run deals a full hand from a full deck", function()
		local run = L.NewRun()
		eq(run.phase, "play")
		eq(#run.round.hand, L.HAND_SIZE)
		eq(#run.round.pile, 52 - L.HAND_SIZE)
		eq(run.round.target, 300)
	end)

	test("selections must be one to five distinct cards in the hand", function()
		local run = L.NewRun()
		truthy(not L.ValidSelection(run, {}))
		truthy(not L.ValidSelection(run, { 1, 1 }))
		truthy(not L.ValidSelection(run, { 9 }))
		truthy(not L.ValidSelection(run, { 1, 2, 3, 4, 5, 6 }))
		truthy(L.ValidSelection(run, { 1, 3, 5 }))
	end)

	test("discarding refills the hand and spends a discard", function()
		local run = L.NewRun()
		run.round.storm, run.round.discards = nil, 3
		local cards = L.Discard(run, { 1, 2 })
		eq(#cards, 2)
		eq(#run.round.hand, L.HAND_SIZE)
		eq(run.round.discards, 2)
		eq(run.discardsUsed, 1)
	end)

	test("no discards left refuses", function()
		local run = L.NewRun()
		run.round.discards = 0
		local cards, err = L.Discard(run, { 1 })
		eq(cards, nil)
		truthy(err)
	end)

	test("reaching the target pays out and opens the shop", function()
		local run = L.NewRun()
		run.round.target = 1
		local result = L.Play(run, { 1 })
		truthy(result.cleared)
		eq(run.phase, "shop")
		eq(run.leg, 2)
		-- leg reward 3, three unused hands, no interest on 4 silver
		eq(run.lastPayout.total, 6)
		eq(run.silver, 10)
		eq(#run.shop.items, L.SHOP_TRINKETS + 1)
	end)

	test("running out of hands below target loses", function()
		local ended
		L.onRunEnd = function(_, won) ended = won end
		local run = L.NewRun()
		run.round.target = 10 ^ 9
		for _ = 1, run.round.hands do L.Play(run, { 1 }) end
		eq(run.phase, "lost")
		eq(ended, false)
		L.onRunEnd = nil
	end)

	test("clearing the third leg advances the ante", function()
		local run = L.NewRun()
		run.leg = 3
		L.StartLeg(run)
		truthy(run.round.storm, "the third leg is a storm")
		run.round.target = 1
		L.Play(run, { 1 })
		eq(run.ante, 2)
		eq(run.leg, 1)
	end)

	test("clearing the last storm wins the run", function()
		local won
		L.onRunEnd = function(_, w) won = w end
		local run = L.NewRun()
		run.ante, run.leg = L.ANTES, 3
		L.StartLeg(run)
		run.round.target = 1
		L.Play(run, { 1 })
		eq(run.phase, "won")
		eq(won, true)
		L.onRunEnd = nil
	end)

	test("interest is one silver per five, capped", function()
		local run = L.NewRun()
		run.silver = 100
		run.round.target = 1
		L.Play(run, { 1 })
		eq(run.lastPayout.interest, L.INTEREST_CAP)
	end)

	test("buying a trinket and a manual, then selling", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		run.silver = 100
		local items = run.shop.items
		truthy(L.Buy(run, 1))
		eq(#run.trinkets, 1)
		eq(run.trinkets[1].id, items[1].id)
		truthy(not L.Buy(run, 1), "cannot buy a sold slot twice")
		local manual = items[#items]
		local before = run.levels[manual.hand]
		truthy(L.Buy(run, #items))
		eq(run.levels[manual.hand], before + 1)
		local silver = run.silver
		truthy(L.Sell(run, 1))
		eq(#run.trinkets, 0)
		truthy(run.silver > silver)
	end)

	test("moving a card or a trinket shifts the ones between and keeps the rest", function()
		local run = L.NewRun()
		local h = run.round.hand
		local a, b, c, last = h[1], h[2], h[3], h[#h]
		truthy(L.MoveCard(run, 1, 3))
		eq(h[1], b) eq(h[2], c) eq(h[3], a, "the first card is now third")
		truthy(L.MoveCard(run, #h, 1))
		eq(h[1], last, "the last card is now first")
		eq(#h, L.HAND_SIZE, "no card gained or lost")
		truthy(L.MoveCard(run, 2, 2), "a move to the same place is allowed and changes nothing")
		truthy(not L.MoveCard(run, 0, 1), "no place 0")
		truthy(not L.MoveCard(run, 1, #h + 1), "no place past the end")
		truthy(not L.MoveCard(run, 1.5, 2), "places are whole")

		run.trinkets = { { id = "lucky_copper" }, { id = "ruby_pendant" }, { id = "topaz_band" } }
		truthy(L.MoveTrinket(run, 3, 1))
		eq(run.trinkets[1].id, "topaz_band")
		eq(run.trinkets[2].id, "lucky_copper")
		eq(run.trinkets[3].id, "ruby_pendant")
		truthy(not L.MoveTrinket(run, 1, 4), "no empty slot to move into")
		run.phase = "over"
		truthy(not L.MoveTrinket(run, 1, 2), "nothing moves once the run is over")
		truthy(not L.MoveCard(run, 1, 2))
	end)

	test("the trinkets' order changes the score once moved", function()
		local run = L.NewRun()
		-- Two pair with two Clubs: the Lucky Copper's +4 Mult counts for more before the Jade Idol's
		-- x1.5 than after it.
		local cards = hand("AH", "AC", "KC", "KD", "9S")
		local function score()
			return L.Score(run, cards).total
		end
		run.trinkets = { { id = "jade_idol" }, { id = "lucky_copper" } }
		local before = score()
		truthy(L.MoveTrinket(run, 2, 1))
		eq(run.trinkets[1].id, "lucky_copper")
		truthy(score() > before, "the same hand scores more with the +Mult first")
	end)

	test("the shop never offers a trinket already owned", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		for i = 1, 4 do run.trinkets[i] = { id = L.TRINKET_ORDER[i] } end
		for _ = 1, 50 do
			L.RollShop(run)
			for _, item in ipairs(run.shop.items) do
				if item.kind == "trinket" then truthy(not L.HasTrinket(run, item.id), item.id) end
			end
		end
	end)

	test("the shop does not offer what it offered in the last few rolls", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		local history = {}
		for roll = 1, 200 do
			L.RollShop(run)
			local ids = {}
			for _, item in ipairs(run.shop.items) do
				if item.kind == "trinket" then
					ids[#ids + 1] = item.id
					for back = 1, L.SHOP_MEMORY / L.SHOP_TRINKETS do
						local before = history[roll - back]
						truthy(not (before and before[item.id]), item.id .. " came back " .. back .. " roll(s) later")
					end
				end
			end
			eq(#ids, L.SHOP_TRINKETS)
			local set = {}
			for _, id in ipairs(ids) do set[id] = true end
			history[roll] = set
			truthy(#run.recent <= L.SHOP_MEMORY)
		end
	end)

	test("two suit gems never share a shelf, and one keeps the others away for a while", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		local lastGem
		for roll = 1, 300 do
			L.RollShop(run)
			local gems = 0
			for _, item in ipairs(run.shop.items) do
				if item.kind == "trinket" and L.TRINKETS[item.id].family == "gem" then
					gems = gems + 1
					truthy(not lastGem or roll - lastGem > L.SHOP_MEMORY / L.SHOP_TRINKETS, "a gem too soon after another")
					lastGem = roll
				end
			end
			truthy(gems <= 1)
		end
	end)

	test("rare trinkets turn up less often than common ones", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		local seen = { common = 0, uncommon = 0, rare = 0 }
		local kinds = { common = 0, uncommon = 0, rare = 0 }
		for _, id in ipairs(L.TRINKET_ORDER) do
			local def = L.TRINKETS[id]
			if L.IsAvailable(def) then kinds[def.rarity or "common"] = kinds[def.rarity or "common"] + 1 end
		end
		for _ = 1, 2000 do
			L.RollShop(run)
			for _, item in ipairs(run.shop.items) do
				if item.kind == "trinket" then
					local r = L.TRINKETS[item.id].rarity or "common"
					seen[r] = seen[r] + 1
				end
			end
		end
		local common, rare = seen.common / kinds.common, seen.rare / kinds.rare
		truthy(rare < common * 0.75, "each rare " .. rare .. " vs each common " .. common)
	end)

	test("a Legacy trinket stays out of the shop until unlocked", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		local def = L.TRINKETS.cartographers_spyglass
		eq(def.legacy[1], 62353, "Explore Eastern Kingdoms")
		eq(def.legacy[2], 62355, "Explore Kalimdor")
		local function offered()
			for _ = 1, 200 do
				L.RollShop(run)
				for _, item in ipairs(run.shop.items) do
					if item.id == "cartographers_spyglass" then return true end
				end
			end
			return false
		end
		truthy(not offered(), "locked with no hook")
		L.isUnlocked = function() return false end
		truthy(not offered(), "locked when the game says no")
		L.isUnlocked = function(d) return d == def end
		truthy(offered(), "offered once unlocked")
		L.isUnlocked = nil
	end)

	test("Cartographer's Spyglass gives +4 Mult per suit scored", function()
		local run = L.NewRun()
		run.round.storm = nil
		run.trinkets = { { id = "cartographers_spyglass" } }
		local base = L.Score(run, hand("AS", "AH", "AC", "KD", "KS"))
		run.trinkets = {}
		local plain = L.Score(run, hand("AS", "AH", "AC", "KD", "KS"))
		eq(base.mult - plain.mult, 16, "four suits")
		local flush = L.Score(run, hand("2H", "7H", "9H", "JH", "KH")).mult
		run.trinkets = { { id = "cartographers_spyglass" } }
		eq(L.Score(run, hand("2H", "7H", "9H", "JH", "KH")).mult - flush, 4, "a flush is one suit")
	end)

	test("a full bag refuses another trinket", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		run.silver = 100
		for i = 1, L.MAX_TRINKETS do run.trinkets[i] = { id = L.TRINKET_ORDER[i + 5] } end
		local ok, err = L.Buy(run, 1)
		truthy(not ok)
		truthy(err:find("full"))
	end)

	test("reroll costs silver and rises by one", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		run.silver = 20
		truthy(L.Reroll(run))
		eq(run.silver, 20 - L.REROLL_BASE)
		eq(run.rerollCost, L.REROLL_BASE + 1)
	end)

	test("leaving the shop deals the next leg", function()
		local run = L.NewRun()
		run.round.target = 1
		L.Play(run, { 1 })
		truthy(L.LeaveShop(run))
		eq(run.phase, "play")
		eq(run.round.target, 450)
		eq(#run.round.hand, L.HAND_SIZE)
	end)

	-- SavedVariables writes every reachable table; a shared reference would be written twice and
	-- come back as two tables, and a function would not be written at all.
	local function checkSaveable(t, seen, path)
		seen = seen or {}
		path = path or "run"
		if seen[t] then error("shared table at " .. path) end
		seen[t] = true
		for k, v in pairs(t) do
			local tv = type(v)
			if tv == "table" then
				checkSaveable(v, seen, path .. "." .. tostring(k))
			elseif tv ~= "number" and tv ~= "string" and tv ~= "boolean" then
				error(tv .. " at " .. path .. "." .. tostring(k))
			end
		end
	end

	test("a run is plain data throughout play and shopping", function()
		local run = L.NewRun()
		checkSaveable(run)
		L.Discard(run, { 1, 2 })
		run.round.target = 1
		L.Play(run, { 1, 2 })
		run.silver = 50
		L.Buy(run, 1)
		L.Buy(run, 3)
		checkSaveable(run)
		L.LeaveShop(run)
		checkSaveable(run)
	end)

	-- The best-scoring selection of one to five cards from the hand, by brute force.
	local function bestPlay(run)
		local hand = run.round.hand
		local best, bestSel = -1, { 1 }
		local n = #hand
		for mask = 1, 2 ^ n - 1 do
			local sel, m, i = {}, mask, 1
			while m > 0 do
				if m % 2 == 1 then sel[#sel + 1] = i end
				m, i = math.floor(m / 2), i + 1
			end
			if #sel <= L.MAX_SELECT then
				local total = L.Score(run, L.Selected(run, sel)).total
				if total > best then best, bestSel = total, sel end
			end
		end
		return bestSel, best
	end

	-- Whole runs, start to finish, by a greedy player that plays its best hand and discards
	-- the rest when that hand is weak. Shakes out anything the cases above miss and gives a
	-- rough read on the difficulty curve.
	test("three hundred greedy runs finish without error", function()
		local rnd = seeded(777)
		local wins, deepest, antes = 0, 0, {}
		for _ = 1, 300 do
			local run = L.NewRun()
			local steps = 0
			while run.phase == "play" or run.phase == "shop" do
				steps = steps + 1
				assert(steps < 5000, "run did not end")
				if run.phase == "play" then
					local round = run.round
					eq(#run.deck, 52)
					truthy(#round.hand + #round.pile <= 52)
					local sel, total = bestPlay(run)
					local need = (round.target - round.score) / round.hands
					if total < need and round.discards > 0 and #round.pile > 0 then
						local keep, discard = {}, {}
						for _, i in ipairs(sel) do keep[i] = true end
						for i = 1, #round.hand do
							if not keep[i] and #discard < L.MAX_SELECT then discard[#discard + 1] = i end
						end
						if #discard == 0 then discard = { sel[1] } end
						assert(L.Discard(run, discard))
					else
						assert(L.Play(run, sel))
					end
				else
					for i = 1, #run.shop.items do L.Buy(run, i) end
					if #run.trinkets >= L.MAX_TRINKETS and rnd(3) == 1 then L.Sell(run, rnd(#run.trinkets)) end
					L.LeaveShop(run)
				end
			end
			if run.phase == "won" then wins = wins + 1 end
			if run.ante > deepest then deepest = run.ante end
			antes[run.ante] = (antes[run.ante] or 0) + 1
			checkSaveable(run)
		end
		local spread = {}
		for a = 1, L.ANTES do spread[#spread + 1] = a .. ":" .. (antes[a] or 0) end
		print("      greedy runs ended at ante  " .. table.concat(spread, "  ") .. "   wins " .. wins)
		truthy(deepest >= 2, "a greedy player should clear ante 1")
	end)
end

---------------------------------------------------------------------------------------------------
-- The client: every TOC file loaded into a WoW API stub, then a flight

do
	local wow = require("wow_stub")

	local function loadAddon()
		wow.reset()
		local ns = {}
		for line in io.lines("FlightDeck/FlightDeck.toc") do
			if line:match("%.lua$") then
				assert(loadfile("FlightDeck/" .. line))("FlightDeck", ns)
			end
		end
		wow.fire("ADDON_LOADED", "FlightDeck")
		wow.fire("PLAYER_ENTERING_WORLD")
		wow.runTimers()
		return ns
	end

	test("the TOC lists every Lua file in the addon", function()
		local listed = {}
		for line in io.lines("FlightDeck/FlightDeck.toc") do
			if line:match("%.lua$") then listed[line] = true end
		end
		for _, f in ipairs({ "Logic.lua", "Trinkets.lua", "Anim.lua", "Fire.lua", "UI.lua", "Core.lua", "Minimap.lua" }) do
			truthy(listed[f], f)
		end
	end)

	test("the TOC carries the CurseForge project ID the packager uploads to", function()
		local id
		for line in io.lines("FlightDeck/FlightDeck.toc") do
			id = id or line:match("^## X%-Curse%-Project%-ID: (%d+)$")
		end
		eq(id, "1842458")
	end)

	test("the suit textures exist", function()
		for _, s in ipairs({ "spade", "heart", "club", "diamond", "spade_low", "heart_low", "club_low", "diamond_low", "flame", "glow", "card_face", "card_edge" }) do
			local f = io.open("FlightDeck/Media/" .. s .. ".tga", "rb")
			truthy(f, s)
			f:close()
		end
	end)

	test("the AddOns list icon is the CurseForge avatar, a 64x64 32-bit TGA in Media", function()
		local icon
		for line in io.lines("FlightDeck/FlightDeck.toc") do
			icon = icon or line:match("^## IconTexture: (.+)$")
		end
		eq(icon, "Interface\\AddOns\\FlightDeck\\Media\\icon")
		local f = assert(io.open("FlightDeck/Media/icon.tga", "rb"))
		local h = f:read(18)
		f:close()
		eq(h:byte(13) + h:byte(14) * 256, 64, "width")
		eq(h:byte(15) + h:byte(16) * 256, 64, "height")
		eq(h:byte(17), 32, "bits per pixel")
	end)

	test("the options page has a minimap checkbox that starts off, and no button is made", function()
		loadAddon()
		eq(#wow.settings.categories, 1)
		eq(wow.settings.categories[1].name, "Flight Deck")
		local setting = wow.settings.checkboxes[1].setting
		eq(setting.name, "Show minimap button")
		eq(setting.default, false)
		eq(setting:GetValue(), false)
		eq(FlightDeckMinimapButton, nil)
		truthy(io.open("FlightDeck/Media/minimap.tga", "rb"), "the button's icon")
	end)

	test("ticking the box shows the minimap button, and left-click opens and closes the deck", function()
		local ns = loadAddon()
		wow.settings.checkboxes[1].setting:SetValue(true)
		local b = FlightDeckMinimapButton
		truthy(b:IsShown())
		truthy(FlightDeckDB.minimap.show, "saved")
		eq(b._parent, Minimap)
		local p = b._point
		truthy(math.abs(p[4] - math.cos(math.rad(225)) * 75) < 0.01 and math.abs(p[5] - math.sin(math.rad(225)) * 75) < 0.01, "at 225 degrees")
		local shown = ns.UI.IsShown()
		b._scripts.OnClick(b, "LeftButton")
		eq(ns.UI.IsShown(), not shown, "left-click toggles the deck")
		b._scripts.OnClick(b, "RightButton")
		eq(wow.settings.opened, "Flight Deck")
		wow.settings.checkboxes[1].setting:SetValue(false)
		truthy(not b:IsShown())
	end)

	test("the game's Legacy achievements unlock the Spyglass", function()
		local ns = loadAddon()
		local L = ns.Logic
		local def = L.TRINKETS.cartographers_spyglass
		truthy(not L.IsAvailable(def), "locked on a fresh account")
		wow.achievements[62355] = true
		truthy(L.IsAvailable(def), "Explore Kalimdor opens it")
		wow.achievements = { [62353] = true }
		truthy(L.IsAvailable(def), "Explore Eastern Kingdoms opens it")
		truthy(L.IsAvailable(L.TRINKETS.lucky_copper), "ordinary trinkets need nothing")
	end)

	test("earning the achievement says so in chat, once", function()
		local ns = loadAddon()
		wow.chat = {}
		wow.achievements[62353] = true
		wow.fire("ACHIEVEMENT_EARNED", 62353, false)
		eq(#wow.chat, 1)
		truthy(wow.chat[1]:find("Cartographer's Spyglass"), wow.chat[1])
		wow.achievements[62355] = true
		wow.fire("ACHIEVEMENT_EARNED", 62355, false)
		eq(#wow.chat, 1, "the second one opens nothing new")
		wow.fire("ACHIEVEMENT_EARNED", 6, false)
		eq(#wow.chat, 1, "other achievements are ignored")
	end)

	test("a Legacy trinket's tooltip names its unlock", function()
		local ns = loadAddon()
		local r = ns.Core.GetRun()
		r.trinkets = { { id = "cartographers_spyglass" } }
		wow.onTaxi = true
		ns.UI.Show()
		wow.runTimers()
		local f = FlightDeckFrame
		local slot = f.trinketSlots and f.trinketSlots[1]
		truthy(slot, "trinket slot")
		local lines = {}
		GameTooltip.AddLine = function(_, text) lines[#lines + 1] = tostring(text) end
		slot._scripts.OnEnter(slot)
		local found = false
		for _, line in ipairs(lines) do
			if line:find("Explore Eastern Kingdoms or Explore Kalimdor", 1, true) then found = true end
		end
		truthy(found, "unlock line")
	end)

	test("taking a flight opens the deck and landing closes it", function()
		local ns = loadAddon()
		truthy(not ns.UI.IsShown(), "closed on the ground")
		wow.onTaxi = true
		wow.fire("PLAYER_CONTROL_LOST")
		wow.runTimers()
		truthy(ns.UI.IsShown(), "open in flight")
		eq(FlightDeckDB.stats.flights, 1)
		wow.onTaxi = false
		wow.fire("PLAYER_CONTROL_GAINED")
		wow.runTimers()
		truthy(not ns.UI.IsShown(), "closed after landing")
		truthy(FlightDeckDB.run, "the run is kept")
	end)

	test("a stun is not a flight", function()
		local ns = loadAddon()
		wow.onTaxi = false
		wow.fire("PLAYER_CONTROL_LOST")
		wow.runTimers()
		truthy(not ns.UI.IsShown())
	end)

	test("a /reload mid-flight reopens the deck", function()
		wow.reset()
		wow.onTaxi = true
		local ns = {}
		for line in io.lines("FlightDeck/FlightDeck.toc") do
			if line:match("%.lua$") then assert(loadfile("FlightDeck/" .. line))("FlightDeck", ns) end
		end
		wow.fire("ADDON_LOADED", "FlightDeck")
		wow.fire("PLAYER_ENTERING_WORLD")
		wow.runTimers()
		truthy(ns.UI.IsShown())
	end)

	test("open on takeoff can be switched off", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("auto")
		eq(FlightDeckDB.settings.autoOpen, false)
		wow.onTaxi = true
		wow.fire("PLAYER_CONTROL_LOST")
		wow.runTimers()
		truthy(not ns.UI.IsShown())
	end)

	local function handFramesOk(ns, run)
		for _, card in ipairs(run.round.hand) do
			local b = ns.UI.CardFrame(card)
			truthy(b, "every hand card has a frame")
			truthy(b:IsShown(), "and it is shown")
			truthy(b.faceUp, "face up once dealt")
			eq(b.sx, 1, "the flip has finished")
		end
		eq(ns.UI.CardCount(), #run.round.hand, "no frames left over from played or discarded cards")
	end

	local function click(ns, run, i)
		ns.UI.CardFrame(run.round.hand[i]):Click()
	end

	test("opening the window deals the hand from the deck", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		local run = ns.Core.GetRun()
		truthy(ns.UI.IsBusy(), "dealing")
		local first = ns.UI.CardFrame(run.round.hand[1])
		truthy(not first.faceUp, "cards start face down on the deck")
		wow.runTimers()
		truthy(not ns.UI.IsBusy())
		handFramesOk(ns, run)
	end)

	test("cards cannot be picked while the deal is still moving", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		local run = ns.Core.GetRun()
		click(ns, run, 1)
		truthy(not FlightDeckFrame.playButton:IsEnabled())
		wow.runTimers()
		click(ns, run, 1)
		truthy(FlightDeckFrame.playButton:IsEnabled())
	end)

	test("selecting lifts a card and the hover lifts it a little more", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		local b = ns.UI.CardFrame(run.round.hand[1])
		local rest = b.y
		b:Click()
		wow.runTimers()
		eq(b.y, rest + 18, "selected")
		b:GetScript("OnEnter")(b)
		wow.runTimers()
		eq(b.y, rest + 23, "selected and hovered")
		b:GetScript("OnLeave")(b)
		b:Click()
		wow.runTimers()
		eq(b.y, rest, "back down")
	end)

	test("sorting slides the same frames into the new order", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		local frames = {}
		for _, card in ipairs(run.round.hand) do frames[card] = ns.UI.CardFrame(card) end
		FlightDeckFrame.sortSuit:Click()
		wow.runTimers()
		local lastX = -1
		for _, card in ipairs(run.round.hand) do
			local b = ns.UI.CardFrame(card)
			eq(b, frames[card], "kept its frame")
			truthy(b.x > lastX, "laid out left to right in the new order")
			lastX = b.x
		end
	end)

	-- Drags a frame by (dx, dy) screen units in `steps` frames of the clock, then lets go.
	local function dragBy(w, dx, dy, steps, during)
		wow.press(w)
		wow.startDrag(w)
		for k = 1, steps do
			wow.moveCursor(dx / steps, dy / steps)
			wow.step(1 / 30)
			if during then during(k) end
		end
		return wow.release(w)
	end

	test("dragging a hand card moves it, and the rest slide aside as it passes them", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		local hand = run.round.hand
		local first, second, last = hand[1], hand[2], hand[#hand]
		local b = ns.UI.CardFrame(first)
		local secondFrame = ns.UI.CardFrame(second)
		local secondX = secondFrame.x
		local x0, y0 = b.x, b.y
		local step = secondX - x0
		local leaned, followed = 0, true
		dragBy(b, step * (#hand - 1), 20, 30, function()
			eq(ns.UI.Dragging(), "card", "dragging")
			leaned = math.max(leaned, math.abs(b.rot or 0))
			truthy((b.sc or 1) > 1, "the dragged card is held up larger")
		end)
		truthy(leaned > 0.02, "the card leans as it moves (" .. leaned .. " rad)")
		truthy(leaned <= 0.3 + 1e-9, "but only a little")
		eq(ns.UI.Dragging(), nil, "letting go ends the drag")
		eq(hand[#hand], first, "dropped past the last card, it is last")
		eq(hand[1], second, "and the others moved up one")
		eq(hand[#hand - 1], last)
		wow.runTimers()
		local lastX = -1
		for _, card in ipairs(hand) do
			local f = ns.UI.CardFrame(card)
			truthy(f.x > lastX, "laid out left to right in the new order")
			lastX = f.x
			eq(f.sc or 1, 1, "back to size")
			eq(f.rot or 0, 0, "and square")
		end
		truthy(math.abs(secondFrame.x - x0) < 1e-6, "the second card slid into the first place")
		truthy(math.abs(b.y - y0) < 1e-6, "the dropped card is back in the row")
		truthy(b:GetFrameLevel() > secondFrame:GetFrameLevel(), "the last card rides on top")

		-- The release that ended the drag picked nothing, and a plain click still does.
		b:Click()
		wow.runTimers()
		truthy(not FlightDeckFrame.playButton:IsEnabled(), "the click after a drag selected nothing")
		wow.press(b)
		eq(wow.release(b), false, "a press that never moved is no drag")
		b:Click()
		truthy(FlightDeckFrame.playButton:IsEnabled(), "a plain click picks the card")
		wow.runTimers()

		-- The new order is the run's own, so it is saved with it.
		eq(run.round.hand[#run.round.hand], first, "the order is in the saved run")
	end)

	test("a card dropped under the cursor is hovered again", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		local b = ns.UI.CardFrame(run.round.hand[1])
		local other = ns.UI.CardFrame(run.round.hand[4])
		wow.mouseOver = b
		b:GetScript("OnEnter")(b)
		truthy(GameTooltip:IsShown(), "hovering shows the tooltip")
		wow.press(b)
		wow.startDrag(b)
		truthy(not GameTooltip:IsShown(), "a drag hides it")
		wow.moveCursor(70, 0)
		wow.step(1 / 30)
		wow.release(b)
		wow.runTimers()
		truthy(GameTooltip:IsShown(), "the card still under the cursor shows its tooltip again")
		truthy(math.abs(b.y - (other.y + 5)) < 1e-6, "and lifts as hovered (" .. b.y .. " vs " .. other.y .. ")")

		wow.mouseOver = nil
		GameTooltip:Hide()
		wow.press(other)
		wow.startDrag(other)
		wow.moveCursor(-70, 0)
		wow.step(1 / 30)
		wow.release(other)
		wow.runTimers()
		truthy(not GameTooltip:IsShown(), "a card dropped away from the cursor is not hovered")
	end)

	test("a drag needs a free table and ends if the button comes up unseen", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		local run = ns.Core.GetRun()
		truthy(ns.UI.IsBusy(), "still dealing")
		local b = ns.UI.CardFrame(run.round.hand[1])
		wow.press(b)
		wow.startDrag(b)
		eq(ns.UI.Dragging(), nil, "no drag while the cards are moving")
		wow.release(b)
		wow.runTimers()

		local order = {}
		for i, card in ipairs(run.round.hand) do order[i] = card end
		wow.press(b)
		wow.startDrag(b)
		eq(ns.UI.Dragging(), "card")
		wow.buttonDown = false -- let go somewhere the window never hears of
		wow.step(1 / 30)
		eq(ns.UI.Dragging(), nil, "the drag drops on its own")
		wow.runTimers()
		for i, card in ipairs(run.round.hand) do eq(card, order[i], "nothing moved") end

		wow.press(b)
		wow.startDrag(b)
		FlightDeckFrame:Hide()
		eq(ns.UI.Dragging(), nil, "closing the window drops the card")
		wow.buttonDown = false
	end)

	test("dragging a trinket puts it in another slot, in a leg and in the shop", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local f = FlightDeckFrame
		local run = ns.Core.GetRun()
		run.trinkets = { { id = "lucky_copper" }, { id = "ruby_pendant" }, { id = "topaz_band" } }
		ns.UI.Refresh()
		eq(wow.dragging, nil, "a fresh stub forgets the drag the last test left open")
		local slot1 = f.trinketSlots[1]
		local gap = 50
		f.trinketSlots[2]:Click() -- picked out for selling
		truthy(f.sellButton:IsShown())
		dragBy(slot1, gap * 2, -6, 20, function()
			eq(ns.UI.Dragging(), "trinket")
			truthy(not f.sellButton:IsShown(), "a drag puts the pick away")
		end)
		eq(run.trinkets[1].id, "ruby_pendant")
		eq(run.trinkets[2].id, "topaz_band")
		eq(run.trinkets[3].id, "lucky_copper", "the first trinket is now third")
		wow.runTimers()
		for i, s in ipairs(f.trinketSlots) do
			eq(s.index, i, "slot " .. i .. " knows its place")
			eq(s.inst, run.trinkets[i], "slot " .. i .. " shows its trinket")
		end
		eq(f.trinketSlots[3], slot1, "the dragged slot went with its trinket")
		local x3 = f.trinketSlots[3].px
		eq(x3 - f.trinketSlots[1].px, gap * 2, "and slid into place")
		slot1:Click()
		truthy(not f.sellButton:IsShown(), "the release was not a click")
		slot1:Click()
		truthy(f.sellButton:IsShown(), "a plain click still picks it")
		f.sellButton:Click()
		wow.runTimers()
		eq(#run.trinkets, 2, "and sells the one it shows")
		eq(run.trinkets[1].id, "ruby_pendant")
		eq(run.trinkets[2].id, "topaz_band")

		-- In the shop too.
		run.round.target = 1
		click(ns, run, 1)
		f.playButton:Click()
		wow.runTimers()
		eq(run.phase, "shop")
		f.cashOut.button:Click()
		wow.runTimers()
		local moved = f.trinketSlots[2]
		local rowY = moved.py
		wow.mouseOver = moved
		dragBy(moved, -gap, -40, 10)
		eq(run.trinkets[1].id, "topaz_band", "moved in the shop")
		wow.step(1 / 30)
		truthy(moved.py < rowY and moved.py > rowY - 40, "a trinket dropped below the row glides back up ("
			.. moved.py .. ")")
		wow.runTimers()
		eq(moved.py, rowY, "and ends on the row")
		truthy(GameTooltip:IsShown(), "a trinket dropped under the cursor shows its tooltip")
		wow.mouseOver = nil
		dragBy(f.trinketSlots[3], -gap * 2, 0, 10)
		eq(run.trinkets[1].id, "topaz_band", "an empty slot drags nothing")
	end)

	test("a discard throws the cards away and deals replacements", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		run.round.discards = 3
		local gone = { run.round.hand[1], run.round.hand[2] }
		click(ns, run, 1)
		click(ns, run, 2)
		FlightDeckFrame.discardButton:Click()
		truthy(ns.UI.IsBusy())
		wow.runTimers()
		eq(run.round.discards, 2)
		for _, card in ipairs(gone) do eq(ns.UI.CardFrame(card), nil, "discarded card's frame released") end
		handFramesOk(ns, run)
		eq(FlightDeckFrame.deckCount:GetText(), #run.round.pile)
	end)

	test("a played hand scores beat by beat and counts the score up", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		run.trinkets = { { id = "lucky_copper" } }
		run.round.target = 10 ^ 9
		ns.UI.Refresh()
		click(ns, run, 1)
		click(ns, run, 2)
		FlightDeckFrame.playButton:Click()
		truthy(ns.UI.IsBusy(), "animating")
		eq(FlightDeckFrame.scoreText:GetText(), "0", "score not shown until the hand is counted")
		wow.runTimers()
		truthy(not ns.UI.IsBusy())
		eq(FlightDeckFrame.scoreText:GetText(), tostring(run.round.score), "counted up to the real score")
		truthy(run.round.score > 0)
		handFramesOk(ns, run)
	end)

	test("clicking cards, playing, shopping and starting over through the UI", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		truthy(ns.UI.IsShown())
		local f = FlightDeckFrame
		local run = ns.Core.GetRun()

		click(ns, run, 1)
		click(ns, run, 2)
		truthy(f.playButton:IsEnabled(), "play enabled with a selection")
		truthy(not f.previewName:GetText():find("Pick up", 1, true), "the preview names the hand")

		run.round.target = 1
		f.playButton:Click()
		wow.runTimers()
		eq(run.phase, "shop")
		truthy(f.cashOut:IsShown() and not f.shop:IsShown(), "clearing a leg shows the cash-out first")
		local p = run.lastPayout
		eq(f.cashOut.button.text:GetText(), "Cash out:  " .. p.total .. " silver", "the button names the total")
		eq(f.silverText:GetText(), tostring(run.silver - p.total), "the silver is not counted in yet")
		truthy(ns.UI.IsBusy(), "nothing else takes a click until it is collected")
		f.cashOut.button:Click()
		wow.runTimers()
		eq(f.silverText:GetText(), tostring(run.silver), "cashing out counts the silver in")
		truthy(not f.cashOut:IsShown(), "the cash-out board goes")
		truthy(f.shop:IsShown(), "shop shown after cashing out")
		eq(ns.UI.CardCount(), 0, "the table is cleared for the roost")
		truthy(f.sign:IsShown(), "the SHOP sign hangs over the left panel")
		eq(f.shop.next:GetText(), "Next Leg", "the way out of the shop says where it goes")
		truthy(not f.scoreText:IsVisible() and not f.targetText:IsVisible(), "the last leg's numbers are put away")
		eq(f.nextText:GetText(), ns.Logic.LegName(run), "the sign names the next leg")
		local function lit()
			local n = 0
			for _, l in ipairs(f.sign.lamps) do if l.halo:GetAlpha() > 0 then n = n + 1 end end
			return n
		end
		eq(lit(), #f.sign.lamps, "every lamp is on once the shop has opened")
		eq(f.sign:GetScript("OnUpdate"), nil, "the lamps stop running once settled")

		run.silver = 100
		ns.UI.Refresh()
		f.shop.items[1].buy:Click()
		wow.step(0.3)
		local chasing = lit()
		truthy(chasing > 0 and chasing < #f.sign.lamps, "buying sets the lamps chasing (" .. chasing .. " lit)")
		wow.runTimers()
		eq(lit(), #f.sign.lamps, "and they settle all on")
		eq(#run.trinkets, 1)
		truthy(f.trinketSlots[1].icon:IsShown(), "bought trinket in the row")
		f.shop.items[3].buy:Click()
		wow.runTimers()
		truthy(run.shop.items[3].sold, "manual bought")

		wow.shift = true
		f.trinketSlots[1]:Click()
		wow.shift = false
		wow.runTimers()
		eq(#run.trinkets, 0, "shift-click sells")

		f.shop.reroll:Click()
		wow.runTimers()

		f.shop.next:Click()
		wow.runTimers()
		eq(run.phase, "play")
		truthy(not f.shop:IsShown())
		truthy(not f.sign:IsVisible(), "the marquee belongs to the shop alone")
		eq(f.legTitle:GetText(), ns.Logic.LegName(run), "the leg bar names the new leg")
		eq(f.targetText:GetText(), tostring(run.round.target), "and says what to score")
		truthy(f.scoreText:IsVisible(), "the score plate is back")
		handFramesOk(ns, run)

		run.round.target = 10 ^ 9
		for _ = 1, run.round.hands do
			click(ns, run, 1)
			f.playButton:Click()
			wow.runTimers()
		end
		eq(run.phase, "lost")
		truthy(f.endPanel:IsShown(), "game over shown")
		eq(ns.UI.CardCount(), 0)
		f.endPanel.newRun:Click()
		wow.runTimers()
		eq(ns.Core.GetRun().phase, "play")
		eq(FlightDeckDB.stats.runs, 2)
		truthy(not f.endPanel:IsShown())
		handFramesOk(ns, ns.Core.GetRun())
	end)

	test("winning the last storm shows the end screen", function()
		local ns = loadAddon()
		local run = ns.Core.GetRun()
		run.ante, run.leg = 8, 3
		ns.Logic.StartLeg(run)
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		run.round.target = 1
		click(ns, run, 1)
		FlightDeckFrame.playButton:Click()
		wow.runTimers()
		eq(run.phase, "won")
		truthy(FlightDeckFrame.endPanel:IsShown())
		eq(FlightDeckDB.stats.wins, 1)
	end)

	test("card backs unlock with progress and keep the leg's colour", function()
		local ns = loadAddon()
		local B = ns.CardBacks
		local fresh = { bestAnte = 0, wins = 0 }
		truthy(B.Unlocked(B.BY_ID.gryphon, fresh, nil), "the first design is always open")
		truthy(not B.Unlocked(B.BY_ID.wyvern, fresh, { ante = 1, phase = "play" }), "the Wind Rider waits for ante 2")
		truthy(B.Unlocked(B.BY_ID.wyvern, fresh, { ante = 2, phase = "play" }), "reaching ante 2 in this run is enough")
		truthy(B.Unlocked(B.BY_ID.bat, { bestAnte = 5, wins = 0 }, nil), "a past run counts too")
		truthy(not B.Unlocked(B.BY_ID.dragon, { bestAnte = 8, wins = 0 }, { ante = 8, phase = "play" }), "the dragon needs a win")
		truthy(B.Unlocked(B.BY_ID.dragon, fresh, { ante = 8, phase = "won" }), "winning unlocks the dragon")
		for leg = 1, #ns.Logic.LEGS do truthy(B.Color(leg), "every leg has a colour") end
		truthy(B.Color(1) ~= B.Color(3), "the storm leg is told apart")
		eq(B.Get("no-such-back").id, "gryphon", "an unknown id falls back to the first design")
	end)

	test("the deck opens the Card Backs board, which picks a design and closes", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local f = FlightDeckFrame
		local run = ns.Core.GetRun()
		eq(f.deck.backParts.icon:GetTexture(), "Interface\\Icons\\Ability_Mount_Gryphon_01", "the deck starts on the gryphon")

		f.deck:Click()
		truthy(f.backsPanel:IsShown(), "clicking the deck opens the board")
		truthy(ns.UI.IsBusy(), "the table underneath takes no clicks")
		local before = #run.round.hand
		ns.UI.CardFrame(run.round.hand[1]):Click()
		eq(#run.round.hand, before)
		truthy(not f.playButton:IsEnabled(), "play is held while choosing")

		f.backsPanel.items[2]:Click() -- the Wind Rider, locked on a fresh save
		eq(ns.Core.GetCardBack(), "gryphon", "a locked design is refused")
		ns.Core.GetStats().bestAnte = 2
		f.backsPanel.items[2]:Click()
		eq(ns.Core.GetCardBack(), "wyvern", "an open design is chosen")
		eq(f.deck.backParts.icon:GetTexture(), "Interface\\Icons\\Ability_Mount_Wyvern_01", "the deck repaints at once")
		eq(FlightDeckDB.settings.cardBack, "wyvern", "the choice is saved")

		f.backsPanel.done:Click()
		wow.runTimers()
		truthy(not f.backsPanel:IsShown() and not ns.UI.IsBusy(), "Done closes the board and frees the table")

		SlashCmdList.FLIGHTDECK("backs")
		truthy(f.backsPanel:IsShown(), "/flightdeck backs opens it too")
		ns.UI.Hide()
		truthy(not ns.UI.IsChoosingBack() and not ns.UI.IsBusy(), "closing the window closes the board")
	end)

	test("a card face reads both ways up, and a scoring card rocks about its centre", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		local card = run.round.hand[1]
		local b = ns.UI.CardFrame(card)
		local name = ns.Logic.RankName(card.r)
		eq(b.rank:GetText(), name)
		eq(b.rankLow:GetText(), name, "the bottom corner repeats the rank")
		eq(b.rankLow:GetRotation(), math.pi, "turned upside down")
		-- The client turns a FontString about its top-left corner, so each index is anchored by that
		-- corner: the top one where it reads, the bottom one where a half turn brings it into place.
		local p = b.rank._point
		truthy(p[1] == "TOPLEFT" and p[3] == "CENTER", "the top rank hangs by its top-left")
		truthy(math.abs(p[4] + 25) < 1e-9 and math.abs(p[5] - 40) < 1e-9, "top rank corner " .. p[4] .. "," .. p[5])
		p = b.rankLow._point
		truthy(p[1] == "TOPLEFT" and math.abs(p[4] - 25) < 1e-9 and math.abs(p[5] + 40) < 1e-9,
			"bottom rank corner " .. p[4] .. "," .. p[5])
		-- The bottom suit is drawn upside down rather than turned, which the client would undo.
		eq(b.smallLow:GetTexture(), b.small:GetTexture() .. "_low", "the bottom corner's suit is the upside-down one")
		eq(b.smallLow:GetRotation(), 0, "and needs no turn")
		truthy(b.smallLow:IsShown() and b.small:IsShown(), "both corners show the suit")
		eq(b.face:GetRotation(), 0, "a resting card sits square")

		-- Playing it: the face turns while it scores, every part by the same angle, then squares up.
		run.round.target = 1e9
		click(ns, run, 1)
		FlightDeckFrame.playButton:Click()
		local turned, together = 0, true
		for _ = 1, 150 do
			wow.step(1 / 30)
			local rot = b.rot or 0
			if math.abs(rot) > math.abs(turned) then turned = rot end
			if math.abs(b.face:GetRotation() - rot) > 1e-9 or math.abs(b.rankLow:GetRotation() - (math.pi + rot)) > 1e-9
				or math.abs(b.smallLow:GetRotation() - rot) > 1e-9 then
				together = false
			end
		end
		truthy(math.abs(turned) > 0.05, "the card rocks as it scores (" .. turned .. " rad)")
		truthy(math.abs(turned) < 0.3, "a little, not a spin")
		truthy(together, "the face, edge and corners turn together")
		wow.runTimers()
		eq(b.rot or 0, 0, "and settles square")
		truthy(b.wobbleTw == nil)
	end)

	test("clicking a trinket picks it out and its Sell button sells it, in a leg and in the shop", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local f = FlightDeckFrame
		local run = ns.Core.GetRun()
		run.trinkets = { { id = "lucky_copper" }, { id = "ruby_pendant" } }
		run.silver = 4
		ns.UI.Refresh()
		local value = ns.Logic.SellValue(run.trinkets[2])

		truthy(not f.sellButton:IsShown(), "no Sell button until a trinket is picked")
		f.trinketSlots[2]:Click()
		truthy(f.sellButton:IsShown(), "clicking a trinket shows Sell")
		eq(f.sellButton:GetText(), "Sell  " .. value .. " silver", "with its price")
		eq(#run.trinkets, 2, "a plain click sells nothing")
		f.trinketSlots[2]:Click()
		truthy(not f.sellButton:IsShown(), "clicking it again puts it back")
		f.trinketSlots[3]:Click()
		truthy(not f.sellButton:IsShown(), "an empty slot has nothing to sell")

		f.trinketSlots[2]:Click()
		f.sellButton:Click()
		wow.runTimers()
		eq(#run.trinkets, 1, "Sell sells it in a leg")
		eq(run.trinkets[1].id, "lucky_copper", "the right one")
		eq(run.silver, 4 + value)
		truthy(not f.sellButton:IsShown(), "and the button goes")

		-- Playing a hand puts the pick away.
		f.trinketSlots[1]:Click()
		click(ns, run, 1)
		f.playButton:Click()
		truthy(not f.sellButton:IsShown(), "playing a hand drops the pick")
		run.round.target = 1
		wow.runTimers()
		if run.phase == "play" then
			click(ns, run, 1)
			f.playButton:Click()
			wow.runTimers()
		end
		eq(run.phase, "shop")
		f.cashOut.button:Click()
		wow.runTimers()
		f.trinketSlots[1]:Click()
		truthy(f.sellButton:IsShown(), "it works in the shop")
		f.sellButton:Click()
		wow.runTimers()
		eq(#run.trinkets, 0, "and sells there")
	end)

	test("Options reaches the card backs and a new run, in a leg and in the shop", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local f = FlightDeckFrame
		local run = ns.Core.GetRun()
		local o = f.options

		truthy(f.optionsButton:IsShown() and f.optionsButton:IsEnabled(), "Options sits beside Hand levels in a leg")
		click(ns, run, 1)
		f.optionsButton:Click()
		truthy(o:IsShown() and ns.UI.IsBusy(), "it opens over the table and holds it")
		truthy(o.backs:IsShown() and o.newRun:IsShown() and o.resume:IsShown() and not o.yes:IsShown())
		o.resume:Click()
		truthy(not o:IsShown() and not ns.UI.IsBusy(), "Resume closes it")
		truthy(f.playButton:IsEnabled(), "the picked card is still picked, so Play Hand is ready")

		f.optionsButton:Click()
		o.backs:Click()
		truthy(not o:IsShown() and f.backsPanel:IsShown(), "Card Backs swaps Options for the Card Backs board")
		f.backsPanel.done:Click()
		truthy(not ns.UI.IsBusy())

		-- New Run asks first, and Keep flying backs out.
		f.optionsButton:Click()
		o.newRun:Click()
		truthy(o.yes:IsShown() and o.no:IsShown() and not o.backs:IsShown(), "New Run asks before it acts")
		eq(ns.Core.GetRun(), run, "asking changes nothing")
		o.no:Click()
		truthy(o.backs:IsShown() and not o.yes:IsShown(), "Keep flying goes back to the menu")
		o.resume:Click()

		-- In the shop the deck is covered, so Options is the way in.
		run.ante = 4
		run.round.target = 1
		f.playButton:Click() -- card 1 is still picked from before
		wow.runTimers()
		truthy(not f.optionsButton:IsEnabled(), "Options waits while the cash-out is up")
		f.cashOut.button:Click()
		wow.runTimers()
		eq(run.phase, "shop")
		truthy(f.optionsButton:IsEnabled(), "Options works in the shop")
		f.optionsButton:Click()
		o.backs:Click()
		truthy(f.backsPanel:IsShown(), "the Card Backs board opens over the shop")
		f.backsPanel.items[3]:Click() -- the Bat Rider, open because this run reached ante 4
		eq(ns.Core.GetCardBack(), "bat")
		f.backsPanel.done:Click()
		truthy(f.shop:IsShown() and not ns.UI.IsBusy(), "closing it leaves the shop as it was")

		-- Starting over keeps the ante the abandoned run reached, so the Bat Rider stays open.
		f.optionsButton:Click()
		o.newRun:Click()
		o.yes:Click()
		wow.runTimers()
		local fresh = ns.Core.GetRun()
		truthy(fresh ~= run and fresh.phase == "play" and fresh.ante == 1, "Start over deals a new run")
		truthy(not o:IsShown() and not f.shop:IsShown() and not ns.UI.IsBusy())
		eq(ns.UI.CardCount(), 8, "a fresh hand is dealt")
		eq(ns.Core.GetStats().bestAnte, 4, "the abandoned run's ante is banked")
		truthy(ns.CardBacks.Unlocked(ns.CardBacks.BY_ID.bat, ns.Core.GetStats(), fresh), "so its card back stays open")

		f.optionsButton:Click()
		ns.UI.Hide()
		truthy(not ns.UI.IsOptionsOpen() and not ns.UI.IsBusy(), "closing the window closes Options")
	end)

	for _, speed in ipairs({ "fast", "instant" }) do
		test("a whole leg plays through at " .. speed .. " speed", function()
			local ns = loadAddon()
			SlashCmdList.FLIGHTDECK("speed " .. speed)
			eq(FlightDeckDB.settings.speed, speed)
			SlashCmdList.FLIGHTDECK("")
			wow.runTimers()
			local run = ns.Core.GetRun()
			run.round.discards = 3
			click(ns, run, 1)
			FlightDeckFrame.discardButton:Click()
			wow.runTimers()
			handFramesOk(ns, run)
			run.round.target = 1
			click(ns, run, 1)
			FlightDeckFrame.playButton:Click()
			wow.runTimers()
			eq(run.phase, "shop")
			truthy(ns.UI.IsCashingOut(), "the cash-out waits for its button")
			FlightDeckFrame.cashOut.button:Click()
			wow.runTimers()
			truthy(FlightDeckFrame.shop:IsShown(), "cashing out opens the shop")
			FlightDeckFrame.shop.next:Click()
			wow.runTimers()
			handFramesOk(ns, run)
		end)
	end

	test("an unknown speed is refused", function()
		loadAddon()
		SlashCmdList.FLIGHTDECK("speed ludicrous")
		eq(FlightDeckDB.settings.speed, "normal")
	end)

	test("fire level follows how far a hand beats the target", function()
		local ns = loadAddon()
		local F = ns.Fire
		eq(F.Level(299, 300), 0, "short of the target")
		eq(F.Level(300, 300), 1, "exactly on it")
		eq(F.Level(599, 300), 1)
		eq(F.Level(600, 300), 2, "twice over")
		eq(F.Level(1200, 300), 3, "four times over")
		eq(F.Level(3000, 300), 4, "ten times over burns blue")
		eq(F.Level(100, 0), 0, "no target, no fire")
	end)

	test("an emitter burns while lit, only gets hotter, and burns out after Stop", function()
		local ns = loadAddon()
		local e = ns.Fire.NewEmitter(UIParent, 10)
		e:SetSpan(0, 150, -100)
		e:SetLevel(2)
		truthy(e:IsBurning())
		e:SetLevel(1)
		eq(e.level, 2, "a cooler reading does not cool it")
		for _ = 1, 15 do e.frame:GetScript("OnUpdate")(e.frame, 1 / 30) end
		truthy(e:Count() > 5, "flames are rising")
		e:SetLevel(4)
		eq(e.peak, 4)
		e:Stop()
		truthy(not e:IsBurning())
		wow.runTimers()
		eq(e:Count(), 0, "every flame burned out")
		truthy(not e.frame:IsShown(), "the emitter's frame hides when it is out")
		eq(e.peak, 4, "the peak is remembered until Reset")
		e:Reset()
		eq(e.peak, 0)
	end)

	test("an emitter never holds more than its cap of flames", function()
		local ns = loadAddon()
		local e = ns.Fire.NewEmitter(UIParent, 10)
		e:SetSpan(0, 600, -100)
		e:SetLevel(4)
		for _ = 1, 120 do e.frame:GetScript("OnUpdate")(e.frame, 1 / 30) end
		truthy(e:Count() <= 160)
		e:Reset()
		eq(e:Count(), 0)
	end)

	test("a hand that beats the leg's target sets the readout and the total on fire", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		run.round.target = 1
		click(ns, run, 1)
		FlightDeckFrame.playButton:Click()
		wow.runTimers()
		local hand, total = ns.UI.FirePeak()
		eq(hand, 4, "far over a target of 1: blue")
		eq(total, 4)
		truthy(not FlightDeckFrame.handFire:IsBurning(), "put out once the cards are swept")
		eq(FlightDeckFrame.handFire:Count(), 0)
	end)

	test("a hand short of the target stays dark", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		run.round.target = 10 ^ 9
		click(ns, run, 1)
		FlightDeckFrame.playButton:Click()
		wow.runTimers()
		local hand, total = ns.UI.FirePeak()
		eq(hand, 0)
		eq(total, 0)
	end)

	test("the fire catches on the beat that crosses the target, not before", function()
		local ns = loadAddon()
		SlashCmdList.FLIGHTDECK("")
		wow.runTimers()
		local run = ns.Core.GetRun()
		run.trinkets = { { id = "black_lotus" } }
		-- A high card: base 5 x 1, then the card's chips, then Black Lotus doubles the mult.
		local card = run.round.hand[1]
		local before = (5 + ns.Logic.CardChips(card)) * 1
		run.round.target = before + 1
		click(ns, run, 1)
		local firstReadout
		local fire = FlightDeckFrame.handFire
		local set = fire.SetLevel
		fire.SetLevel = function(self, n)
			firstReadout = firstReadout or FlightDeckFrame.multText:GetText()
			return set(self, n)
		end
		FlightDeckFrame.playButton:Click()
		wow.runTimers()
		truthy(firstReadout, "it lit")
		eq(firstReadout, "2", "first lit on the beat the mult doubled")
	end)

	test("every slash command runs", function()
		loadAddon()
		for _, cmd in ipairs({ "", "help", "new", "auto", "land", "stats", "reset", "show" }) do
			SlashCmdList.FLIGHTDECK(cmd)
		end
	end)
end

---------------------------------------------------------------------------------------------------
-- The screenshot tool's frame dump (tools/screenshot/dump.lua), which runs in its own process

do
	local lua = (arg and arg[-1]) or "luajit"

	local function dump(scenario)
		local p = io.popen(lua .. " tools/screenshot/dump.lua " .. scenario .. " 2>&1")
		local out = p:read("*a")
		p:close()
		return out
	end

	local function names()
		local list = {}
		for line in io.lines("web/scenarios.lua") do
			local n = line:match('^add%("([^"]+)"')
			if n then list[#list + 1] = n end
		end
		return list
	end

	test("every screenshot scenario dumps a frame tree", function()
		local list = names()
		truthy(#list >= 3, "scenarios found")
		for _, n in ipairs(list) do
			local out = dump(n)
			truthy(out:find('"scenario":"' .. n .. '"', 1, true), n .. " dumped: " .. out:sub(1, 300))
		end
	end)

	test("the shop scenarios draw the shop and the play scenario draws cards", function()
		local shop = dump("shop")
		truthy(shop:find('"text":"SHOP"', 1, true), "the shop sign")
		truthy(shop:find("Stock up before you fly!", 1, true), "the sign's tagline")
		truthy(shop:find("3 silver", 1, true), "a price tab")
		truthy(shop:find("INV_Misc_Book_09", 1, true), "flight manual icon")
		truthy(dump("shop-busy"):find('"text":"Sold"', 1, true), "a sold item")
		truthy(dump("play"):find("Play Hand", 1, true), "play button")
	end)

	test("an unknown screenshot scenario is refused", function()
		truthy(dump("no-such-scenario"):find("usage", 1, true))
	end)
end

---------------------------------------------------------------------------------------------------
-- The web demo's Lua half (web/bridge.lua), which play.js runs in wasmoon. LuaJIT runs it the same way.

do
	local function read(path)
		local f = assert(io.open(path, "rb"))
		local s = f:read("*a")
		f:close()
		return s
	end

	local function bridge()
		return assert(loadfile("web/bridge.lua"))(read)
	end

	-- Steps the clock like the browser does, at 60 frames a second, until nothing moves.
	local function settle(B)
		for _ = 1, 3000 do
			if not B.step(1 / 60) then return end
		end
		error("the demo never settled")
	end

	local function regions(B)
		return B.frame()
	end

	test("the demo boards a flight and opens the deck", function()
		local B = bridge()
		B.start("", "", 42)
		settle(B)
		local json = regions(B)
		truthy(json:find('"rootVisible":true', 1, true), "the window opened")
		truthy(json:find("Taking wing", 1, true), "the takeoff message went to chat")
		truthy(json:find('"flying":true', 1, true), "flying")
	end)

	test("the demo plays a hand from clicks and keeps the run across a save", function()
		local B = bridge()
		B.start("", "", 42)
		settle(B)
		local run = FlightDeckDB.run
		local UI = B.addon().UI
		-- Click the first two cards by the region ids the page would send, then Play Hand.
		local json = regions(B)
		for i = 1, 2 do
			local id = UI.CardFrame(run.round.hand[i])._id
			truthy(json:find('"click":true[^{}]-"id":' .. id .. ","), "card " .. i .. " is clickable in the frame tree")
			B.click(id)
			settle(B)
		end
		B.click(FlightDeckFrame.playButton._id)
		settle(B)
		eq(run.round.hands, 3, "a hand was played")

		local saved = B.save()
		truthy(saved:find("^return {"), "saved as Lua")
		local B2 = bridge()
		B2.start(saved, "", 7)
		settle(B2)
		eq(FlightDeckDB.run.round.hands, 3, "the run came back")
		eq(FlightDeckDB.run.round.score, run.round.score, "with its score")
	end)

	test("the demo's chat runs slash commands and Escape closes the deck", function()
		local B = bridge()
		B.start("", "shop", 1)
		settle(B)
		truthy(B.chat("/fdeck speed fast"), "/fdeck is the addon's")
		eq(FlightDeckDB.settings.speed, "fast")
		truthy(not B.chat("/nosuch"), "an unknown command is refused")
		truthy(regions(B):find("Unknown command /nosuch", 1, true), "and says so")
		B.escape()
		truthy(regions(B):find('"rootVisible":false', 1, true), "Escape closed it")
		B.chat("/flightdeck")
		truthy(regions(B):find('"rootVisible":true', 1, true), "/flightdeck opens it again")
	end)

	test("the demo lists the scenarios and can start each one", function()
		local B = bridge()
		local list = B.scenarios()
		for name in list:gmatch('"name":"([^"]+)"') do
			B.start("", name, 1)
			settle(B)
			truthy(regions(B):find('"rootVisible":true', 1, true), name .. " leaves the window open")
		end
	end)
end

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)
