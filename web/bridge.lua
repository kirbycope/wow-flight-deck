-- The Lua half of the web demo. web/play.js runs this in wasmoon (Lua 5.4 compiled to WebAssembly)
-- with read(path) returning any file of the site, and calls the functions on the returned table:
-- start a run, advance the clock a frame at a time, hand over mouse and keyboard input, and fetch the
-- frame tree to draw. The addon itself is loaded unchanged, into the same WoW API stub the tests use.

local read = ...

local wow = assert(load(read("tests/wow_stub.lua"), "@tests/wow_stub.lua"))()
local frames = assert(load(read("web/frames.lua"), "@web/frames.lua"))()
local scenarios = assert(load(read("web/scenarios.lua"), "@web/scenarios.lua"))()

local B = {}
local ns
local chatSent = 0

-- A saved FlightDeckDB, as Lua source, so a run carries over between visits like it does between
-- flights. Only plain data is kept, which the tests already check a run is.
local function serialise(v, out)
	local t = type(v)
	if t == "table" then
		out[#out + 1] = "{"
		for k, x in pairs(v) do
			local kt, xt = type(k), type(x)
			if (kt == "string" or kt == "number") and (xt == "table" or xt == "string" or xt == "number" or xt == "boolean") then
				out[#out + 1] = "["
				serialise(k, out)
				out[#out + 1] = "]="
				serialise(x, out)
				out[#out + 1] = ","
			end
		end
		out[#out + 1] = "}"
	elseif t == "string" then
		out[#out + 1] = string.format("%q", v)
	elseif t == "number" then
		if math.type and math.type(v) == "integer" then
			out[#out + 1] = string.format("%d", v)
		else
			out[#out + 1] = string.format("%.17g", v)
		end
	else
		out[#out + 1] = tostring(v)
	end
end

function B.save()
	if not FlightDeckDB then return "" end
	local out = { "return " }
	serialise(FlightDeckDB, out)
	return table.concat(out)
end

-- saved: what save() returned last time, or "" for a first visit. scenario: a name from
-- web/scenarios.lua, or "" to play. seed: for the deck when playing.
function B.start(saved, scenario, seed)
	wow.reset()
	frames.install(wow)
	chatSent = 0
	if saved and saved ~= "" then
		local chunk = load(saved, "=saved", "t", {})
		local ok, db = pcall(chunk or error)
		if ok and type(db) == "table" then FlightDeckDB = db end
	end
	ns = frames.loadAddon(wow, read)
	local entry = scenario and scenario ~= "" and scenarios[scenario]
	if entry then
		local speed = ns.Anim.speed
		ns.Anim.speed = 0
		frames.seed(ns, 12345)
		entry.setup(ns, wow)
		wow.runTimers()
		ns.Anim.speed = speed
	else
		math.randomseed(seed or 1)
		-- Board a flight: the addon sees control lost, checks the taxi flag and opens the deck.
		wow.onTaxi = true
		wow.fire("PLAYER_CONTROL_LOST")
	end
end

function B.scenarios()
	local out = {}
	for i, e in ipairs(scenarios) do out[i] = { name = e.name, title = e.title } end
	return frames.json(out)
end

-- Advances the clock one browser frame. Returns true while anything is scheduled or moving.
function B.step(dt)
	return wow.step(dt) and true or false
end

-- The frame tree to draw, with any chat lines printed since the last call.
function B.frame()
	local chat = {}
	for i = chatSent + 1, #wow.chat do chat[#chat + 1] = wow.chat[i] end
	chatSent = #wow.chat
	local extra = { chat = chat, flying = wow.onTaxi }
	if not FlightDeckFrame then
		return frames.json({ regions = {}, rootVisible = false, chat = chat, flying = wow.onTaxi })
	end
	return frames.snapshot(FlightDeckFrame, extra)
end

function B.click(id, shift)
	local w = frames.region(id)
	if not w or not w:IsVisible() then return end
	wow.shift = shift and true or false
	w:Click()
	wow.shift = false
end

-- The mouse button and the cursor, for dragging. press and release bracket every click; dragStart
-- comes between them once the pointer has moved. cursor is in the window's own units, y up.
function B.cursor(x, y)
	wow.cursor = { x, y }
end

function B.press(id)
	local w = frames.region(id)
	if w and w:IsVisible() then wow.press(w) end
end

function B.dragStart(id)
	local w = frames.region(id)
	if w and w:IsVisible() then wow.startDrag(w) end
end

function B.release(id)
	wow.release(frames.region(id))
end

function B.enter(id)
	local w = frames.region(id)
	if w then wow.mouseOver = w end
	if w and w:IsVisible() and w._scripts.OnEnter then w._scripts.OnEnter(w) end
end

function B.leave(id)
	local w = frames.region(id)
	if w and wow.mouseOver == w then wow.mouseOver = nil end
	if w and w._scripts.OnLeave then w._scripts.OnLeave(w) end
end

-- Escape closes whatever UISpecialFrames lists, as in the client.
function B.escape()
	for _, name in ipairs(UISpecialFrames) do
		local f = _G[name]
		if f and f:IsShown() then f:Hide() end
	end
end

-- A line typed into the chat box: a slash command the addon registered, matched the way the client
-- matches SLASH_<KEY>1, SLASH_<KEY>2 and so on.
function B.chat(line)
	local cmd, rest = line:match("^(/%S+)%s*(.-)%s*$")
	if not cmd then return false end
	cmd = cmd:lower()
	for key, fn in pairs(SlashCmdList) do
		local i = 1
		while _G["SLASH_" .. key .. i] do
			if _G["SLASH_" .. key .. i]:lower() == cmd then
				fn(rest)
				return true
			end
			i = i + 1
		end
	end
	table.insert(wow.chat, "|cffff5555Unknown command " .. cmd .. ". Try /flightdeck help.|r")
	return false
end

-- The loaded addon's namespace, for the tests.
function B.addon()
	return ns
end

-- Take off and land, as the flight path would.
function B.takeoff()
	wow.onTaxi = true
	wow.fire("PLAYER_CONTROL_LOST")
end

function B.land()
	wow.onTaxi = false
	wow.fire("PLAYER_CONTROL_GAINED")
end

return B
