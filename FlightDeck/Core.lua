-- Opens the deck when the player takes a flight path, closes it on landing, keeps the run and the
-- lifetime stats in FlightDeckDB, and owns the /flightdeck slash command.

local ADDON, ns = ...
local L, UI, A = ns.Logic, ns.UI, ns.Anim

local Core = {}
ns.Core = Core

local PREFIX = "|cff4fc3f7Flight Deck|r: "
local DEFAULT_SETTINGS = { autoOpen = true, autoClose = true, speed = "normal", cardBack = "gryphon" }
local SPEEDS = { normal = 1, fast = 0.5, instant = 0 }
local DEFAULT_STATS = { runs = 0, wins = 0, bestAnte = 0, bestHand = 0, flights = 0 }

local db
local flying = false

local function say(msg)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

local function fill(t, defaults)
	for k, v in pairs(defaults) do
		if t[k] == nil then t[k] = v end
	end
	return t
end

function Core.GetStats()
	return db.stats
end

-- The furthest ante and best hand count whether a run ends or is abandoned, so starting over never
-- locks away a card back the old run had reached. Wins only count at the end (L.onRunEnd).
local function bankProgress(run)
	local s = db.stats
	if run.ante > s.bestAnte then s.bestAnte = run.ante end
	if (run.bestHand or 0) > s.bestHand then s.bestHand = run.bestHand end
end

function Core.NewRun()
	if L.IsValidRun(db.run) then bankProgress(db.run) end
	db.run = L.NewRun()
	db.stats.runs = db.stats.runs + 1
	return db.run
end

function Core.GetRun()
	if not L.IsValidRun(db.run) then
		Core.NewRun()
	end
	return db.run
end

function Core.SavePosition(point, relPoint, x, y)
	db.position = { point = point, relPoint = relPoint, x = x, y = y }
end

function Core.GetCardBack()
	return db and db.settings.cardBack
end

function Core.SetCardBack(id)
	db.settings.cardBack = id
end

function Core.GetPosition()
	return db and db.position
end

---------------------------------------------------------------------------------------------------
-- Legacy unlocks. GetAchievementInfo's fourth return is whether the account has completed it, so a
-- trinket opens for every character once any of its achievements is earned on one of them.

local function earned(id)
	if type(GetAchievementInfo) ~= "function" then return false end
	local ok, _, _, _, completed = pcall(GetAchievementInfo, id)
	return ok and completed == true
end

L.isUnlocked = function(def)
	for _, id in ipairs(def.legacy) do
		if earned(id) then return true end
	end
	return false
end

-- ACHIEVEMENT_EARNED(id): names the trinket it opens, unless another of its achievements already had.
function Core.OnAchievementEarned(id)
	for _, tid in ipairs(L.TRINKET_ORDER) do
		local def = L.TRINKETS[tid]
		local opens, before = false, false
		for _, a in ipairs(def.legacy or {}) do
			if a == id then opens = true elseif earned(a) then before = true end
		end
		if opens and not before then
			say("Legacy earned: |cffffd100" .. def.name .. "|r can now turn up in the roost's shop.")
		end
	end
end

L.onRunEnd = function(run, won)
	if won then db.stats.wins = db.stats.wins + 1 end
	bankProgress(run)
end

---------------------------------------------------------------------------------------------------
-- Flights

function Core.OnTakeoff()
	db.stats.flights = db.stats.flights + 1
	if not db.settings.autoOpen then return end
	local r = Core.GetRun()
	UI.Show()
	if r.phase == "won" or r.phase == "lost" then
		say("Taking wing. Last run is over; press New run to deal again.")
	else
		say("Taking wing. Ante " .. r.ante .. ", " .. L.LegName(r) .. ".")
	end
end

function Core.OnLanding()
	if db.settings.autoClose and UI.IsShown() then
		UI.Hide()
		say("Landed. Your run is saved for the next flight.")
	end
end

function Core.CheckTaxi()
	local onTaxi = UnitOnTaxi("player") and true or false
	if onTaxi and not flying then
		flying = true
		Core.OnTakeoff()
	elseif not onTaxi and flying then
		flying = false
		Core.OnLanding()
	end
	if UI.IsShown() then UI.Refresh() end
end

function Core.IsFlying()
	return flying
end

