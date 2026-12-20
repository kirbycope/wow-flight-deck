-- Just enough of the WoW client API for Flight Deck to build its window and react to events
-- outside the game. Unknown widget methods are no-ops, so this checks the addon's own logic and
-- wiring, not Blizzard's widgets. Time is simulated: runTimers() steps a clock at 30 frames a
-- second, firing C_Timer callbacks when due and every visible OnUpdate script each frame.

local M = {}

local eventFrames
local timers
local updaters

local function noop() end

local Widget = {}
-- Methods (capitalised) default to no-ops; plain fields stay nil like on a real widget.
Widget.__index = function(_, k)
	local m = Widget[k]
	if m then return m end
	if type(k) == "string" and k:match("^%u") then return noop end
	return nil
end

local function new(kind, parent, name)
	local w = setmetatable({
		_kind = kind, _parent = parent, _shown = true, _enabled = true, _scripts = {},
		_events = {}, _text = "", _w = 0, _h = 0, _alpha = 1,
		_level = parent and ((parent._level or 0) + 1) or 0,
	}, Widget)
	if name then _G[name] = w end
	return w
end

function Widget:SetSize(w, h) self._w, self._h = w, h end
function Widget:SetWidth(w) self._w = w end
function Widget:SetHeight(h) self._h = h end
function Widget:GetWidth() return self._w end
function Widget:GetHeight() return self._h end
function Widget:SetPoint(...) self._point = { ... } end
function Widget:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function Widget:SetAllPoints(other)
	local o = other or self._parent
	if o then self._w, self._h = o._w, o._h end
end
function Widget:GetParent() return self._parent end

function Widget:Show()
	local was = self._shown
	self._shown = true
	if not was and self._scripts.OnShow then self._scripts.OnShow(self) end
end
function Widget:Hide()
	local was = self._shown
	self._shown = false
	if was and self._scripts.OnHide then self._scripts.OnHide(self) end
end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:IsShown() return self._shown end
function Widget:IsVisible()
	local w = self
	while w do
		if not w._shown then return false end
		w = w._parent
	end
	return true
end

function Widget:SetScript(name, fn)
	self._scripts[name] = fn
	if name == "OnUpdate" then updaters[self] = true end
end
function Widget:GetScript(name) return self._scripts[name] end
function Widget:Click()
	if self._enabled and self._scripts.OnClick then self._scripts.OnClick(self, "LeftButton") end
end

function Widget:Enable() self._enabled = true end
function Widget:Disable() self._enabled = false end
function Widget:SetEnabled(v) self._enabled = v and true or false end
function Widget:IsEnabled() return self._enabled end

function Widget:SetText(t) self._text = t end
function Widget:GetText() return self._text end
function Widget:SetTexture(t) self._texture = t end
function Widget:SetDesaturated(d) self._desaturated = d end
function Widget:SetRotation(r) self._rotation = r end
function Widget:GetRotation() return self._rotation or 0 end
function Widget:GetTexture() return self._texture end
function Widget:SetAlpha(a) self._alpha = a end
function Widget:GetAlpha() return self._alpha end
function Widget:SetFrameLevel(n) self._level = n end
function Widget:GetFrameLevel() return self._level end

function Widget:RegisterEvent(e) self._events[e] = true; eventFrames[self] = true end
function Widget:UnregisterEvent(e) self._events[e] = nil end

function Widget:CreateTexture() return new("Texture", self) end
function Widget:CreateFontString() return new("FontString", self) end

