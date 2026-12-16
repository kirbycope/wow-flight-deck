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

-- Clears the current leg with one card, which lands the run in the roost's shop.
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

add("shop", "Shop: first roost", function(ns, wow)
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

add("shop-legacy", "Shop: Kalimdor explored, so the Spyglass is in stock", function(ns, wow)
	wow.achievements[62355] = true
	local r = toShop(ns)
	r.ante = 2
	r.silver = 11
	r.trinkets = { { id = "travel_log" } }
	r.shop.items = {
		{ kind = "trinket", id = "cartographers_spyglass", cost = 6 },
		{ kind = "trinket", id = "peacebloom_pouch", cost = 4 },
		{ kind = "manual", hand = "TWO_PAIR", cost = 3 },
	}
	open(ns, wow)
end)

add("shop-mirror", "Shop: a Scrying Mirror beside the Gryphon Feather", function(ns, wow)
	local r = toShop(ns)
	r.ante = 3
	r.silver = 12
	r.trinkets = { { id = "scrying_mirror" }, { id = "gryphon_feather" }, { id = "travelers_pack" } }
	r.shop.items = {
		{ kind = "trinket", id = "hearthstone", cost = 7 },
		{ kind = "trinket", id = "kobold_candle", cost = 4 },
		{ kind = "manual", hand = "FLUSH", cost = 3 },
	}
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

add("cash-out", "Cash out: a Low Glide just cleared", function(ns, wow)
	local r = ns.Core.GetRun()
	r.silver = 6
	open(ns, wow)
	r.round.target = 1
	ns.UI.CardFrame(r.round.hand[1]):Click()
	FlightDeckFrame.playButton:Click()
	wow.runTimers()
end)

add("end-won", "Ending: all eight antes cleared", function(ns, wow)
	local L = ns.Logic
	local r = ns.Core.GetRun()
	r.ante, r.leg = L.ANTES, #L.LEGS
	L.StartLeg(r)
	r.round.score = r.round.target - 1
	assert(L.Play(r, { 1 }), "could not play a card")
	assert(r.phase == "won", "the run did not end")
	open(ns, wow)
end)

add("end-lost", "Ending: grounded on a Storm Front", function(ns, wow)
	local L = ns.Logic
	local r = ns.Core.GetRun()
	r.ante, r.leg = 3, #L.LEGS
	L.StartLeg(r)
	r.round.hands = 1
	r.round.target = 10 ^ 7
	assert(L.Play(r, { 1 }), "could not play a card")
	assert(r.phase == "lost", "the run did not end")
	open(ns, wow)
end)

add("backs", "Card backs: three unlocked, Bat Rider in use", function(ns, wow)
	ns.Core.GetStats().bestAnte = 4
	ns.Core.SetCardBack("bat")
	open(ns, wow)
	ns.UI.OpenBacks()
	wow.runTimers()
end)

add("options", "Options: open in the shop", function(ns, wow)
	local r = ns.Core.GetRun()
	r.silver = 9
	open(ns, wow)
	r.round.target = 1
	ns.UI.CardFrame(r.round.hand[1]):Click()
	FlightDeckFrame.playButton:Click()
	wow.runTimers()
	FlightDeckFrame.cashOut.button:Click()
	wow.runTimers()
	ns.UI.OpenOptions()
	wow.runTimers()
end)

add("play-high", "Table: a High Pass leg with the Wind Rider back", function(ns, wow)
	local L = ns.Logic
	local r = ns.Core.GetRun()
	r.leg = 2
	L.StartLeg(r)
	ns.Core.GetStats().bestAnte = 2
	ns.Core.SetCardBack("wyvern")
	open(ns, wow)
end)

return S
