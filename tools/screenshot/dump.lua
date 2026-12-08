-- Loads Flight Deck into the test suite's WoW stub, puts the window into one scenario and prints its
-- frame tree as JSON (web/frames.lua): every frame, texture and font string under FlightDeckFrame
-- with its anchors, size, scale, alpha, layer, colours, text and backdrop. tools/screenshot.py lays
-- that out and draws it with web/render.js. Run from the repository root:
--     luajit tools/screenshot/dump.lua <scenario>

package.path = "./tests/?.lua;./web/?.lua;" .. package.path

local wow = require("wow_stub")
local frames = require("frames")
local scenarios = assert(loadfile("web/scenarios.lua"))()

local name = arg[1]
if not name or not scenarios[name] then
	local names = {}
	for _, e in ipairs(scenarios) do names[#names + 1] = e.name end
	io.stderr:write("usage: luajit tools/screenshot/dump.lua <scenario>\nscenarios: " .. table.concat(names, ", ") .. "\n")
	os.exit(2)
end

local function read(path)
	local f = assert(io.open(path, "rb"))
	local s = f:read("*a")
	f:close()
	return s
end

wow.reset()
frames.install(wow)
local ns = frames.loadAddon(wow, read)
FlightDeckDB.settings.speed = "instant"
ns.Anim.speed = 0
frames.seed(ns, 12345)

scenarios[name].setup(ns, wow)
wow.runTimers()

local root = FlightDeckFrame
assert(root and root:IsShown(), "the scenario left the window closed")
io.write(frames.snapshot(root, { scenario = name }), "\n")