---------------------------------------------------------------------------------------------------
-- Events. The taxi flag is set a moment after PLAYER_CONTROL_LOST, so it is checked twice.

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_CONTROL_LOST")
events:RegisterEvent("PLAYER_CONTROL_GAINED")
pcall(events.RegisterEvent, events, "ACHIEVEMENT_EARNED")
events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 ~= ADDON then return end
		FlightDeckDB = FlightDeckDB or {}
		db = FlightDeckDB
		db.settings = fill(db.settings or {}, DEFAULT_SETTINGS)
		db.stats = fill(db.stats or {}, DEFAULT_STATS)
		db.minimap = fill(db.minimap or {}, { show = false, angle = 225 })
		if not SPEEDS[db.settings.speed] then db.settings.speed = "normal" end
		A.speed = SPEEDS[db.settings.speed]
		events:UnregisterEvent("ADDON_LOADED")
		ns.MinimapButton.Setup({
			title = "Flight Deck",
			variable = "FLIGHTDECK_MINIMAP_BUTTON",
			frame = "FlightDeckMinimapButton",
			icon = "Interface\\AddOns\\" .. ADDON .. "\\Media\\minimap",
			saved = function() return db.minimap end,
			onClick = function() UI.Toggle() end,
			leftClick = "open or close the deck",
		})
	elseif event == "PLAYER_CONTROL_LOST" then
		C_Timer.After(0.5, Core.CheckTaxi)
		C_Timer.After(2.0, Core.CheckTaxi)
	elseif event == "PLAYER_CONTROL_GAINED" then
		C_Timer.After(0.2, Core.CheckTaxi)
	elseif event == "ACHIEVEMENT_EARNED" then
		Core.OnAchievementEarned(arg1)
	elseif event == "PLAYER_ENTERING_WORLD" then
		-- A /reload mid-flight lands here with the taxi flag already set.
		C_Timer.After(1.0, Core.CheckTaxi)
	end
end)

---------------------------------------------------------------------------------------------------
-- Slash command

local function onOff(v)
	return v and "|cff40ff40on|r" or "|cffff4040off|r"
end

SLASH_FLIGHTDECK1 = "/flightdeck"
SLASH_FLIGHTDECK2 = "/fdeck"
SlashCmdList.FLIGHTDECK = function(msg)
	local cmd = strlower(strtrim(msg or ""))
	if cmd == "" or cmd == "show" or cmd == "toggle" then
		UI.Toggle()
	elseif cmd == "new" then
		UI.Show()
		UI.NewRun()
	elseif cmd == "auto" then
		db.settings.autoOpen = not db.settings.autoOpen
		say("Open on takeoff " .. onOff(db.settings.autoOpen))
	elseif cmd == "land" then
		db.settings.autoClose = not db.settings.autoClose
		say("Close on landing " .. onOff(db.settings.autoClose))
	elseif cmd:match("^speed") then
		local which = cmd:match("^speed%s+(%a+)$")
		if SPEEDS[which] then
			db.settings.speed = which
			A.speed = SPEEDS[which]
		end
		say("Animation speed " .. db.settings.speed .. " (normal, fast or instant)")
	elseif cmd == "backs" then
		UI.Show()
		UI.OpenBacks()
	elseif cmd == "reset" then
		db.position = nil
		if FlightDeckFrame then
			FlightDeckFrame:ClearAllPoints()
			FlightDeckFrame:SetPoint("CENTER", 0, 40)
		end
		say("Window position reset.")
	elseif cmd == "stats" then
		local s = db.stats
		say(string.format("%d flights, %d runs, %d wins, best ante %d, best hand %d.",
			s.flights, s.runs, s.wins, s.bestAnte, s.bestHand))
	else
		say("/flightdeck  toggle the window")
		say("/flightdeck new  deal a new run")
		say("/flightdeck auto  open on takeoff (" .. onOff(db.settings.autoOpen) .. ")")
		say("/flightdeck land  close on landing (" .. onOff(db.settings.autoClose) .. ")")
		say("/flightdeck speed normal|fast|instant  animation speed (" .. db.settings.speed .. ")")
		say("/flightdeck backs  choose a card back")
		say("/flightdeck stats  lifetime numbers")
		say("/flightdeck reset  recentre the window")
	end
end
