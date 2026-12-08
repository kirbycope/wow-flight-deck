-- Set states of the window, for the screenshot tool (tools/screenshot.py) and the web demo's
-- Scenarios menu. Each one starts from a freshly loaded addon with a seeded deck, gets the addon
-- (ns) and the WoW stub (wow), and leaves the window open in the state to show. The screenshot
-- tool runs them with instant animations; the demo runs them at the speed you picked.

local S = {}

local function add(name, title, setup)
	local entry = { name = name, title = title, setup = setup }
	S[#S + 1] = entry
	S[name] = entry
end

-- Clears the current leg with one card, which lands the run in the layover shop.
local function toShop(ns)
	local L = ns.Logic
	local r = ns.Core.GetRun()
	r.round.score = r.round.target - 1
	assert(L.Play(r, { 1 }), "could not play a card")
	assert(r.phase == "shop", "the leg did not clear")
	return r
end

local function open(ns, wow)
	wow.onTaxi = true
	ns.UI.Show()
	wow.runTimers()
end

add("shop", "Shop: first layover", function(ns, wow)
	local r = toShop(ns)
	r.silver = 9
	r.shop.items = {
		{ kind = "trinket", id = "lucky_copper", cost = 3 },
		{ kind = "trinket", id = "flight_masters_whistle", cost = 7 },
		{ kind = "manual", hand = "PAIR", cost = 3 },
	}
	open(ns, wow)
end)

add("shop-busy", "Shop: ante 4, one sold, one too dear", function(ns, wow)
	local r = toShop(ns)
	r.ante = 4
	r.silver = 6
	r.rerollCost = 7
	r.trinkets = { { id = "ruby_pendant" }, { id = "gryphon_feather" }, { id = "goblin_ledger" } }
	r.shop.items = {
		{ kind = "trinket", id = "black_lotus", cost = 10 },
		{ kind = "trinket", id = "thorium_gauntlets", cost = 6, sold = true },
		{ kind = "manual", hand = "FLUSH", cost = 3 },
	}
	r.levels.FLUSH = 2
	open(ns, wow)
end)

add("shop-rich", "Shop: 40 silver to spend", function(ns, wow)
	local r = toShop(ns)
	r.ante = 2
	r.silver = 40
	r.trinkets = { { id = "lucky_copper" } }
	open(ns, wow)
end)

add("play", "Table: a hand with two cards picked", function(ns, wow)
	local r = ns.Core.GetRun()
	r.trinkets = { { id = "lucky_copper" }, { id = "jade_idol" } }
	open(ns, wow)
	local hand = r.round.hand
	ns.UI.CardFrame(hand[2]):Click()
	ns.UI.CardFrame(hand[3]):Click()
	wow.runTimers()
end)

add("play-fire", "Table: a tiny target, so the next hand burns blue", function(ns, wow)
	local r = ns.Core.GetRun()
	r.round.target = 6
	r.trinkets = { { id = "lucky_copper" }, { id = "black_lotus" } }
	open(ns, wow)
	local hand = r.round.hand
	for i = 1, 5 do ns.UI.CardFrame(hand[i]):Click() end
	wow.runTimers()
end)

add("play-storm", "Table: a Storm Front leg", function(ns, wow)
	local L = ns.Logic
	local r = ns.Core.GetRun()
	r.leg = #L.LEGS
	L.StartLeg(r)
	r.trinkets = { { id = "thorium_gauntlets" }, { id = "elixir_of_giants" }, { id = "black_lotus" } }
	open(ns, wow)
end)

return S
