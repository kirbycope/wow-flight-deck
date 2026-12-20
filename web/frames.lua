-- Turns the test suite's WoW API stub (tests/wow_stub.lua) into something that can be drawn. The stub
-- keeps sizes, text and textures; drawing also needs anchors, colours, fonts, layers, backdrops and
-- the tooltip, so this extends its widgets to record them, then serialises the window's frame tree
-- as JSON. Shared by the screenshot tool (tools/screenshot/dump.lua, under LuaJIT) and the web demo
-- (web/play.js, under wasmoon's Lua 5.4), so it sticks to what both dialects share.

local F = {}

local regions = {}

local function register(w, kind, template, layer, sublevel)
	w._id = #regions + 1
	w._kind = kind
	w._template = template
	w._layer = layer
	w._sublevel = sublevel or 0
	w._points = {}
	regions[#regions + 1] = w
	return w
end

local function parsePoint(self, point, a, b, c, d)
	local rel, relPoint, x, y
	if type(a) == "table" or type(a) == "string" then
		rel = type(a) == "string" and _G[a] or a
		if type(b) == "string" then
			relPoint, x, y = b, c, d
		else
			relPoint, x, y = point, b, c
		end
	else
		rel, relPoint, x, y = self._parent, point, a, b
	end
	return { point = point, rel = rel, relPoint = relPoint, x = x or 0, y = y or 0 }
end

local extended = false

local function extendWidgets(Widget)
	if extended then return end
	extended = true

	local createTexture = Widget.CreateTexture
	function Widget:CreateTexture(_, layer, _, sublevel)
		return register(createTexture(self), "Texture", nil, layer or "ARTWORK", sublevel)
	end

	local createFontString = Widget.CreateFontString
	function Widget:CreateFontString(_, layer, template)
		local fs = register(createFontString(self), "FontString", template, layer or "ARTWORK")
		fs._justifyH = "CENTER"
		fs._shadow = true
		return fs
	end

	function Widget:SetPoint(point, ...)
		self._points = self._points or {}
		self._points[point] = parsePoint(self, point, ...)
		self._point = { point, ... }
	end
	function Widget:ClearAllPoints() self._points = {} end
	function Widget:SetAllPoints(other)
		local o = other or self._parent
		self._points = {
			TOPLEFT = { point = "TOPLEFT", rel = o, relPoint = "TOPLEFT", x = 0, y = 0 },
			BOTTOMRIGHT = { point = "BOTTOMRIGHT", rel = o, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
		}
	end
	function Widget:SetSize(w, h) self._w, self._h, self._setW, self._setH = w, h, true, true end
	function Widget:SetWidth(w) self._w, self._setW = w, true end
	function Widget:SetHeight(h) self._h, self._setH = h, true end
	function Widget:SetScale(s) self._scale = s end
	function Widget:GetScale() return self._scale or 1 end
	function Widget:SetParent(p) self._parent = p end

	function Widget:SetColorTexture(r, g, b, a) self._texture, self._color = nil, { r, g, b, a or 1 } end
	function Widget:SetTexture(t) self._texture, self._color = t, nil end
	function Widget:SetVertexColor(r, g, b, a) self._vertex = { r, g, b, a or 1 } end
	function Widget:SetBlendMode(mode) self._blend = mode end
	function Widget:SetRotation(radians) self._rotation = radians end
	function Widget:GetRotation() return self._rotation or 0 end

	function Widget:SetTextColor(r, g, b, a) self._textColor = { r, g, b, a or 1 } end
	function Widget:SetFont(_, size, flags) self._fontSize, self._fontFlags = size, flags end
	function Widget:GetFont() return "Fonts\\FRIZQT__.TTF", self._fontSize or 12, self._fontFlags end
	function Widget:SetJustifyH(j) self._justifyH = j end
	function Widget:SetShadowOffset(x, y) self._shadow = not (x == 0 and y == 0) end

	function Widget:SetBackdrop(b) self._backdrop = b end
	function Widget:SetBackdropColor(r, g, b, a) self._bdColor = { r, g, b, a or 1 } end
	function Widget:SetBackdropBorderColor(r, g, b, a) self._bdBorder = { r, g, b, a or 1 } end

	function Widget:EnableMouse(on) self._mouse = on and true or false end
end

-- GameTooltip keeps its owner, anchor and lines, and SetOwner starts it afresh, as in the client.
local function extendTooltip(tip)
	tip._shown = false
	tip._lines = {}
	function tip:SetOwner(owner, anchor)
		self._owner, self._anchor, self._lines = owner, anchor or "ANCHOR_RIGHT", {}
	end
	function tip:ClearLines() self._lines = {} end
	function tip:AddLine(text, r, g, b)
		self._lines[#self._lines + 1] = { left = tostring(text or ""), lc = { r or 1, g or 0.82, b or 0 } }
	end
	function tip:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
		self._lines[#self._lines + 1] = {
			left = tostring(left or ""), lc = { lr or 1, lg or 1, lb or 1 },
			right = tostring(right or ""), rc = { rr or 1, rg or 1, rb or 1 },
		}
	end
	local hide = tip.Hide
	function tip:Hide()
		hide(self)
		self._owner = nil
	end
end

-- Call after wow.reset(): records every widget created from here on.
function F.install(wow)
	regions = {}
	extendWidgets(getmetatable(UIParent))
	extendTooltip(GameTooltip)

	local createFrame = CreateFrame
	CreateFrame = function(kind, frameName, parent, template)
		local w = createFrame(kind, frameName, parent)
		-- A real frame starts with no size; the stub copies its parent's only for its own tests.
		w._w, w._h = 0, 0
		register(w, kind, template)
		if template == "UIPanelCloseButton" then
			w:SetSize(32, 32)
			w:SetScript("OnClick", function(self) self:GetParent():Hide() end)
		end
		return w
	end

	-- outlined() asks GameFontNormal for its font file.
	GameFontNormal = { GetFont = function() return "Fonts\\FRIZQT__.TTF", 12, "" end }
end

-- Loads the addon's TOC files into the stub as the client does. read(path) returns a file's text.
function F.loadAddon(wow, read)
	local ns = {}
	for line in read("FlightDeck/FlightDeck.toc"):gmatch("[^\r\n]+") do
		if line:match("%.lua$") then
			local chunk = assert(load(read("FlightDeck/" .. line), "@FlightDeck/" .. line))
			chunk("FlightDeck", ns)
		end
	end
	wow.fire("ADDON_LOADED", "FlightDeck")
	wow.fire("PLAYER_ENTERING_WORLD")
	wow.runTimers()
	return ns
end

-- Park-Miller, so the same seed deals the same cards.
function F.seed(ns, seed)
	local state = seed
	ns.Logic.random = function(n)
		state = (state * 16807) % 2147483647
		return (state % n) + 1
	end
	math.randomseed(seed)
end

function F.region(id)
	return regions[id]
end

---------------------------------------------------------------------------------------------------
-- JSON

local function encode(v, out)
	local t = type(v)
	if t == "nil" then
		out[#out + 1] = "null"
	elseif t == "boolean" then
		out[#out + 1] = tostring(v)
	elseif t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then v = 0 end
		local s = string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", "")
		if s == "" or s == "-" or s == "-0" then s = "0" end
		out[#out + 1] = s
	elseif t == "string" then
		out[#out + 1] = '"' .. v:gsub('[%c"\\]', function(c)
			if c == "\n" then return "\\n" end
			if c == '"' then return '\\"' end
			if c == "\\" then return "\\\\" end
			return string.format("\\u%04x", c:byte())
		end) .. '"'
	elseif t == "table" then
		if #v > 0 or next(v) == nil then
			out[#out + 1] = "["
			for i, x in ipairs(v) do
				if i > 1 then out[#out + 1] = "," end
				encode(x, out)
			end
			out[#out + 1] = "]"
		else
			local keys = {}
			for k in pairs(v) do keys[#keys + 1] = tostring(k) end
			table.sort(keys)
			out[#out + 1] = "{"
			for i, k in ipairs(keys) do
				if i > 1 then out[#out + 1] = "," end
				encode(k, out)
				out[#out + 1] = ":"
				encode(v[k], out)
			end
			out[#out + 1] = "}"
		end
	end
end

function F.json(v)
	local out = {}
	encode(v, out)
	return table.concat(out)
end

---------------------------------------------------------------------------------------------------
-- The frame tree

local function under(w, root)
	while w do
		if w == root then return true end
		w = w._parent
	end
	return false
end

local function copyBackdrop(b)
	if not b then return nil end
	local c = { bgFile = b.bgFile, edgeFile = b.edgeFile, edgeSize = b.edgeSize }
	if b.insets then
		c.insets = { left = b.insets.left, right = b.insets.right, top = b.insets.top, bottom = b.insets.bottom }
	end
	return c
end

-- Every region under root, hidden ones included (a visible region can be anchored to a hidden one).
-- Hidden regions carry only what anchoring needs.
function F.snapshot(root, extra)
	local list = {}
	for _, w in ipairs(regions) do
		if under(w, root) then
			local points = {}
			for _, p in pairs(w._points) do
				points[#points + 1] = {
					point = p.point, relPoint = p.relPoint, x = p.x, y = p.y,
					rel = p.rel and p.rel._id or nil,
				}
			end
			table.sort(points, function(a, b) return a.point < b.point end)
			local isFrame = w._kind ~= "Texture" and w._kind ~= "FontString"
			local text = w._text
			if text == "" then text = nil end
			local visible = w:IsVisible()
			local r = {
				id = w._id,
				visible = visible,
				kind = w._kind,
				frame = isFrame,
				parent = w._parent and w._parent._id or nil,
				template = w._template,
				points = points,
				w = w._setW and w._w or nil,
				h = w._setH and w._h or nil,
				scale = w._scale,
				text = (w._kind == "FontString") and text or nil,
				fontSize = w._fontSize,
				fontFlags = w._fontFlags,
			}
			if visible then
				r.layer = w._layer
				r.sublevel = w._sublevel
				r.level = isFrame and w._level or nil
				r.alpha = w._alpha
				r.enabled = w._enabled
				r.text = text
				r.textColor = w._textColor
				r.justifyH = w._justifyH
				r.shadow = w._shadow
				r.texture = w._texture
				r.color = w._color
				r.vertex = w._vertex
				r.blend = w._blend
				r.rotation = w._rotation
				r.backdrop = copyBackdrop(w._backdrop)
				r.bdColor = w._bdColor
				r.bdBorder = w._bdBorder
				if isFrame then
					local s = w._scripts
					r.click = (s.OnClick or s.OnMouseDown) and true or nil
					r.hover = (s.OnEnter or s.OnLeave) and true or nil
					r.drag = s.OnDragStart and true or nil
				end
			end
			list[#list + 1] = r
		end
	end

	local tip
	local gt = GameTooltip
	if gt and gt._shown and gt._owner and gt._owner._id and #gt._lines > 0 then
		tip = { owner = gt._owner._id, anchor = gt._anchor, lines = gt._lines }
	end

	local out = { root = root._id, rootVisible = root:IsShown(), regions = list, tooltip = tip }
	for k, v in pairs(extra or {}) do out[k] = v end
	return F.json(out)
end

return F