function M.reset()
	eventFrames, timers, updaters = {}, {}, {}
	M.now = 0
	M.onTaxi, M.shift = false, false
	M.chat = {}
	M.achievements = {}

	_G.FlightDeckDB = nil
	_G.FlightDeckFrame = nil
	_G.SlashCmdList = {}
	_G.UISpecialFrames = {}
	_G.UIParent = new("Frame", nil, "UIParent")
	_G.UIParent._w, _G.UIParent._h = 1920, 1080
	_G.GameTooltip = new("GameTooltip", nil, "GameTooltip")
	-- A 140 pixel minimap centred at (1000, 700), and the parts of the Settings API the minimap
	-- button's options page uses, recorded in M.settings.
	_G.Minimap = new("Frame", nil, "Minimap")
	_G.Minimap._w, _G.Minimap._h = 140, 140
	_G.Minimap.GetCenter = function() return 1000, 700 end
	_G.Minimap.GetEffectiveScale = function() return 1 end
	_G.FlightDeckMinimapButton = nil
	M.cursor = { 1000, 700 }
	_G.GetCursorPosition = function() return M.cursor[1], M.cursor[2] end
	M.buttonDown = false
	M.dragging = nil
	_G.IsMouseButtonDown = function() return M.buttonDown end
	-- The frame under the cursor, for MouseIsOver. Tests set it; the web demo sets it on enter.
	M.mouseOver = nil
	_G.MouseIsOver = function(w) return w ~= nil and M.mouseOver == w end
	M.settings = { categories = {}, checkboxes = {} }
	_G.Settings = {
		VarType = { Boolean = "boolean", String = "string", Number = "number" },
		RegisterVerticalLayoutCategory = function(name)
			return { name = name, GetID = function() return name end }, {}
		end,
		RegisterProxySetting = function(cat, variable, varType, name, default, get, set)
			return { variable = variable, varType = varType, name = name, default = default,
				GetValue = function() return get() end, SetValue = function(_, v) set(v) end }
		end,
		CreateCheckbox = function(cat, setting, tooltip)
			table.insert(M.settings.checkboxes, { category = cat, setting = setting, tooltip = tooltip })
		end,
		RegisterAddOnCategory = function(cat) table.insert(M.settings.categories, cat) end,
		OpenToCategory = function(id) M.settings.opened = id end,
	}
	_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) table.insert(M.chat, msg) end }
	_G.SOUNDKIT = setmetatable({}, { __index = function() return 1 end })
	_G.PlaySound = noop

	_G.CreateFrame = function(kind, name, parent)
		local w = new(kind, parent, name)
		if parent then w._w, w._h = parent._w, parent._h end
		return w
	end
	_G.C_Timer = { After = function(delay, fn) table.insert(timers, { due = M.now + delay, fn = fn }) end }
	_G.UnitOnTaxi = function() return M.onTaxi end
	-- id, name, points, completed: enough of the Legacy system for the unlocks. Set
	-- M.achievements[id] = true to have the account own one.
	_G.GetAchievementInfo = function(id)
		return id, "Achievement " .. id, 0, M.achievements[id] == true
	end
	_G.IsShiftKeyDown = function() return M.shift end
	_G.BreakUpLargeNumbers = function(n) return tostring(n) end
	_G.tinsert = table.insert
	_G.strlower = string.lower
	_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
end

-- The mouse, the way the client handles a press on a frame: OnMouseDown on the press, OnDragStart
-- once the cursor has moved a few pixels with the button held, and on the release OnDragStop (if a
-- drag started) and OnMouseUp. A release over the frame with no drag is a click, and is left to the
-- caller. M.cursor is in screen units, y up, as GetCursorPosition returns it.
function M.press(w)
	M.buttonDown = true
	M.dragging = nil
	if w._scripts.OnMouseDown then w._scripts.OnMouseDown(w, "LeftButton") end
end

function M.startDrag(w)
	M.dragging = w
	if w._scripts.OnDragStart then w._scripts.OnDragStart(w, "LeftButton") end
end

function M.moveCursor(dx, dy)
	M.cursor = { M.cursor[1] + dx, M.cursor[2] + dy }
end

function M.release(w)
	M.buttonDown = false
	local dragged = M.dragging
	M.dragging = nil
	if dragged and dragged._scripts.OnDragStop then dragged._scripts.OnDragStop(dragged) end
	if w and w._scripts.OnMouseUp then w._scripts.OnMouseUp(w, "LeftButton") end
	return dragged ~= nil
end

function M.fire(event, ...)
	for f in pairs(eventFrames) do
		if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
	end
end

-- Advances the clock by dt seconds as one frame: fires the timers that fall due, then every visible
-- OnUpdate script. The web demo calls it once per browser frame. Returns true while anything is
-- still scheduled or animating.
function M.step(dt)
	M.now = M.now + dt
	table.sort(timers, function(a, b) return a.due < b.due end)
	while timers[1] and timers[1].due <= M.now + 1e-9 do
		table.remove(timers, 1).fn()
	end
	local live = {}
	for w in pairs(updaters) do
		if w._scripts.OnUpdate and w:IsVisible() then live[#live + 1] = w end
	end
	for _, w in ipairs(live) do
		if w._scripts.OnUpdate and w:IsVisible() then w._scripts.OnUpdate(w, dt) end
	end
	return #timers > 0 or #live > 0
end

-- Runs the clock until nothing is scheduled and nothing is animating.
function M.runTimers()
	local dt = 1 / 30
	local ticks = 0
	while true do
		table.sort(timers, function(a, b) return a.due < b.due end)
		while timers[1] and timers[1].due <= M.now + 1e-9 do
			table.remove(timers, 1).fn()
		end
		local live = {}
		for w in pairs(updaters) do
			if w._scripts.OnUpdate and w:IsVisible() then live[#live + 1] = w end
		end
		if #live == 0 then
			if #timers == 0 then break end
			M.now = timers[1].due
		else
			M.now = M.now + dt
			for _, w in ipairs(live) do
				if w._scripts.OnUpdate and w:IsVisible() then w._scripts.OnUpdate(w, dt) end
			end
		end
		ticks = ticks + 1
		assert(ticks < 100000, "the clock never settles")
	end
end

return M
