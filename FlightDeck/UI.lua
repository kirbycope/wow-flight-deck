-- The Flight Deck window. Each card on the table has its own frame, bound to that card's table, so a
-- card can be followed as it is dealt from the deck, lifted, sorted, played, scored and thrown away.
-- Positions are kept in table coordinates (b.x, b.y = top left at scale 1) and applied by place().
-- While an animation is running the window is `busy`: input is ignored and Refresh() leaves the
-- numbers alone, so the counters the animation is ticking are not overwritten by the final values.

local ADDON, ns = ...
local L, A, Fire, Backs = ns.Logic, ns.Anim, ns.Fire, ns.CardBacks

local UI = {}
ns.UI = UI

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local SUIT_TEX = { MEDIA .. "spade", MEDIA .. "heart", MEDIA .. "club", MEDIA .. "diamond" }
-- The same suits drawn upside down, for a card's bottom corner. Baked rather than turned, because
-- the client drops a texture's rotation whenever its file is set again.
local SUIT_TEX_LOW = { MEDIA .. "spade_low", MEDIA .. "heart_low", MEDIA .. "club_low", MEDIA .. "diamond_low" }
local SUIT_COLOR = {
	{ 0.10, 0.10, 0.14 },
	{ 0.80, 0.10, 0.12 },
	{ 0.10, 0.10, 0.14 },
	{ 0.80, 0.10, 0.12 },
}
local CARD_FACE = { 0.97, 0.95, 0.88 }
local CARD_GROUNDED = { 0.55, 0.55, 0.58 }
local GOLD = { 1.0, 0.82, 0.0 }
local CHIP_BLUE = { 0.40, 0.70, 1.0 }
local MULT_RED = { 1.0, 0.33, 0.33 }

local W, H = 800, 480
local LEFT_W = 210
local TABLE_W = W - LEFT_W - 24 -- the card table is anchored, so its width is known up front
local CARD_W, CARD_H, CARD_GAP = 64, 92, 6
local RAISE, HOVER = 18, 5
local HAND_Y = -168              -- top of a resting hand card, table coordinates
local PLAY_Y = -22               -- top of a played card
local DECK_X, DECK_Y = TABLE_W - CARD_W - 4, -8
local DISCARD_X = TABLE_W + 20   -- discards fly off past the right edge
local PLAY_AREA_W = DECK_X - 12  -- the played row centres left of the deck
local SLOT_X0, SLOT_Y, SLOT_GAP = LEFT_W + 12, -52, 50
local FIRE_X0, FIRE_X1, FIRE_Y = 22, LEFT_W - 6, -270 -- along the foot of the Chips x Mult blocks
local ITEM_W, ITEM_H, ITEM_GAP, ITEM_Y = 172, 168, 12, -66 -- the shop's item panels, table coordinates
local SIGN_W, SIGN_H, SIGN_Y = LEFT_W - 32, 84, -8         -- the SHOP marquee, top of the left panel
local INNER_W = LEFT_W - 32                                 -- width of the left panel's plates
local CHIP_BLOCK = { 0.13, 0.42, 0.80 }
local MULT_BLOCK = { 0.80, 0.19, 0.17 }
local GILT = { 0.86, 0.66, 0.26 }
local GILT_DIM = { 0.55, 0.40, 0.18 }
-- The shop's marquee: a gilt-edged wooden sign with lamps round it. No other screen has one.
local SIGN = { board = { 0.30, 0.17, 0.07 }, inner = { 0.16, 0.08, 0.03 }, edge = GILT,
	on = { 1.0, 0.86, 0.45 }, halo = { 1.0, 0.7, 0.3 }, text = GOLD }
local LAMP_OFF = { 0.3, 0.18, 0.08 }

local frame
local busy = false
local choosing = false
local optionsOpen = false
local sellSlot = nil -- the trinket slot picked out for selling, which shows the Sell button -- the Card Backs board is open; it holds `busy` while it is
local selected = {}   -- [card] = true
local cardFrames = {} -- [card] = frame
local pool = {}
local hovered         -- the card frame under the mouse
local drag            -- the card or trinket being dragged into a new place, see "Dragging"

local function fmt(n)
	n = math.floor((n or 0) + 0.5)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	return tostring(n)
end

local function trimNumber(x)
	if x == math.floor(x) then return tostring(x) end
	return string.format("%.1f", x)
end

-- The two readout blocks: chips on blue, mult on red. nil empties them.
local function SetReadout(chips, mult)
	frame.chipsText:SetText(chips and fmt(chips) or "0")
	frame.multText:SetText(mult and trimNumber(mult) or "0")
end

local function chipsMult(chips, mult)
	return string.format("|cff66b3ff%s|r  x  |cffff5555%s|r", fmt(chips), trimNumber(mult))
end

local function sound(kit)
	if SOUNDKIT and SOUNDKIT[kit] and PlaySound then PlaySound(SOUNDKIT[kit]) end
end

local function run()
	return ns.Core.GetRun()
end

local function selectedList(r)
	local list = {}
	for i, card in ipairs(r.round.hand) do
		if selected[card] then list[#list + 1] = i end
	end
	return list
end

local function selectedCount()
	local n = 0
	for _ in pairs(selected) do n = n + 1 end
	return n
end

local function text(parent, template, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY", template or "GameFontHighlight")
	fs:SetJustifyH("LEFT")
	return fs
end

local function outlined(fs, size)
	local path = GameFontNormal and GameFontNormal:GetFont()
	if path then fs:SetFont(path, size, "OUTLINE") end
end

local function button(parent, label, width, onClick)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(width or 110, 24)
	b:SetText(label)
	b:SetScript("OnClick", onClick)
	return b
end

local function panel(parent, r, g, b, a)
	local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	p:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	p:SetBackdropColor(r, g, b, a)
	p:SetBackdropBorderColor(0, 0, 0, 0.7)
	return p
end

local function iconPath(name)
	return "Interface\\Icons\\" .. (name or "INV_Misc_QuestionMark")
end

-- A dark inset with a thin gilt edge, for a number or a line of text.
local function plate(parent, w, h)
	local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	p:SetSize(w, h)
	p:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	p:SetBackdropColor(0.06, 0.04, 0.02, 0.85)
	p:SetBackdropBorderColor(GILT_DIM[1], GILT_DIM[2], GILT_DIM[3], 1)
	return p
end

-- A dark board for the table: the cash-out, the end of the run, the card backs. An optional title bar
-- runs across the top in a colour of its own.
local function board(parent, w, h, title, color)
	local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	b:SetSize(w, h)
	b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 2 })
	b:SetBackdropColor(0.09, 0.08, 0.07, 1)
	b:SetBackdropBorderColor(GILT_DIM[1], GILT_DIM[2], GILT_DIM[3], 1)
	if title then
		b.bar = b:CreateTexture(nil, "ARTWORK")
		b.bar:SetPoint("TOPLEFT", 6, -6)
		b.bar:SetPoint("TOPRIGHT", -6, -6)
		b.bar:SetHeight(30)
		local c = color or { 0.3, 0.2, 0.1 }
		b.bar:SetColorTexture(c[1], c[2], c[3], 1)
		b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
		outlined(b.title, 18)
		b.title:SetPoint("CENTER", b.bar, "CENTER", 0, 0)
		b.title:SetText(title)
	end
	return b
end

-- A round token, like a chip on the table: a disc in a colour, an icon on it, and a gilt ring.
local function token(parent, size)
	local t = CreateFrame("Frame", nil, parent)
	t:SetSize(size, size)
	t.disc = t:CreateTexture(nil, "ARTWORK", nil, 1)
	t.disc:SetTexture(MEDIA .. "back_disc")
	t.disc:SetAllPoints()
	t.icon = t:CreateTexture(nil, "ARTWORK", nil, 2)
	t.icon:SetSize(size * 0.62, size * 0.62)
	t.icon:SetPoint("CENTER")
	t.ring = t:CreateTexture(nil, "ARTWORK", nil, 3)
	t.ring:SetTexture(MEDIA .. "back_ring")
	t.ring:SetAllPoints()
	t.ring:SetVertexColor(GILT[1], GILT[2], GILT[3])
	return t
end

local function SetToken(t, icon, color)
	t.icon:SetTexture(iconPath(icon))
	t.disc:SetVertexColor(color[1] * 0.6, color[2] * 0.6, color[3] * 0.6)
end

---------------------------------------------------------------------------------------------------
-- Card backs: the chosen design (a pattern and a mount's crest in a medallion, in a gilt frame)
-- on a field in the colour of the leg.

local function chosenBack()
	local def = Backs.Get(ns.Core.GetCardBack())
	if not Backs.Unlocked(def, ns.Core.GetStats(), ns.Core.GetRun()) then def = Backs.LIST[1] end
	return def
end

-- Builds the layers of a card back inside parent, inset from its edge. scale sizes the medallion.
local function BuildBack(parent, inset, scale)
	scale = scale or 1
	local k = {}
	local function tex(sub, path)
		local t = parent:CreateTexture(nil, "OVERLAY", nil, sub)
		if path then t:SetTexture(MEDIA .. path) end
		k[#k + 1] = t
		return t
	end
	local function fill(t)
		t:SetPoint("TOPLEFT", inset, -inset)
		t:SetPoint("BOTTOMRIGHT", -inset, inset)
		return t
	end
	local function medal(t, size)
		t:SetSize(size * scale, size * scale)
		t:SetPoint("CENTER")
		return t
	end
	k.field = fill(tex(1))
	k.pattern = fill(tex(2))
	k.frame = fill(tex(3, "back_frame"))
	k.frame:SetVertexColor(GILT[1], GILT[2], GILT[3])
	k.star = medal(tex(4, "back_star"), 38)
	k.star:SetVertexColor(GILT[1], GILT[2], GILT[3])
	k.star:SetAlpha(0.85)
	k.disc = medal(tex(5, "back_disc"), 27)
	k.icon = medal(tex(6), 19)
	k.ring = medal(tex(7, "back_ring"), 27)
	k.ring:SetVertexColor(GILT[1], GILT[2], GILT[3])
	return k
end

local function PaintBack(k, def, leg)
	local c = Backs.Color(leg)
	k.field:SetColorTexture(c[1], c[2], c[3], 1)
	k.pattern:SetTexture(MEDIA .. "back_" .. def.pattern)
	k.pattern:SetVertexColor(math.min(1, c[1] * 1.7 + 0.08), math.min(1, c[2] * 1.7 + 0.08), math.min(1, c[3] * 1.7 + 0.08))
	k.pattern:SetAlpha(0.35)
	k.disc:SetVertexColor(c[1] * 0.45, c[2] * 0.45, c[3] * 0.45)
	k.icon:SetTexture(iconPath(def.icon))
end

local function ShowBack(k, shown)
	for _, t in ipairs(k) do t:SetShown(shown) end
end

local function DimBack(k, alpha)
	for _, t in ipairs(k) do t:SetAlpha(t == k.pattern and 0.35 * alpha or t == k.star and 0.85 * alpha or alpha) end
end

---------------------------------------------------------------------------------------------------
-- Signboards: a gilt-edged board with a ring of lamps, used for the leg, the shop, the banners and
-- the ending, so the whole window speaks one language.

-- Lamp centres clockwise from the top left, so a chase runs round the board.
local function lampPositions(w, h)
	local pts, step, inset = {}, 18, 7
	local nx = math.floor((w - 2 * inset) / step)
	local x0 = (w - nx * step) / 2
	local ny = math.max(0, math.floor((h - 2 * inset) / step) - 1)
	local function side(k) return -(inset + k * (h - 2 * inset) / (ny + 1)) end
	for k = 0, nx do pts[#pts + 1] = { x0 + k * step, -inset } end
	for k = 1, ny do pts[#pts + 1] = { w - inset, side(k) } end
	for k = nx, 0, -1 do pts[#pts + 1] = { x0 + k * step, -(h - inset) } end
	for k = ny, 1, -1 do pts[#pts + 1] = { inset, side(k) } end
	return pts
end

local function SetLamp(sign, l, on)
	local c = on and SIGN.on or LAMP_OFF
	l.core:SetVertexColor(c[1], c[2], c[3])
	l.halo:SetVertexColor(SIGN.halo[1], SIGN.halo[2], SIGN.halo[3])
	l.halo:SetAlpha(on and 0.9 or 0)
end

local function SetLamps(sign, on)
	for _, l in ipairs(sign.lamps) do SetLamp(sign, l, on) end
end

local function SignText(sign, label, size)
	outlined(sign.text, size or 22)
	sign.text:SetText(label)
end

local function MakeSign(parent, w, h)
	local sign = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	sign:SetSize(w, h)
	sign:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 3 })
	sign:SetBackdropColor(SIGN.board[1], SIGN.board[2], SIGN.board[3], 1)
	sign:SetBackdropBorderColor(SIGN.edge[1], SIGN.edge[2], SIGN.edge[3], 1)
	sign.inner = sign:CreateTexture(nil, "BACKGROUND", nil, 1)
	sign.inner:SetColorTexture(SIGN.inner[1], SIGN.inner[2], SIGN.inner[3], 1)
	sign.inner:SetPoint("TOPLEFT", 15, -15)
	sign.inner:SetPoint("BOTTOMRIGHT", -15, 15)
	sign.trim = sign:CreateTexture(nil, "BACKGROUND", nil, 2)
	sign.trim:SetPoint("TOPLEFT", sign.inner, "TOPLEFT", 0, 0)
	sign.trim:SetPoint("TOPRIGHT", sign.inner, "TOPRIGHT", 0, 0)
	sign.trim:SetHeight(1)
	sign.trim:SetColorTexture(SIGN.edge[1], SIGN.edge[2], SIGN.edge[3], 0.6)
	sign.text = sign:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	sign.text:SetTextColor(SIGN.text[1], SIGN.text[2], SIGN.text[3])
	sign.text:SetPoint("CENTER", 0, -1)
	sign.lamps = {}
	for i, pt in ipairs(lampPositions(w, h)) do
		local halo = sign:CreateTexture(nil, "ARTWORK", nil, 1)
		halo:SetTexture(MEDIA .. "glow")
		halo:SetBlendMode("ADD")
		halo:SetSize(18, 18)
		halo:SetPoint("CENTER", sign, "TOPLEFT", pt[1], pt[2])
		local core = sign:CreateTexture(nil, "ARTWORK", nil, 2)
		core:SetTexture(MEDIA .. "glow")
		core:SetSize(8, 8)
		core:SetPoint("CENTER", sign, "TOPLEFT", pt[1], pt[2])
		sign.lamps[i] = { halo = halo, core = core }
	end
	SetLamps(sign, true)
	return sign
end

-- Runs a sign's lamps for a moment, then leaves them still: "fill" lights them one by one round the
-- board and then chases, "chase" steps every third lamp round.
-- Not a tween, so it never holds up a click, and it stops by itself, so an idle sign costs nothing
-- per frame. Instant speed jumps straight to the end.
local function RunLamps(sign, mode, dur)
	local lamps, n = sign.lamps, #sign.lamps
	local fill = mode == "fill" and 0.6 or 0
	local total = fill + (dur or 1.6)
	if A.speed <= 0 then
		sign.running = nil
		sign:SetScript("OnUpdate", nil)
		SetLamps(sign, true)
		return
	end
	local t = 0
	sign.running = true
	sign:SetScript("OnUpdate", function(self, elapsed)
		t = t + elapsed
		local u = t / A.speed
		if u >= total then
			self.running = nil
			self:SetScript("OnUpdate", nil)
			SetLamps(self, true)
		elseif u < fill then
			local lit = math.floor(u / fill * n)
			for i, l in ipairs(lamps) do SetLamp(self, l, i <= lit) end
		else
			local phase = math.floor((u - fill) * 14)
			for i, l in ipairs(lamps) do SetLamp(self, l, (i + phase) % 3 == 0) end
		end
	end)
end

function UI.Message(msg, r, g, b)
	if not frame then return end
	frame.message:SetText(msg or "")
	frame.message:SetTextColor(r or 1, g or 1, b or 1)
end

local function warn(msg)
	UI.Message(msg, 1, 0.5, 0.3)
end

---------------------------------------------------------------------------------------------------
-- Card frames

-- Applies b.x, b.y (top left at scale 1), b.sc (scale about the centre) and b.sx (horizontal
-- squash about the centre, for the flip). SetPoint offsets are in the frame's own scaled units,
-- hence the division by sc.
-- Lays out a card's face about its centre: squashed across by b.sx (a flip) and turned by b.rot
-- (a wobble). A frame cannot rotate, so each part turns on its own and moves round the centre.
local function layoutFace(b)
	local sx = math.max(0.02, b.sx or 1)
	local rot = b.rot or 0
	local c, s = math.cos(rot), math.sin(rot)
	for _, part in ipairs(b.faceParts) do
		local x, y = part.x * sx, part.y
		local cx, cy = x * c - y * s, x * s + y * c
		local turn = (part.turn or 0) + rot
		part.r:ClearAllPoints()
		if part.text then
			-- The client turns a FontString about its top-left corner, not its centre, so anchor that
			-- corner where it has to be for the turned box to come out centred on (cx, cy).
			local hw, hh = part.text[1] / 2, part.text[2] / 2
			local tc, ts = math.cos(turn), math.sin(turn)
			part.r:SetPoint("TOPLEFT", b, "CENTER", cx - (hw * tc + hh * ts), cy - (hw * ts - hh * tc))
		else
			part.r:SetPoint("CENTER", b, "CENTER", cx, cy)
		end
		if part.squash then part.r:SetSize(part.w * sx, part.h) end
		part.r:SetRotation(turn)
	end
end

local function place(b)
	local sc = math.max(0.05, b.sc or 1)
	local sx = math.max(0.02, b.sx or 1)
	b:SetScale(sc)
	b:SetWidth(CARD_W * sx)
	local left = b.x + CARD_W / 2 - CARD_W * sx * sc / 2
	local top = b.y - CARD_H / 2 + CARD_H * sc / 2
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", frame.table, "TOPLEFT", left / sc, top / sc)
	if b.faceParts then layoutFace(b) end
end

local function SetFaceUp(b, up)
	b.faceUp = up
	ShowBack(b.backParts, not up)
	b.rank:SetShown(up)
	b.rankLow:SetShown(up)
	b.small:SetShown(up)
	b.smallLow:SetShown(up)
	b.big:SetShown(up)
end

local function SetBorder(b)
	if b.card and selected[b.card] then
		b.edge:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	else
		b.edge:SetVertexColor(0.3, 0.3, 0.3)
	end
end

local function SetCard(b, card, grounded)
	b.card = card
	local c = SUIT_COLOR[card.s]
	local name = L.RankName(card.r)
	b.rank:SetText(name)
	b.rank:SetTextColor(c[1], c[2], c[3])
	b.rankLow:SetText(name)
	b.rankLow:SetTextColor(c[1], c[2], c[3])
	b.small:SetTexture(SUIT_TEX[card.s])
	b.small:SetVertexColor(c[1], c[2], c[3])
	b.smallLow:SetTexture(SUIT_TEX_LOW[card.s])
	b.smallLow:SetVertexColor(c[1], c[2], c[3])
	b.big:SetTexture(SUIT_TEX[card.s])
	b.big:SetVertexColor(c[1], c[2], c[3])
	if b.faceParts then layoutFace(b) end
	local face = grounded and CARD_GROUNDED or CARD_FACE
	b.face:SetVertexColor(face[1], face[2], face[3])
	b.grounded = grounded
	SetBorder(b)
end

local OnCardClick, OnCardEnter, OnCardLeave
local StartDrag, EndDrag
local RefreshPanels

local function CreateCard(parent)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(CARD_W, CARD_H)
	-- The face and its edge are textures (tools/make_cards.py), not a backdrop, so they can turn.
	b.face = b:CreateTexture(nil, "BACKGROUND")
	b.face:SetTexture(MEDIA .. "card_face")
	b.edge = b:CreateTexture(nil, "BORDER")
	b.edge:SetTexture(MEDIA .. "card_edge")
	local INDEX_W, INDEX_H = 26, 18
	local function index(fs)
		fs:SetSize(INDEX_W, INDEX_H)
		fs:SetJustifyH("LEFT")
		fs:SetJustifyV("TOP")
		fs:SetShadowOffset(0, 0)
		return fs
	end
	b.rank = index(b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"))
	b.small = b:CreateTexture(nil, "OVERLAY")
	b.small:SetSize(12, 12)
	-- The pip sits in the middle of the face, like a real card's.
	b.big = b:CreateTexture(nil, "ARTWORK")
	b.big:SetSize(26, 26)
	-- The bottom corner repeats the top one turned upside down, so the card reads the same both ways.
	b.rankLow = index(b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"))
	b.smallLow = b:CreateTexture(nil, "OVERLAY")
	b.smallLow:SetSize(12, 12)
	-- Where each part sits, as an offset from the card's centre (y up), and how it is turned.
	b.faceParts = {
		{ r = b.face, x = 0, y = 0, w = CARD_W, h = CARD_H, squash = true },
		{ r = b.edge, x = 0, y = 0, w = CARD_W, h = CARD_H, squash = true },
		{ r = b.rank, x = -12, y = 31, text = { INDEX_W, INDEX_H } },
		{ r = b.small, x = -18, y = 15 },
		{ r = b.big, x = 0, y = 0 },
		{ r = b.rankLow, x = 12, y = -31, turn = math.pi, text = { INDEX_W, INDEX_H } },
		{ r = b.smallLow, x = 18, y = -15 },
	}
	b.backParts = BuildBack(b, 3)
	b:SetScript("OnClick", function(self) OnCardClick(self) end)
	b:SetScript("OnEnter", function(self) OnCardEnter(self) end)
	b:SetScript("OnLeave", function(self) OnCardLeave(self) end)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnMouseDown", function(self) self.dragged = nil end)
	b:SetScript("OnDragStart", function(self) StartDrag(self, "card") end)
	b:SetScript("OnDragStop", function() EndDrag() end)
	b.x, b.y, b.sc, b.sx = 0, 0, 1, 1
	return b
end

local function Acquire(card, x, y, faceUp)
	local b = table.remove(pool) or CreateCard(frame.table)
	b.free = false
	PaintBack(b.backParts, chosenBack(), run().leg)
	SetCard(b, card, L.IsGrounded(run(), card))
	SetFaceUp(b, faceUp)
	b.x, b.y, b.sc, b.sx = x, y, 1, 1
	b:SetAlpha(1)
	b:SetFrameLevel(frame.table:GetFrameLevel() + 4)
	b:EnableMouse(true)
	place(b)
	b:Show()
	cardFrames[card] = b
	return b
end

local function Release(b)
	if b.free then return end
	A.Cancel(b.moveTw)
	A.Cancel(b.fadeTw)
	A.Cancel(b.flipTw)
	A.Cancel(b.wobbleTw)
	b.wobbleTw, b.rot = nil, 0
	if b.card and cardFrames[b.card] == b then cardFrames[b.card] = nil end
	if hovered == b then hovered = nil end
	b.card = nil
	b.free = true
	b:Hide()
	pool[#pool + 1] = b
end

local function ReleaseAll()
	local list = {}
	for _, b in pairs(cardFrames) do list[#list + 1] = b end
	for _, b in ipairs(list) do Release(b) end
	hovered = nil
end

local function Move(b, x, y, dur, opts)
	opts = opts or {}
	A.Cancel(b.moveTw)
	if not dur then
		b.x, b.y = x, y
		place(b)
		return
	end
	local x0, y0
	local userStart = opts.onStart
	b.moveTw = A.Tween(dur, function(p)
		b.x, b.y = A.Lerp(x0, x, p), A.Lerp(y0, y, p)
		place(b)
	end, {
		delay = opts.delay, ease = opts.ease, onDone = opts.onDone,
		onStart = function()
			x0, y0 = b.x, b.y
			if userStart then userStart() end
		end,
	})
end

-- Turns a card face down to face up (or back) by squashing it to nothing and out again.
local function Flip(b, toFaceUp, dur, opts)
	opts = opts or {}
	A.Cancel(b.flipTw)
	b.flipTw = A.Tween(dur, function(_, p)
		if p < 0.5 then
			b.sx = 1 - p * 2
		else
			if b.faceUp ~= toFaceUp then SetFaceUp(b, toFaceUp) end
			b.sx = p * 2 - 1
		end
		place(b)
	end, { delay = opts.delay, ease = "linear", onDone = opts.onDone })
end

-- A quick hop and settle. A second bump on a card still hopping starts from where it rests.
local function Bump(b, height, dur, delay)
	local tw
	tw = A.Tween(dur or 0.22, function(_, p)
		b.y = b.bumpBase + (height or 14) * math.sin(math.pi * p)
		b.sc = 1 + 0.12 * math.sin(math.pi * p)
		place(b)
	end, { delay = delay, ease = "linear",
		onStart = function()
			if b.bumpTw then
				A.Cancel(b.bumpTw)
			else
				b.bumpBase = b.y
			end
			b.bumpTw = tw
		end,
		onDone = function()
			b.y, b.sc = b.bumpBase, 1
			b.bumpTw, b.bumpBase = nil, nil
			place(b)
		end })
end

-- A side-to-side shake that dies away: a big one for a grounded card, a little one as a card scores.
-- A second shake on a card still shaking starts from where it rests, like Bump.
local function Shake(b, amp, dur)
	local tw
	tw = A.Tween(dur or 0.3, function(_, p)
		b.x = b.shakeBase + (amp or 5) * math.sin(p * math.pi * 6) * (1 - p)
		place(b)
	end, { ease = "linear",
		onStart = function()
			if b.shakeTw then
				A.Cancel(b.shakeTw)
			else
				b.shakeBase = b.x
			end
			b.shakeTw = tw
		end,
		onDone = function()
			b.x = b.shakeBase
			b.shakeTw, b.shakeBase = nil, nil
			place(b)
		end })
end

-- A little rotating shake as a card scores: it rocks one way and the other and settles square.
local function Wobble(b, amp, dur)
	local tw
	tw = A.Tween(dur or 0.4, function(_, p)
		b.rot = (amp or 0.14) * math.sin(p * math.pi * 4) * (1 - p)
		place(b)
	end, { ease = "linear",
		onStart = function()
			if b.wobbleTw then A.Cancel(b.wobbleTw) end
			b.wobbleTw = tw
		end,
		onDone = function()
			b.rot, b.wobbleTw = 0, nil
			place(b)
		end })
end

---------------------------------------------------------------------------------------------------
-- Layout

local function handTargets(cards)
	local n = #cards
	local total = n * CARD_W + math.max(0, n - 1) * CARD_GAP
	local x0 = math.max(0, (TABLE_W - total) / 2)
	local t = {}
	for i, card in ipairs(cards) do
		local y = HAND_Y
		if selected[card] then y = y + RAISE end
		local b = cardFrames[card]
		if b and b == hovered then y = y + HOVER end
		t[i] = { x = x0 + (i - 1) * (CARD_W + CARD_GAP), y = y }
	end
	return t
end

local function framedHand(r)
	local list = {}
	for _, card in ipairs(r.round.hand) do
		if cardFrames[card] then list[#list + 1] = card end
	end
	return list
end

-- Slides every framed hand card to its slot. dur nil snaps.
local function LayoutHand(cards, dur, delay)
	local targets = handTargets(cards)
	for i, card in ipairs(cards) do
		local b = cardFrames[card]
		if b and not (drag and drag.w == b) then Move(b, targets[i].x, targets[i].y, dur, { delay = delay }) end
	end
end

local function PaintDeck()
	local deck, leg = frame.deck, run().leg
	PaintBack(deck.backParts, chosenBack(), leg)
	local c = Backs.Color(leg)
	for _, under in ipairs(deck.under) do under:SetColorTexture(c[1] * 0.55, c[2] * 0.55, c[3] * 0.55, 1) end
end

local function SetDeckCount(n)
	frame.deckCount:SetText(n)
	frame.deck:SetShown(n > 0)
	frame.deckCount:SetShown(n > 0)
	PaintDeck()
end

-- Deals every hand card that has no frame yet from the deck, face down, flipping as it lands.
-- Cards already on the table slide over to make room. Returns how long it all takes.
local function DealNew(delay0)
	local r = run()
	local hand = r.round.hand
	local targets = handTargets(hand)
	local newCount = 0
	for _, card in ipairs(hand) do
		if not cardFrames[card] then newCount = newCount + 1 end
	end
	local shown = #r.round.pile + newCount
	SetDeckCount(shown)
	local k = 0
	for i, card in ipairs(hand) do
		local b = cardFrames[card]
		local tx, ty = targets[i].x, targets[i].y
		if b then
			Move(b, tx, ty, 0.25, { delay = delay0 })
		else
			b = Acquire(card, DECK_X, DECK_Y, false)
			b:SetFrameLevel(frame.table:GetFrameLevel() + 4 + i)
			local d = delay0 + k * 0.07
			Move(b, tx, ty, 0.32, { delay = d, ease = "out", onStart = function()
				shown = shown - 1
				SetDeckCount(shown)
				sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			end })
			Flip(b, true, 0.32, { delay = d })
			k = k + 1
		end
	end
	return delay0 + math.max(0, k - 1) * 0.07 + 0.34
end

---------------------------------------------------------------------------------------------------
-- Floating text and banners

local floats = {}

local function Float(msg, color, x, y, size, opts)
	opts = opts or {}
	local fs = table.remove(floats)
	if not fs then
		fs = frame.fx:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	end
	outlined(fs, size or 18)
	fs:SetText(msg)
	fs:SetTextColor(color[1], color[2], color[3])
	fs:ClearAllPoints()
	fs:SetPoint("CENTER", frame.table, "TOPLEFT", x, y)
	fs:SetAlpha(1)
	fs:Show()
	local rise = opts.rise or 26
	A.Tween(opts.dur or 0.9, function(p)
		fs:SetPoint("CENTER", frame.table, "TOPLEFT", x, y + rise * p)
		fs:SetAlpha(p < 0.55 and 1 or (1 - (p - 0.55) / 0.45))
	end, { delay = opts.delay, onDone = function()
		fs:Hide()
		floats[#floats + 1] = fs
	end })
end

local function Banner(title, color, sub, hold, barColor)
	local bn, b, s = frame.bannerBoard, frame.banner, frame.bannerSub
	local c = barColor or { 0.3, 0.2, 0.1 }
	bn.stripe:SetColorTexture(c[1], c[2], c[3], 1)
	b:SetText(title)
	b:SetTextColor(color[1], color[2], color[3])
	b:SetPoint("CENTER", bn, "CENTER", 0, sub and 9 or 0)
	s:SetText(sub or "")
	bn:Show()
	hold = hold or 0.8
	A.Tween(0.3, function(p)
		bn:SetPoint("CENTER", frame.table, "TOP", 0, -110 + 14 * (1 - p))
		bn:SetAlpha(p)
	end, { ease = "back" })
	A.Tween(0.3, function(p)
		bn:SetAlpha(1 - p)
	end, { delay = 0.3 + hold, onDone = function() bn:Hide() end })
	return 0.6 + hold
end

-- Counts a FontString's number from a to b.
local function CountUp(fs, a, b, dur, prefix, suffix)
	A.Tween(dur, function(p)
		fs:SetText((prefix or "") .. fmt(A.Lerp(a, b, p)) .. (suffix or ""))
	end)
end

local function BumpSlot(i, delay)
	local s = frame.trinketSlots[i]
	if not s then return end
	local x = SLOT_X0 + (i - 1) * SLOT_GAP
	A.Tween(0.28, function(_, p)
		s:SetPoint("TOPLEFT", frame, "TOPLEFT", x, SLOT_Y + 10 * math.sin(math.pi * p))
	end, { delay = delay, ease = "linear", onStart = function()
		s:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
	end, onDone = function()
		s:SetPoint("TOPLEFT", frame, "TOPLEFT", x, SLOT_Y)
		A.Tween(0.6, function(p)
			s:SetBackdropBorderColor(A.Lerp(GOLD[1], GILT_DIM[1], p), A.Lerp(GOLD[2], GILT_DIM[2], p), A.Lerp(GOLD[3], GILT_DIM[3], p), 1)
		end)
	end })
end

-- Lights the readout's fire once the running Chips x Mult reaches the leg's target.
local function Ignite(score, target)
	local lv = Fire.Level(score, target)
	if lv > 0 then frame.handFire:SetLevel(lv) end
	return lv
end

-- Rattles the card table; the hotter the hand, the harder.
local function ShakeTable(level)
	local t = frame.table
	local amp = ({ 2, 3, 5, 7 })[level] or 2
	A.Tween(0.4, function(_, p)
		local d = amp * math.sin(p * math.pi * 9) * (1 - p)
		t:SetPoint("TOPLEFT", frame, "TOPLEFT", LEFT_W + 12 + d, -108 + d * 0.5)
		t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12 + d, 12 + d * 0.5)
	end, { ease = "linear", onDone = function()
		t:SetPoint("TOPLEFT", frame, "TOPLEFT", LEFT_W + 12, -108)
		t:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 12)
	end })
end

-- Centre of trinket slot i, in table coordinates.
local function slotCentre(i)
	return (i - 1) * SLOT_GAP + 22, 108 + SLOT_Y - 22
end

---------------------------------------------------------------------------------------------------
-- Busy bookkeeping

-- Every change of `busy` goes through here, so the Options button greys out while the table is
-- tied up (an animation, the cash-out, an open board) and lights again when it is free.
local RefreshSell

local function setBusy(v)
	busy = v
	if v and sellSlot then
		sellSlot = nil
		if RefreshSell then RefreshSell() end
	end
	local r = frame and frame.optionsButton and run()
	if r then frame.optionsButton:SetEnabled(not v and (r.phase == "play" or r.phase == "shop")) end
end

local function finish()
	setBusy(false)
	if frame then UI.Refresh() end
end

function UI.IsBusy()
	return busy
end

---------------------------------------------------------------------------------------------------
-- Card input

OnCardClick = function(self)
	-- The release that ends a drag is not a click, whether or not the client sends one.
	if self.dragged then
		self.dragged = nil
		return
	end
	if busy or drag or not self.card then return end
	local r = run()
	if r.phase ~= "play" then return end
	local card = self.card
	if selected[card] then
		selected[card] = nil
	elseif selectedCount() < L.MAX_SELECT then
		selected[card] = true
	else
		warn("You can play at most five cards.")
		return
	end
	sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	SetBorder(self)
	LayoutHand(r.round.hand, 0.1)
	UI.RefreshPreview()
	UI.RefreshButtons()
end

local function CardTooltip(b)
	GameTooltip:SetOwner(b, "ANCHOR_TOP")
	GameTooltip:AddLine(L.CardName(b.card))
	GameTooltip:AddLine("+" .. L.CardChips(b.card) .. " Chips when scored", CHIP_BLUE[1], CHIP_BLUE[2], CHIP_BLUE[3])
	if b.grounded then
		GameTooltip:AddLine("Grounded by the storm: scores nothing.", 1, 0.3, 0.3)
	end
	GameTooltip:Show()
end

OnCardEnter = function(self)
	if not self.card or drag then return end
	CardTooltip(self)
	if busy then return end
	hovered = self
	local r = run()
	if r.phase == "play" then LayoutHand(r.round.hand, 0.08) end
end

OnCardLeave = function(self)
	if drag then return end
	GameTooltip:Hide()
	if hovered ~= self then return end
	hovered = nil
	if busy then return end
	local r = run()
	if r.phase == "play" then LayoutHand(r.round.hand, 0.08) end
end

---------------------------------------------------------------------------------------------------
-- Dragging
--
-- Hand cards and trinkets are put in order by dragging them, as in Balatro. The one picked up grows
-- a little and follows the cursor, leaning the way it moves, and the others slide aside to open the
-- gap where it would land. The order in the run changes as the gap moves, so letting go only settles
-- the dragged one into its place. A press that never moves far enough to start a drag is a click.

local DRAG_SCALE = 1.08
local DRAG_LEAN, DRAG_LEAN_MAX = 0.0004, 0.3 -- radians per unit of speed across, and the most it leans
local dragDriver

-- The cursor in the window's own units. Only the distance from where the drag began is used.
local function cursorXY()
	local x, y = GetCursorPosition()
	local s = frame:GetEffectiveScale() or 1
	if s <= 0 then s = 1 end
	return x / s, y / s
end

local function clamp(v, lo, hi)
	return math.max(lo, math.min(hi, v))
end

-- The place in a row of n items, spaced `step` apart from x0, nearest to left edge x.
local function nearest(x, x0, step, n)
	return clamp(math.floor((x - x0) / step + 0.5) + 1, 1, n)
end

local function indexOf(list, item)
	for i, v in ipairs(list) do
		if v == item then return i end
	end
end

-- Puts the hand's frames in hand order, later cards on top, and the dragged one over them all.
local function StackHand(hand)
	local base = frame.table:GetFrameLevel() + 4
	for i, card in ipairs(hand) do
		local b = cardFrames[card]
		if b then b:SetFrameLevel(base + i) end
	end
	if drag and drag.kind == "card" then drag.w:SetFrameLevel(base + 20) end
end

-- Slides a trinket slot to its own place in the row, from wherever it is (a dropped one may be
-- above or below the row as well as along it).
local function SlideSlot(s, dur)
	A.Cancel(s.slideTw)
	local x0, x1 = s.px, SLOT_X0 + (s.index - 1) * SLOT_GAP
	local y0 = s.py or SLOT_Y
	s.slideTw = A.Tween(dur, function(p)
		s.px, s.py = A.Lerp(x0, x1, p), A.Lerp(y0, SLOT_Y, p)
		s:SetPoint("TOPLEFT", frame, "TOPLEFT", s.px, s.py)
	end, { onDone = function()
		s.slideTw = nil
		s.px, s.py = x1, SLOT_Y
		s:SetPoint("TOPLEFT", frame, "TOPLEFT", x1, SLOT_Y)
	end })
end

local function DragCard(d, x, y)
	local b = d.w
	b.x, b.y, b.rot = x, y, d.lean
	place(b)
	local r = run()
	local hand = r.round.hand
	local from = indexOf(hand, b.card)
	if not from then return end
	local targets = handTargets(hand)
	local to = nearest(x, targets[1].x, CARD_W + CARD_GAP, #hand)
	if to ~= from and L.MoveCard(r, from, to) then
		StackHand(hand)
		LayoutHand(hand, 0.12)
	end
end

local function DragTrinket(d, x, y)
	local s = d.w
	s.px, s.py = x, y
	s:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
	local r = run()
	local from = s.index
	local to = nearest(x, SLOT_X0, SLOT_GAP, #r.trinkets)
	if to ~= from and L.MoveTrinket(r, from, to) then
		-- The slot frames follow their trinkets, so each one slides rather than changing its icon.
		table.insert(frame.trinketSlots, to, table.remove(frame.trinketSlots, from))
		for i, sl in ipairs(frame.trinketSlots) do
			sl.index = i
			sl.inst = r.trinkets[i]
			if sl ~= s then SlideSlot(sl, 0.12) end
		end
	end
end

local function DragUpdate(_, elapsed)
	local d = drag
	if not d then
		dragDriver:Hide()
		return
	end
	-- A release the window never heard about (over another addon's frame, say) still drops it.
	if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
		EndDrag()
		return
	end
	local cx, cy = cursorXY()
	local x, y = d.x0 + cx - d.cx, d.y0 + cy - d.cy
	if elapsed and elapsed > 0 then
		local want = clamp(-(x - d.lastX) / elapsed * DRAG_LEAN, -DRAG_LEAN_MAX, DRAG_LEAN_MAX)
		d.lean = A.Lerp(d.lean, want, math.min(1, elapsed * 14))
	end
	d.lastX = x
	if d.kind == "card" then DragCard(d, x, y) else DragTrinket(d, x, y) end
end

StartDrag = function(w, kind)
	if drag or busy or not frame then return end
	local r = run()
	if kind == "card" then
		if r.phase ~= "play" or not w.card or cardFrames[w.card] ~= w then return end
		A.Cancel(w.moveTw)
		hovered = nil
	else
		if (r.phase ~= "play" and r.phase ~= "shop") or not w.inst then return end
		A.Cancel(w.slideTw)
		if sellSlot then
			sellSlot = nil
			RefreshSell()
		end
	end
	w.dragged = true
	GameTooltip:Hide()
	local cx, cy = cursorXY()
	local x0, y0
	if kind == "card" then
		x0, y0 = w.x, w.y
		w.sc = DRAG_SCALE
		place(w)
	else
		x0, y0 = w.px, SLOT_Y
		w.baseLevel = w:GetFrameLevel()
		w:SetFrameLevel(frame:GetFrameLevel() + 30)
	end
	drag = { kind = kind, w = w, cx = cx, cy = cy, x0 = x0, y0 = y0, lastX = x0, lean = 0 }
	if kind == "card" then
		StackHand(r.round.hand)
		LayoutHand(r.round.hand, 0.1) -- a hovered neighbour settles
	end
	sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	dragDriver:Show()
end

EndDrag = function()
	local d = drag
	if not d then return end
	drag = nil
	if dragDriver then dragDriver:Hide() end
	local w = d.w
	-- Enter and leave were ignored during the drag, and the client sends no fresh OnEnter for the
	-- frame still under the cursor, so a drop that ends over it hovers it here.
	local over = frame:IsShown() and MouseIsOver and MouseIsOver(w)
	if d.kind == "card" then
		local r = run()
		local hand = r.phase == "play" and r.round.hand
		local i = hand and indexOf(hand, w.card)
		if i and not w.free then
			if over then
				hovered = w
				CardTooltip(w)
			end
			local t = handTargets(hand)[i]
			A.Cancel(w.moveTw)
			local x0, y0, rot0, sc0 = w.x, w.y, w.rot or 0, w.sc or 1
			w.moveTw = A.Tween(0.16, function(p)
				w.x, w.y = A.Lerp(x0, t.x, p), A.Lerp(y0, t.y, p)
				w.rot, w.sc = A.Lerp(rot0, 0, p), A.Lerp(sc0, 1, p)
				place(w)
			end, { onDone = function()
				w.rot, w.sc = 0, 1
				place(w)
			end })
			StackHand(hand)
		else
			w.rot, w.sc = 0, 1
		end
	else
		if w.baseLevel then w:SetFrameLevel(w.baseLevel) end
		SlideSlot(w, 0.14)
		RefreshSell()
		local enter = over and w:GetScript("OnEnter")
		if enter then enter(w) end
	end
	sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
end

---------------------------------------------------------------------------------------------------
-- Playing a hand

local function ShowStep(result, st)
	local f = frame
	if st.kind == "card" or st.kind == "grounded" then
		local b = cardFrames[result.cards[st.card]]
		if b then
			local cx, cy = b.x + CARD_W / 2, b.y + 14
			if st.kind == "card" then
				Bump(b)
				Wobble(b)
				Float("+" .. st.chips, CHIP_BLUE, cx, cy)
				sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			else
				Shake(b)
				Float("Grounded", { 0.7, 0.7, 0.7 }, cx, cy, 14)
			end
		end
	elseif st.kind == "trinket" then
		BumpSlot(st.slot)
		local label, color
		if st.xmult then
			label, color = "x" .. trimNumber(st.xmult) .. " Mult", MULT_RED
		elseif st.mult and st.chips then
			label, color = "+" .. st.chips .. "  +" .. st.mult .. " Mult", GOLD
		elseif st.mult then
			label, color = "+" .. st.mult .. " Mult", MULT_RED
		else
			label, color = "+" .. st.chips .. " Chips", CHIP_BLUE
		end
		local x, y = slotCentre(st.slot)
		Float(label, color, x, y - 30, 15, { rise = -18 })
		if st.card then
			local b = cardFrames[result.cards[st.card]]
			if b then Bump(b, 6, 0.18) end
		end
	end
	if st.chipsAfter then
		SetReadout(st.chipsAfter, st.multAfter)
		Ignite(st.chipsAfter * st.multAfter, result.target)
	end
end

function UI.Play()
	if busy then return end
	local r = run()
	local target = r.round.target
	local stormBefore = r.round.storm and L.StormById(r.round.storm)
	local result, err = L.Play(r, selectedList(r))
	if not result then
		warn(err)
		return
	end
	result.target = target
	frame.cashTarget = target
	frame.cashStorm = stormBefore
	selected = {}
	setBusy(true)
	UI.Message("")
	UI.RefreshButtons()
	local f = frame
	local info = L.HAND_INFO[result.hand]
	f.handFire:Reset()
	f.totalFire:Reset()

	-- The played cards slide up to the table; the rest of the hand closes up behind them.
	local n = #result.cards
	local x0 = (PLAY_AREA_W - (n * CARD_W + (n - 1) * CARD_GAP)) / 2
	for i, card in ipairs(result.cards) do
		local b = cardFrames[card]
		if b then
			b:SetFrameLevel(f.table:GetFrameLevel() + 14 + i)
			b:EnableMouse(false)
			SetBorder(b)
			Move(b, x0 + (i - 1) * (CARD_W + CARD_GAP), PLAY_Y, 0.28, { delay = (i - 1) * 0.04 })
		end
	end
	LayoutHand(framedHand(r), 0.25, 0.1)
	sound("LOOT_WINDOW_COIN_SOUND")

	local t = 0.4
	A.After(t, function()
		f.previewName:SetText(info.name .. "  |cff999999lvl " .. result.level .. "|r")
		SetReadout(result.baseChips, result.baseMult)
		Ignite(result.baseChips * result.baseMult, result.target)
		local scoring = {}
		for _, i in ipairs(result.scoringIdx) do scoring[i] = true end
		for i, card in ipairs(result.cards) do
			local b = cardFrames[card]
			if b then
				if scoring[i] then
					b:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
				else
					A.Fade(b, 1, 0.45, 0.2)
				end
			end
		end
	end)
	t = t + 0.3

	local beat = math.min(0.32, 2.6 / math.max(1, #result.steps))
	for _, st in ipairs(result.steps) do
		A.After(t, function() ShowStep(result, st) end)
		t = t + beat
	end
	t = t + 0.15

	A.After(t, function()
		f.playedLabel:SetText(info.name .. ":  " .. chipsMult(result.chips, result.mult) .. "  =  |cffffd100" .. fmt(result.total) .. "|r")
		f.playedLabel:Show()
		A.Fade(f.playedLabel, 0, 1, 0.2)
		Float(fmt(result.total), GOLD, PLAY_AREA_W / 2, -60, 30, { dur = 1.0, rise = 34 })
		local lv = Ignite(result.total, result.target)
		if lv > 0 then
			f.totalFire:SetLevel(lv)
			A.After(0.9, function() f.totalFire:Stop() end)
			ShakeTable(lv)
		end
		CountUp(f.scoreText, result.scoreBefore, result.scoreBefore + result.total, 0.6)
		sound("LOOT_WINDOW_COIN_SOUND")
	end)
	t = t + 1.0

	-- Played cards are swept off the table.
	A.After(t, function()
		f.playedLabel:Hide()
		f.previewName:SetText("")
		SetReadout(nil)
		f.handFire:Stop()
		for i, card in ipairs(result.cards) do
			local b = cardFrames[card]
			if b then
				local d = (i - 1) * 0.04
				Move(b, DISCARD_X, b.y + 20, 0.3, { delay = d, ease = "in" })
				b.fadeTw = A.Fade(b, b:GetAlpha() or 1, 0, 0.3, { delay = d, onDone = function() Release(b) end })
			end
		end
	end)
	t = t + 0.45

	A.After(t, function()
		if result.cleared then
			UI.AnimCleared(r)
		elseif r.phase == "lost" then
			UI.AnimLost(r)
		else
			A.After(DealNew(0), finish)
		end
	end)
end

-- Brings the shop in: the boards fade over the felt, the items rise, and the SHOP marquee drops into
-- the left panel and lights up.
local function OpenShop(r)
	local f = frame
	f.deck:Hide()
	RefreshPanels(r)
	local shop = f.shop
	for i, item in ipairs(shop.items) do
		local x = (i - 1) * (ITEM_W + ITEM_GAP) + 8
		A.Fade(item, 0, 1, 0.25, { delay = 0.25 + (i - 1) * 0.08 })
		A.Tween(0.3, function(q)
			item:SetPoint("TOPLEFT", shop, "TOPLEFT", x, ITEM_Y - 40 * (1 - q))
		end, { delay = 0.25 + (i - 1) * 0.08, ease = "back" })
	end
	local sign = f.sign
	A.Fade(shop.bg, 0, 1, 0.3)
	A.Fade(sign, 0, 1, 0.2)
	A.Tween(0.45, function(q)
		sign:SetPoint("TOP", f.left, "TOP", 0, SIGN_Y + 24 * (1 - q))
	end, { ease = "back" })
	RunLamps(sign, "fill")
	-- A new ante can unlock a card back; say so where the eye is.
	if r.leg == 1 then
		for _, def in ipairs(Backs.UnlockedAt(r.ante)) do
			if (ns.Core.GetStats().bestAnte or 0) < r.ante then
				UI.Message("New card back: " .. def.name .. ". Click the deck to use it.", GOLD[1], GOLD[2], GOLD[3])
			end
		end
	end
	A.After(0.75, finish)
end

-- The leg's reward, itemised on a board that rises over the table. It waits for the Cash out button,
-- which counts the silver in and opens the shop.
local cashing = false

local function ShowCashOut(r, legIndex, legTarget, storm)
	local c = frame.cashOut
	local p = r.lastPayout or { leg = 0, hands = 0, interest = 0, total = 0 }
	local leg = L.LEGS[legIndex]
	SetToken(c.token, storm and storm.icon or leg.icon, Backs.Color(legIndex))
	c.goal:SetText("Score at least")
	c.target:SetText(fmt(legTarget))
	c.legName:SetText(storm and (leg.name .. ": " .. storm.name) or leg.name)
	c.legPay:SetText(p.leg .. " silver")
	c.handsN:SetText(p.hands)
	c.handsPay:SetText(p.hands .. " silver")
	c.interestPay:SetText(p.interest .. " silver")
	c.button.text:SetText("Cash out:  " .. p.total .. " silver")
	frame.silverText:SetText(fmt(r.silver - p.total))
	frame.handsText:SetText(p.hands)
	cashing = true
	c:Show()
	A.Fade(c, 0, 1, 0.25)
	A.Tween(0.4, function(q)
		c:SetPoint("TOP", frame.table, "TOP", 0, -24 - 60 * (1 - q))
	end, { ease = "back" })
end

function UI.CashOut()
	if not cashing then return end
	cashing = false
	local r = run()
	local p = r.lastPayout
	local c = frame.cashOut
	sound("LOOT_WINDOW_COIN_SOUND")
	if p then CountUp(frame.silverText, r.silver - p.total, r.silver, 0.5) end
	A.Fade(c, 1, 0, 0.25, { onDone = function() c:Hide() end })
	A.After(0.3, function() OpenShop(r) end)
end

function UI.IsCashingOut()
	return cashing
end

function UI.AnimCleared(r)
	local f = frame
	-- Whatever is left in the hand goes back to the deck.
	local hand = r.round and r.round.hand or {}
	for i, card in ipairs(hand) do
		local b = cardFrames[card]
		if b then
			Move(b, DECK_X, DECK_Y, 0.3, { delay = (i - 1) * 0.03, ease = "in", onDone = function() Release(b) end })
			Flip(b, false, 0.3, { delay = (i - 1) * 0.03 })
		end
	end
	sound("UI_EPICLOOT_TOAST")
	if r.phase == "won" then
		A.After(0.5, function()
			ReleaseAll()
			RefreshPanels(r)
			A.Fade(f.wash, 0, 1, 0.4)
			A.Fade(f.endPanel, 0, 1, 0.4, { onDone = finish })
		end)
		return
	end
	-- The leg just cleared is the one before the run's current leg.
	local legIndex = r.leg == 1 and #L.LEGS or r.leg - 1
	local target = f.cashTarget or 0
	local storm = f.cashStorm
	A.After(0.45, function()
		ReleaseAll()
		ShowCashOut(r, legIndex, target, storm)
	end)
end

function UI.AnimLost(r)
	local f = frame
	local hand = r.round and r.round.hand or {}
	for i, card in ipairs(hand) do
		local b = cardFrames[card]
		if b then
			local d = (i - 1) * 0.05
			Move(b, b.x, b.y - 70, 0.45, { delay = d, ease = "in" })
			b.fadeTw = A.Fade(b, 1, 0, 0.45, { delay = d, onDone = function() Release(b) end })
		end
	end
	sound("IG_QUEST_FAILED")
	A.After(0.6, function()
		ReleaseAll()
		f.deck:Hide()
		RefreshPanels(r)
		A.Fade(f.wash, 0, 1, 0.5)
		A.Fade(f.endPanel, 0, 1, 0.4, { onDone = finish })
	end)
end

---------------------------------------------------------------------------------------------------
-- Discarding, sorting

function UI.Discard()
	if busy then return end
	local r = run()
	local cards, err = L.Discard(r, selectedList(r))
	if not cards then
		warn(err)
		return
	end
	selected = {}
	setBusy(true)
	UI.Message("")
	UI.RefreshButtons()
	frame.discardsText:SetText(r.round.discards)
	for i, card in ipairs(cards) do
		local b = cardFrames[card]
		if b then
			local d = (i - 1) * 0.05
			b:SetFrameLevel(frame.table:GetFrameLevel() + 14 + i)
			b:EnableMouse(false)
			Move(b, DISCARD_X, b.y + 40 + i * 6, 0.34, { delay = d, ease = "in" })
			b.fadeTw = A.Fade(b, 1, 0, 0.34, { delay = d, onDone = function() Release(b) end })
		end
	end
	sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
	local t = 0.2 + #cards * 0.05
	A.After(0.12, function() LayoutHand(framedHand(r), 0.22) end)
	A.After(t, function() A.After(DealNew(0), finish) end)
end

function UI.Sort(mode)
	if busy then return end
	local r = run()
	if r.phase ~= "play" then return end
	r.sortMode = mode
	L.SortHand(r)
	-- Cards keep their frames and slide to the new order; later cards ride on top.
	for i, card in ipairs(r.round.hand) do
		local b = cardFrames[card]
		if b then b:SetFrameLevel(frame.table:GetFrameLevel() + 4 + i) end
	end
	LayoutHand(r.round.hand, 0.3)
end

---------------------------------------------------------------------------------------------------
-- Shop

-- An icon that flies from one point of the table to another.
local function Fly(icon, x0, y0, x1, y1, dur, onDone)
	local t = frame.flyer
	t:SetTexture(icon)
	t:Show()
	A.Tween(dur, function(p)
		local arc = 40 * math.sin(math.pi * p)
		t:ClearAllPoints()
		t:SetPoint("CENTER", frame.table, "TOPLEFT", A.Lerp(x0, x1, p), A.Lerp(y0, y1, p) + arc)
		t:SetSize(40 - 6 * p, 40 - 6 * p)
	end, { ease = "inout", onDone = function()
		t:Hide()
		if onDone then onDone() end
	end })
end

function UI.Buy(i)
	if busy then return end
	local r = run()
	local item = r.shop and r.shop.items[i]
	local ok, err = L.Buy(r, i)
	if not ok then
		warn(err)
		return
	end
	setBusy(true)
	UI.Message("")
	sound("LOOT_WINDOW_COIN_SOUND")
	local ix, iy = (i - 1) * (ITEM_W + ITEM_GAP) + 8 + ITEM_W / 2, ITEM_Y - 30
	if item.kind == "trinket" then
		local slot = #r.trinkets
		local sx, sy = slotCentre(slot)
		frame.trinketSlots[slot].icon:Hide()
		Fly(iconPath(L.TRINKETS[item.id].icon), ix, iy, sx, sy, 0.45, function()
			finish()
			BumpSlot(slot)
		end)
	else
		-- Tomes land on the Hand levels button.
		Fly(iconPath("INV_Misc_Book_09"), ix, iy, -110, -318, 0.5, function()
			finish()
			Float(L.HAND_INFO[item.hand].name .. "  lvl " .. r.levels[item.hand], GOLD, -110, -300, 15)
		end)
	end
	frame.silverText:SetText(fmt(r.silver))
	RunLamps(frame.sign, "chase", 1.2)
end

function UI.Reroll()
	if busy then return end
	local ok, err = L.Reroll(run())
	if not ok then
		warn(err)
		return
	end
	setBusy(true)
	sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	RefreshPanels(run())
	for k, item in ipairs(frame.shop.items) do
		A.Fade(item, 0, 1, 0.2, { delay = (k - 1) * 0.06 })
	end
	RunLamps(frame.sign, "chase", 1.2)
	A.After(0.3, finish)
end

function UI.NextLeg()
	if busy then return end
	local r = run()
	if not L.LeaveShop(r) then return end
	selected = {}
	setBusy(true)
	UI.Message("")
	ReleaseAll()
	RefreshPanels(r)
	local st = r.round.storm and L.StormById(r.round.storm)
	local hold
	if st then
		sound("UI_RAID_BOSS_WHISPER_WARNING")
		hold = Banner(st.name, { 1, 0.55, 0.45 }, st.text, 1.1, Backs.Color(r.leg))
	else
		hold = Banner(L.LegName(r), { 1, 1, 1 }, "Ante " .. r.ante .. "  -  score at least " .. fmt(r.round.target), 0.6, Backs.Color(r.leg))
	end
	A.After(DealNew(hold * 0.5), finish)
end

---------------------------------------------------------------------------------------------------
-- Trinket row

local function TrinketTooltip(self)
	if not self.inst or drag then return end
	local def = L.TRINKETS[self.inst.id]
	if not def then return end
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:AddLine(def.name, 1, 0.82, 0)
	GameTooltip:AddLine(def.text, 1, 1, 1, true)
	if def.current then GameTooltip:AddLine("Currently " .. def.current(run()), 0.5, 1, 0.5) end
	if def.unlock then GameTooltip:AddLine(def.unlock, 0.4, 0.8, 1, true) end
	GameTooltip:AddLine("Click to sell for " .. L.SellValue(self.inst) .. " silver.", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

-- Selling works like a joker in Balatro: click a trinket to pick it out and a Sell button with its
-- price appears under it; click the trinket again to put it back. Shift-click sells at once.
function RefreshSell()
	if not frame then return end
	local r = run()
	local slot = sellSlot and frame.trinketSlots[sellSlot]
	if slot and not (slot.inst and (r.phase == "play" or r.phase == "shop")) then
		sellSlot, slot = nil, nil
	end
	for i, sl in ipairs(frame.trinketSlots) do
		if i == sellSlot then
			sl:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
		else
			sl:SetBackdropBorderColor(GILT_DIM[1], GILT_DIM[2], GILT_DIM[3], 1)
		end
	end
	local b = frame.sellButton
	if slot then
		b:SetText("Sell  " .. L.SellValue(slot.inst) .. " silver")
		b:ClearAllPoints()
		b:SetPoint("TOP", slot, "BOTTOM", 0, -4)
		b:Show()
	else
		b:Hide()
	end
end

local function SellTrinket(index)
	local slot = frame.trinketSlots[index]
	local inst = slot and slot.inst
	if busy or not inst then return end
	local def = L.TRINKETS[inst.id]
	local value = L.SellValue(inst)
	if not L.Sell(run(), index) then return end
	GameTooltip:Hide()
	sellSlot = nil
	RefreshSell()
	setBusy(true)
	sound("LOOT_WINDOW_COIN_SOUND")
	UI.Message("Sold " .. (def and def.name or "trinket") .. " for " .. value .. " silver.", 0.8, 0.8, 0.8)
	local x, y = slotCentre(index)
	Float("+" .. value .. " silver", { 0.85, 0.85, 0.85 }, x, y, 14)
	A.Fade(slot.icon, 1, 0, 0.25, { onDone = function()
		slot.icon:SetAlpha(1)
		finish()
	end })
end

local function OnTrinketClick(self)
	if self.dragged then
		self.dragged = nil
		return
	end
	if busy or drag or not self.inst then return end
	local r = run()
	if r.phase ~= "play" and r.phase ~= "shop" then return end
	if IsShiftKeyDown() then
		SellTrinket(self.index)
		return
	end
	sellSlot = (sellSlot ~= self.index) and self.index or nil
	sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	RefreshSell()
end

function UI.SellPicked()
	if sellSlot then SellTrinket(sellSlot) end
end

---------------------------------------------------------------------------------------------------
-- New run

function UI.NewRun()
	EndDrag()
	A.CancelAll()
	ReleaseAll()
	ns.Core.NewRun()
	selected = {}
	setBusy(false)
	choosing = false
	optionsOpen = false
	cashing = false
	sellSlot = nil
	if not frame then return end
	frame.backsPanel:Hide()
	frame.options:Hide()
	frame.cashOut:Hide()
	frame.playedLabel:Hide()
	frame.bannerBoard:Hide()
	frame.flyer:Hide()
	frame.handFire:Reset()
	frame.totalFire:Reset()
	frame.endPanel:Hide()
	frame.endPanel:SetAlpha(1)
	UI.Message("New run. Clear three legs per ante, eight antes to land.", 0.8, 0.8, 0.8)
	UI.Refresh() -- deals the fresh hand
end

---------------------------------------------------------------------------------------------------
-- Construction

local function BuildLeft(f)
	local left = panel(f, 0, 0, 0, 0.35)
	left:SetPoint("TOPLEFT", 12, -34)
	left:SetPoint("BOTTOMLEFT", 12, 12)
	left:SetWidth(LEFT_W - 12)
	f.left = left

	local function at(region, x, y)
		region:SetPoint("TOPLEFT", left, "TOPLEFT", 10 + x, y)
		return region
	end
	local function stat(x, y, w, h)
		return at(plate(left, w, h), x, y)
	end
	local half = (INNER_W - 6) / 2

	-- The leg, like a blind: its name on a bar in the leg's colour, then its token and what it asks.
	f.legBar = at(left:CreateTexture(nil, "ARTWORK"), 0, -8)
	f.legBar:SetSize(INNER_W, 26)
	f.legTitle = left:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	outlined(f.legTitle, 16)
	f.legTitle:SetPoint("CENTER", f.legBar, "CENTER", 0, 0)
	f.legBlock = at(left:CreateTexture(nil, "BORDER"), 0, -34)
	f.legBlock:SetSize(INNER_W, 78)
	f.legToken = token(left, 50)
	f.legToken:SetPoint("LEFT", f.legBlock, "LEFT", 6, 0)
	f.goalPlate = plate(left, INNER_W - 66, 66)
	f.goalPlate:SetPoint("RIGHT", f.legBlock, "RIGHT", -6, 0)
	local goal = f.goalPlate:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	goal:SetPoint("TOP", 0, -5)
	goal:SetText("Score at least")
	f.targetText = f.goalPlate:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(f.targetText, 20)
	f.targetText:SetPoint("CENTER", 0, 1)
	f.targetText:SetTextColor(1, 0.4, 0.32)
	f.rewardText = f.goalPlate:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.rewardText:SetPoint("BOTTOM", 0, 5)
	f.stormText = at(left:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"), 0, -116)
	f.stormText:SetWidth(INNER_W)
	f.stormText:SetJustifyH("CENTER")
	f.stormText:SetTextColor(1, 0.5, 0.4)

	-- Leg score.
	f.scorePlate = stat(0, -140, INNER_W, 32)
	local sl = text(f.scorePlate, "GameFontHighlightSmall")
	sl:SetPoint("LEFT", 8, 0)
	sl:SetText("Leg score")
	f.scoreText = f.scorePlate:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(f.scoreText, 20)
	f.scoreText:SetPoint("RIGHT", -10, 0)
	f.scoreText:SetTextColor(1, 1, 1)

	-- The hand readout: the hand's name, then Chips x Mult on two coloured blocks, on a layer above
	-- the fire that lights along their foot.
	f.readoutPlate = stat(0, -178, INNER_W, 68)
	local readout = CreateFrame("Frame", nil, f)
	readout:SetAllPoints(left)
	readout:SetFrameLevel(left:GetFrameLevel() + 20)
	f.previewName = text(readout, "GameFontNormal")
	f.previewName:SetPoint("TOP", f.readoutPlate, "TOP", 0, -5)
	f.previewName:SetWidth(INNER_W - 10)
	f.previewName:SetJustifyH("CENTER")
	local bw = (INNER_W - 30) / 2
	f.chipsBlock = readout:CreateTexture(nil, "ARTWORK")
	f.chipsBlock:SetSize(bw, 38)
	f.chipsBlock:SetPoint("BOTTOMLEFT", f.readoutPlate, "BOTTOMLEFT", 6, 6)
	f.chipsBlock:SetColorTexture(CHIP_BLOCK[1], CHIP_BLOCK[2], CHIP_BLOCK[3], 1)
	f.multBlock = readout:CreateTexture(nil, "ARTWORK")
	f.multBlock:SetSize(bw, 38)
	f.multBlock:SetPoint("BOTTOMRIGHT", f.readoutPlate, "BOTTOMRIGHT", -6, 6)
	f.multBlock:SetColorTexture(MULT_BLOCK[1], MULT_BLOCK[2], MULT_BLOCK[3], 1)
	f.chipsText = readout:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	outlined(f.chipsText, 20)
	f.chipsText:SetPoint("CENTER", f.chipsBlock, "CENTER", 0, 0)
	f.multText = readout:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	outlined(f.multText, 20)
	f.multText:SetPoint("CENTER", f.multBlock, "CENTER", 0, 0)
	local times = readout:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(times, 18)
	times:SetPoint("BOTTOM", f.readoutPlate, "BOTTOM", 0, 14)
	times:SetText("x")
	times:SetTextColor(MULT_BLOCK[1] + 0.15, MULT_BLOCK[2] + 0.1, MULT_BLOCK[3] + 0.1)
	f.readout = readout

	-- Hands and discards, silver, ante and leg: a label over a big number, as on a scoreboard.
	local function counter(x, y, w, h, label, template)
		local p = stat(x, y, w, h)
		local l = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		l:SetPoint("TOP", 0, -4)
		l:SetText(label)
		local v = p:CreateFontString(nil, "OVERLAY", template or "GameFontNormalHuge")
		outlined(v, 20)
		v:SetPoint("BOTTOM", 0, 4)
		return p, v
	end
	f.handsPlate, f.handsText = counter(0, -252, half, 46, "Hands")
	f.handsText:SetTextColor(0.4, 0.7, 1)
	f.discardsPlate, f.discardsText = counter(half + 6, -252, half, 46, "Discards")
	f.discardsText:SetTextColor(1, 0.35, 0.33)
	f.silverPlate = stat(0, -304, INNER_W, 34)
	local sv = text(f.silverPlate, "GameFontHighlightSmall")
	sv:SetPoint("LEFT", 8, 0)
	sv:SetText("Silver")
	f.silverText = f.silverPlate:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(f.silverText, 20)
	f.silverText:SetPoint("RIGHT", -10, 0)
	f.silverText:SetTextColor(0.85, 0.85, 0.88)
	f.antePlate, f.anteText = counter(0, -344, half, 46, "Ante")
	f.antePlate2, f.legText = counter(half + 6, -344, half, 46, "Leg")

	-- At a roost the leg gives way to the SHOP marquee, the one board with lamps.
	local sign = MakeSign(left, SIGN_W, SIGN_H)
	sign:SetPoint("TOP", left, "TOP", 0, SIGN_Y)
	sign:SetFrameLevel(left:GetFrameLevel() + 4)
	SignText(sign, "SHOP", 36)
	f.sign = sign
	f.signTag = left:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.signTag:SetPoint("TOP", sign, "BOTTOM", 0, -8)
	f.signTag:SetText("Stock up before you fly!")
	f.nextLabel = at(text(left, "GameFontDisableSmall"), 2, -132)
	f.nextLabel:SetText("NEXT")
	f.nextText = text(left, "GameFontHighlightLarge")
	f.nextText:SetPoint("TOPLEFT", f.nextLabel, "BOTTOMLEFT", 0, -4)
	f.nextTarget = text(left, "GameFontHighlight")
	f.nextTarget:SetPoint("TOPLEFT", f.nextText, "BOTTOMLEFT", 0, -6)

	local half = (LEFT_W - 32 - 6) / 2
	local levels = CreateFrame("Button", nil, left, "UIPanelButtonTemplate")
	levels:SetSize(half, 22)
	levels:SetPoint("BOTTOMLEFT", 10, 10)
	levels:SetText("Hand levels")
	f.levelsButton = levels
	f.optionsButton = button(left, "Options", half, function() UI.OpenOptions() end)
	f.optionsButton:SetHeight(22)
	f.optionsButton:SetPoint("LEFT", levels, "RIGHT", 6, 0)
	levels:SetScript("OnEnter", function(self)
		local r = run()
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Hand levels", 1, 0.82, 0)
		for k = #L.HAND_TYPES, 1, -1 do
			local h = L.HAND_TYPES[k]
			local chips, mult, lv = L.HandBase(r, h)
			GameTooltip:AddDoubleLine(L.HAND_INFO[h].name .. "  (lvl " .. lv .. ")", chips .. " x " .. mult, 1, 1, 1, 0.7, 0.7, 0.7)
		end
		GameTooltip:Show()
	end)
	levels:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function BuildTrinkets(f)
	f.trinketSlots = {}
	local label = text(f, "GameFontDisableSmall")
	label:SetPoint("TOPLEFT", SLOT_X0, -38)
	label:SetText("TRINKETS")
	for i = 1, L.MAX_TRINKETS do
		local s = CreateFrame("Button", nil, f, "BackdropTemplate")
		s:SetSize(44, 44)
		s:SetPoint("TOPLEFT", f, "TOPLEFT", SLOT_X0 + (i - 1) * SLOT_GAP, SLOT_Y)
		s:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 2 })
		s:SetBackdropColor(0, 0, 0, 0.4)
		s:SetBackdropBorderColor(GILT_DIM[1], GILT_DIM[2], GILT_DIM[3], 1)
		s.icon = s:CreateTexture(nil, "ARTWORK")
		s.icon:SetPoint("TOPLEFT", 2, -2)
		s.icon:SetPoint("BOTTOMRIGHT", -2, 2)
		s.index = i
		s.px, s.py = SLOT_X0 + (i - 1) * SLOT_GAP, SLOT_Y
		s:SetScript("OnEnter", TrinketTooltip)
		s:SetScript("OnLeave", function() if not drag then GameTooltip:Hide() end end)
		s:SetScript("OnClick", OnTrinketClick)
		s:RegisterForDrag("LeftButton")
		s:SetScript("OnMouseDown", function(self) self.dragged = nil end)
		s:SetScript("OnDragStart", function(self) StartDrag(self, "trinket") end)
		s:SetScript("OnDragStop", function() EndDrag() end)
		f.trinketSlots[i] = s
	end
	-- Above the shop and the table's boards, so it shows wherever the trinket row does.
	f.sellButton = button(f, "Sell", 104, function() UI.SellPicked() end)
	f.sellButton:SetHeight(20)
	f.sellButton:SetFrameLevel(f:GetFrameLevel() + 36)
	f.sellButton:Hide()
end

local function BuildTable(f)
	local t = CreateFrame("Frame", nil, f)
	t:SetPoint("TOPLEFT", LEFT_W + 12, -108)
	t:SetPoint("BOTTOMRIGHT", -12, 12)
	f.table = t

	-- The deck: a short stack of card backs with the count under it. Click it to choose the design.
	local deck = CreateFrame("Button", nil, t, "BackdropTemplate")
	deck:SetSize(CARD_W, CARD_H)
	deck:SetPoint("TOPLEFT", t, "TOPLEFT", DECK_X, DECK_Y)
	deck:SetFrameLevel(t:GetFrameLevel() + 2)
	deck.under = {}
	for k = 2, 1, -1 do
		local under = deck:CreateTexture(nil, "BACKGROUND")
		under:SetSize(CARD_W - 6, CARD_H - 6)
		under:SetPoint("TOPLEFT", 3 + k * 2, -3 - k * 2)
		deck.under[#deck.under + 1] = under
	end
	local edge = deck:CreateTexture(nil, "BORDER")
	edge:SetPoint("TOPLEFT", 1, -1)
	edge:SetPoint("BOTTOMRIGHT", -1, 1)
	edge:SetColorTexture(0.06, 0.04, 0.02, 1)
	deck.backParts = BuildBack(deck, 3)
	deck:SetScript("OnClick", function() UI.OpenBacks() end)
	deck:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(chosenBack().name, 1, 0.82, 0)
		GameTooltip:AddLine("The colour shows the leg: blue Low Glide, violet High Pass, red Storm Front.", 1, 1, 1, true)
		GameTooltip:AddLine("Click to choose a card back.", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	deck:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.deck = deck
	f.deckCount = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.deckCount:SetPoint("TOP", deck, "BOTTOM", 0, -8)

	f.playedLabel = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	f.playedLabel:SetPoint("TOP", t, "TOPLEFT", PLAY_AREA_W / 2, -124)
	f.playedLabel:Hide()

	f.playButton = button(t, "Play Hand", 120, UI.Play)
	f.playButton:SetPoint("BOTTOMLEFT", 0, 34)
	f.discardButton = button(t, "Discard", 100, UI.Discard)
	f.discardButton:SetPoint("LEFT", f.playButton, "RIGHT", 8, 0)
	f.sortRank = button(t, "Sort: Rank", 100, function() UI.Sort("rank") end)
	f.sortRank:SetPoint("BOTTOMRIGHT", -108, 34)
	f.sortSuit = button(t, "Sort: Suit", 100, function() UI.Sort("suit") end)
	f.sortSuit:SetPoint("LEFT", f.sortRank, "RIGHT", 8, 0)

	f.message = t:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.message:SetPoint("BOTTOMLEFT", 0, 8)
	f.message:SetPoint("BOTTOMRIGHT", 0, 8)
	f.message:SetJustifyH("CENTER")
end

local function BuildShop(f)
	local s = CreateFrame("Frame", nil, f.table)
	s:SetAllPoints()
	s:SetFrameLevel(f.table:GetFrameLevel() + 10)
	f.shop = s

	-- A counter of warm, gilt-edged boards over the felt, so the shop reads as somewhere else.
	s.bg = CreateFrame("Frame", nil, s, "BackdropTemplate")
	s.bg:SetPoint("TOPLEFT", -4, 2)
	s.bg:SetPoint("BOTTOMRIGHT", 4, -4)
	s.bg:SetFrameLevel(s:GetFrameLevel())
	s.bg:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 2 })
	s.bg:SetBackdropColor(0.17, 0.10, 0.05, 0.96)
	s.bg:SetBackdropBorderColor(GILT[1], GILT[2], GILT[3], 0.9)
	for k = 1, 5 do
		local seam = s.bg:CreateTexture(nil, "BORDER")
		seam:SetHeight(1)
		seam:SetPoint("TOPLEFT", 2, -k * 60)
		seam:SetPoint("TOPRIGHT", -2, -k * 60)
		seam:SetColorTexture(0, 0, 0, 0.35)
	end

	s.payout = s:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	s.payout:SetPoint("TOP", 0, -10)

	s.items = {}
	for i = 1, L.SHOP_TRINKETS + 1 do
		local p = panel(s, 0.08, 0.05, 0.03, 0.92)
		p:SetBackdropBorderColor(GILT_DIM[1], GILT_DIM[2], GILT_DIM[3], 1)
		p:SetSize(ITEM_W, ITEM_H)
		p:SetPoint("TOPLEFT", s, "TOPLEFT", (i - 1) * (ITEM_W + ITEM_GAP) + 8, ITEM_Y)
		p.icon = p:CreateTexture(nil, "ARTWORK")
		p.icon:SetSize(40, 40)
		p.icon:SetPoint("TOP", 0, -10)
		p.name = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		p.name:SetPoint("TOP", p.icon, "BOTTOM", 0, -6)
		p.name:SetWidth(ITEM_W - 16)
		p.desc = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		p.desc:SetPoint("TOP", p.name, "BOTTOM", 0, -6)
		p.desc:SetWidth(ITEM_W - 20)
		p.desc:SetJustifyH("CENTER")
		p.buy = button(p, "Buy", 120, function() UI.Buy(i) end)
		p.buy:SetPoint("BOTTOM", 0, 10)
		-- The price hangs on a tab over the panel, where the eye lands first.
		p.tag = CreateFrame("Frame", nil, p, "BackdropTemplate")
		p.tag:SetSize(78, 22)
		p.tag:SetPoint("BOTTOM", p, "TOP", 0, -4)
		p.tag:SetFrameLevel(p:GetFrameLevel() + 3)
		p.tag:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
		p.tag:SetBackdropColor(0.08, 0.05, 0.03, 1)
		p.tag:SetBackdropBorderColor(GILT[1], GILT[2], GILT[3], 1)
		p.price = p.tag:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		p.price:SetPoint("CENTER", 0, 0)
		s.items[i] = p
	end

	s.reroll = button(s, "Reroll", 130, UI.Reroll)
	s.reroll:SetPoint("BOTTOMLEFT", 8, 34)
	s.next = button(s, "Next leg", 200, UI.NextLeg)
	s.next:SetPoint("BOTTOMRIGHT", -8, 34)
	s.hint = s:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	s.hint:SetPoint("BOTTOM", 0, 64)
	s.hint:SetText("Click a trinket above to sell it.")
	s:Hide()
end

-- The end of a run, like a game-over board: the title, then label and value plates for how the run
-- went, the leg it ended on, and New run. A wash over the window colours the whole screen.
local END_ROWS = {
	{ key = "best", label = "Best hand", color = GOLD },
	{ key = "most", label = "Most played hand", color = { 1, 1, 1 } },
	{ key = "played", label = "Cards played", color = { 0.4, 0.7, 1 } },
	{ key = "discarded", label = "Cards discarded", color = { 1, 0.35, 0.33 } },
	{ key = "bought", label = "Items bought", color = GOLD },
	{ key = "rerolls", label = "Times rerolled", color = { 0.4, 0.9, 0.5 } },
}

local function BuildEnd(f)
	-- The wash sits over everything in the window but the board itself.
	local wash = CreateFrame("Frame", nil, f)
	wash:SetPoint("TOPLEFT", 4, -4)
	wash:SetPoint("BOTTOMRIGHT", -4, 4)
	wash:SetFrameLevel(f:GetFrameLevel() + 30)
	wash.tex = wash:CreateTexture(nil, "BACKGROUND")
	wash.tex:SetAllPoints()
	wash:Hide()
	f.wash = wash

	local e = board(f.table, 476, 284)
	e:SetPoint("TOP", f.table, "TOP", 0, 0)
	e:SetFrameLevel(f:GetFrameLevel() + 32)
	f.endPanel = e
	e.title = e:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(e.title, 32)
	e.title:SetPoint("TOP", 0, -12)

	local function row(parent, x, y, w, labelW, label)
		local l = plate(parent, labelW, 24)
		l:SetPoint("TOPLEFT", x, y)
		l:SetBackdropColor(0.30, 0.27, 0.24, 1)
		l.text = l:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		l.text:SetPoint("CENTER")
		l.text:SetText(label)
		local v = plate(parent, w - labelW - 4, 24)
		v:SetPoint("LEFT", l, "RIGHT", 4, 0)
		v.text = v:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
		v.text:SetPoint("CENTER")
		return v.text
	end
	e.values = {}
	for i, def in ipairs(END_ROWS) do
		e.values[def.key] = row(e, 14, -58 - (i - 1) * 30, 290, 150, def.label)
		e.values[def.key]:SetTextColor(def.color[1], def.color[2], def.color[3])
	end
	e.values.ante = row(e, 314, -58, 148, 70, "Ante")
	e.values.ante:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	e.values.legs = row(e, 314, -88, 148, 70, "Legs")
	e.values.legs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	e.byBox = plate(e, 148, 112)
	e.byBox:SetPoint("TOPLEFT", 314, -118)
	e.byLabel = e.byBox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	e.byLabel:SetPoint("TOP", 0, -6)
	e.byName = e.byBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	e.byName:SetPoint("TOP", e.byLabel, "BOTTOM", 0, -4)
	e.byName:SetWidth(140)
	e.byToken = token(e.byBox, 50)
	e.byToken:SetPoint("BOTTOM", 0, 8)

	e.newRun = button(e, "New run", 200, UI.NewRun)
	e.newRun:SetPoint("BOTTOM", 0, 16)
	e:Hide()
end

local function BuildCashOut(f)
	local c = board(f.table, 424, 214)
	c:SetPoint("TOP", f.table, "TOP", 0, -24)
	c:SetFrameLevel(f.table:GetFrameLevel() + 12)
	f.cashOut = c

	local btn = CreateFrame("Button", nil, c, "BackdropTemplate")
	btn:SetSize(300, 44)
	btn:SetPoint("TOP", 0, -12)
	btn:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 2 })
	btn:SetBackdropColor(0.55, 0.32, 0.07, 1)
	btn:SetBackdropBorderColor(1, 0.85, 0.5, 1)
	btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	outlined(btn.text, 22)
	btn.text:SetPoint("CENTER")
	btn:SetScript("OnClick", function() UI.CashOut() end)
	btn:SetScript("OnEnter", function(self) self:SetBackdropColor(0.66, 0.40, 0.10, 1) end)
	btn:SetScript("OnLeave", function(self) self:SetBackdropColor(0.55, 0.32, 0.07, 1) end)
	c.button = btn

	c.token = token(c, 44)
	c.token:SetPoint("TOPLEFT", 16, -68)
	c.goal = text(c, "GameFontHighlightSmall")
	c.goal:SetPoint("TOPLEFT", 70, -68)
	c.target = c:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(c.target, 22)
	c.target:SetPoint("TOPLEFT", c.goal, "BOTTOMLEFT", 0, -2)
	c.target:SetTextColor(1, 0.4, 0.32)
	c.legName = text(c, "GameFontDisableSmall")
	c.legName:SetPoint("TOPLEFT", c.target, "BOTTOMLEFT", 0, -1)
	c.legPay = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	c.legPay:SetPoint("RIGHT", c, "TOPRIGHT", -18, -90)

	-- A dotted rule, then the rest of the payout.
	for k = 0, 50 do
		local dot = c:CreateTexture(nil, "ARTWORK")
		dot:SetSize(2, 2)
		dot:SetPoint("TOPLEFT", 18 + k * 8, -124)
		dot:SetColorTexture(0.75, 0.75, 0.75, 0.8)
	end
	c.handsN = c:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(c.handsN, 20)
	c.handsN:SetPoint("TOPLEFT", 18, -136)
	c.handsN:SetTextColor(0.4, 0.7, 1)
	local hl = text(c, "GameFontHighlight")
	hl:SetPoint("LEFT", c.handsN, "RIGHT", 8, 0)
	hl:SetText("Unused hands  |cff999999(1 silver each)|r")
	c.handsPay = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	c.handsPay:SetPoint("RIGHT", c, "TOPRIGHT", -18, -146)
	local il = text(c, "GameFontHighlight")
	il:SetPoint("TOPLEFT", 18, -172)
	il:SetText("Interest  |cff999999(1 per 5 silver held, up to 5)|r")
	c.interestPay = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	c.interestPay:SetPoint("RIGHT", c, "TOPRIGHT", -18, -178)
	c:Hide()
end

-- The Card Backs board over the table: every design in the current leg's colour, the locked ones
-- dimmed with what unlocks them, and the three leg colours of the chosen design along the bottom.
local BACK_GAP = 40

local function RefreshBacks()
	local p = frame.backsPanel
	local r, stats = run(), ns.Core.GetStats()
	local chosen = chosenBack()
	for i, def in ipairs(Backs.LIST) do
		local item = p.items[i]
		local open = Backs.Unlocked(def, stats, r)
		PaintBack(item.backParts, def, r.leg)
		DimBack(item.backParts, open and 1 or 0.3)
		item.name:SetText(def.name)
		item.name:SetTextColor(open and 1 or 0.5, open and 0.82 or 0.5, open and 0 or 0.5)
		if def == chosen then
			item:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
			item.state:SetText("|cff40ff40In use|r")
		elseif open then
			item:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
			item.state:SetText("|cffbfbfbfClick to use|r")
		else
			item:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
			item.state:SetText("|cff808080" .. def.need .. "|r")
		end
	end
	for leg, mini in ipairs(p.legs) do PaintBack(mini.backParts, chosen, leg) end
end

local function BuildBacks(f)
	local p = board(f.table, TABLE_W + 8, H - 108 - 12 + 6, "Card Backs", { 0.30, 0.17, 0.07 })
	p:SetPoint("TOPLEFT", f.table, "TOPLEFT", -4, 2)
	p:SetFrameLevel(f.table:GetFrameLevel() + 30)
	f.backsPanel = p

	p.items = {}
	local n = #Backs.LIST
	local x0 = (TABLE_W + 8 - (n * CARD_W + (n - 1) * BACK_GAP)) / 2
	for i, def in ipairs(Backs.LIST) do
		local item = CreateFrame("Button", nil, p, "BackdropTemplate")
		item:SetSize(CARD_W, CARD_H)
		item:SetPoint("TOPLEFT", p, "TOPLEFT", x0 + (i - 1) * (CARD_W + BACK_GAP), -66)
		item:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 2 })
		item:SetBackdropColor(0.06, 0.04, 0.02, 1)
		item.backParts = BuildBack(item, 3)
		item.name = item:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		item.name:SetPoint("TOP", item, "BOTTOM", 0, -6)
		item.name:SetWidth(CARD_W + BACK_GAP - 4)
		item.state = item:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		item.state:SetPoint("TOP", item.name, "BOTTOM", 0, -3)
		item.state:SetWidth(CARD_W + BACK_GAP - 4)
		item:SetScript("OnClick", function() UI.ChooseBack(def.id) end)
		p.items[i] = item
	end

	local legsLabel = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	legsLabel:SetPoint("TOP", p, "TOP", 0, -222)
	legsLabel:SetText("THE COLOUR ALWAYS SHOWS THE LEG")
	p.legs = {}
	local mw, mh, gap = 40, 58, 90
	local lx0 = (TABLE_W + 8 - (3 * mw + 2 * gap)) / 2
	for leg = 1, #L.LEGS do
		local mini = CreateFrame("Frame", nil, p, "BackdropTemplate")
		mini:SetSize(mw, mh)
		mini:SetPoint("TOPLEFT", p, "TOPLEFT", lx0 + (leg - 1) * (mw + gap), -240)
		mini:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
		mini:SetBackdropColor(0.06, 0.04, 0.02, 1)
		mini:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
		mini.backParts = BuildBack(mini, 2, 0.6)
		local label = mini:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		label:SetPoint("LEFT", mini, "RIGHT", 6, 0)
		label:SetText(L.LEGS[leg].name)
		p.legs[leg] = mini
	end

	p.done = button(p, "Done", 110, function() UI.CloseBacks() end)
	p.done:SetPoint("BOTTOMRIGHT", -14, 14)
	p:Hide()
end

-- Options: the way to the card backs and to a new run from anywhere in a run, the shop included.
-- New Run asks once more before it throws the run away.
local function BuildOptions(f)
	local o = board(f.table, 300, 180, "Options", { 0.30, 0.17, 0.07 })
	o:SetPoint("TOP", f.table, "TOP", 0, -60)
	o:SetFrameLevel(f.table:GetFrameLevel() + 34)
	f.options = o

	o.backs = button(o, "Card Backs", 220, function()
		UI.CloseOptions()
		UI.OpenBacks()
	end)
	o.backs:SetPoint("TOP", 0, -56)
	o.newRun = button(o, "New Run", 220, function() UI.ConfirmNewRun(true) end)
	o.newRun:SetPoint("TOP", o.backs, "BOTTOM", 0, -12)
	o.resume = button(o, "Resume", 220, function() UI.CloseOptions() end)
	o.resume:SetPoint("TOP", o.newRun, "BOTTOM", 0, -12)

	o.ask = o:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	o.ask:SetPoint("TOP", 0, -56)
	o.ask:SetWidth(260)
	o.ask:SetText("Abandon this run and deal a new one?")
	o.ask2 = o:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	o.ask2:SetPoint("TOP", o.ask, "BOTTOM", 0, -6)
	o.ask2:SetWidth(260)
	o.ask2:SetText("The furthest ante it reached still counts toward card backs.")
	o.yes = button(o, "Start over", 120, function()
		UI.CloseOptions()
		UI.NewRun()
	end)
	o.yes:SetPoint("BOTTOMRIGHT", o, "BOTTOM", -4, 20)
	o.no = button(o, "Keep flying", 120, function() UI.ConfirmNewRun(false) end)
	o.no:SetPoint("BOTTOMLEFT", o, "BOTTOM", 4, 20)
	o:Hide()
end

function UI.ConfirmNewRun(asking)
	local o = frame and frame.options
	if not o then return end
	for _, w in ipairs({ o.backs, o.newRun, o.resume }) do w:SetShown(not asking) end
	for _, w in ipairs({ o.ask, o.ask2, o.yes, o.no }) do w:SetShown(asking) end
end

-- Opens Options. Like the Card Backs board it holds `busy`, so the table underneath ignores clicks.
function UI.OpenOptions()
	if not frame or busy then return end
	local phase = run().phase
	if phase ~= "play" and phase ~= "shop" then return end
	optionsOpen = true
	setBusy(true)
	GameTooltip:Hide()
	UI.ConfirmNewRun(false)
	frame.options:Show()
	UI.RefreshButtons()
end

function UI.CloseOptions()
	if not optionsOpen then return end
	optionsOpen = false
	setBusy(false)
	frame.options:Hide()
	UI.Refresh()
end

function UI.IsOptionsOpen()
	return optionsOpen
end

-- Opens the board. It holds `busy` while open, so nothing on the table underneath takes a click.
function UI.OpenBacks()
	if not frame or busy then return end
	choosing = true
	setBusy(true)
	GameTooltip:Hide()
	RefreshBacks()
	frame.backsPanel:Show()
	UI.RefreshButtons()
end

function UI.CloseBacks()
	if not choosing then return end
	choosing = false
	setBusy(false)
	frame.backsPanel:Hide()
	UI.Refresh()
end

function UI.ChooseBack(id)
	local def = Backs.BY_ID[id]
	if not def then return end
	if not Backs.Unlocked(def, ns.Core.GetStats(), run()) then
		sound("IG_QUEST_FAILED")
		UI.Message(def.name .. ": " .. def.need, 0.8, 0.8, 0.8)
		return
	end
	ns.Core.SetCardBack(id)
	sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	RefreshBacks()
	PaintDeck()
	for _, b in pairs(cardFrames) do PaintBack(b.backParts, def, run().leg) end
end

function UI.IsChoosingBack()
	return choosing
end

local function BuildFx(f)
	-- Floating numbers, banners and the flying shop icon ride above everything on the table.
	local fx = CreateFrame("Frame", nil, f.table)
	fx:SetAllPoints()
	fx:SetFrameLevel(f.table:GetFrameLevel() + 40)
	f.fx = fx
	local bs = board(fx, 380, 86)
	bs:SetPoint("CENTER", f.table, "TOP", 0, -110)
	bs:SetFrameLevel(fx:GetFrameLevel() + 1)
	bs.stripe = bs:CreateTexture(nil, "ARTWORK")
	bs.stripe:SetPoint("TOPLEFT", 2, -2)
	bs.stripe:SetPoint("TOPRIGHT", -2, -2)
	bs.stripe:SetHeight(6)
	bs:Hide()
	f.bannerBoard = bs
	f.banner = bs:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(f.banner, 30)
	f.banner:SetPoint("CENTER", bs, "CENTER", 0, 10)
	f.bannerSub = bs:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	f.bannerSub:SetPoint("TOP", f.banner, "BOTTOM", 0, -6)
	f.flyer = fx:CreateTexture(nil, "OVERLAY")
	f.flyer:SetSize(40, 40)
	f.flyer:Hide()

	-- Fire under the Chips x Mult readout (left panel), and a burst under the total on the table.
	f.handFire = Fire.NewEmitter(f, f.left:GetFrameLevel() - f:GetFrameLevel() + 10)
	f.handFire:SetSpan(FIRE_X0, FIRE_X1, FIRE_Y)
	f.totalFire = Fire.NewEmitter(f.table, 38)
	f.totalFire:SetSpan(PLAY_AREA_W / 2 - 80, PLAY_AREA_W / 2 + 80, -84)
end

function UI.Create()
	if frame then return frame end
	local f = CreateFrame("Frame", "FlightDeckFrame", UIParent, "BackdropTemplate")
	frame = f
	f:SetSize(W, H)
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		ns.Core.SavePosition(point, relPoint, x, y)
	end)
	f:SetBackdrop({
		bgFile = WHITE,
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	f:SetBackdropColor(0.05, 0.17, 0.14, 0.96)
	f:SetBackdropBorderColor(0.75, 0.6, 0.3, 1)
	f:Hide()

	local pos = ns.Core.GetPosition()
	if pos then
		f:SetPoint(pos.point, UIParent, pos.relPoint, pos.x, pos.y)
	else
		f:SetPoint("CENTER", 0, 40)
	end

	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.title:SetPoint("TOPLEFT", 14, -10)
	f.title:SetText("Flight Deck")
	f.subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	f.subtitle:SetPoint("LEFT", f.title, "RIGHT", 10, -1)

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 0, 0)

	BuildLeft(f)
	BuildTrinkets(f)
	BuildTable(f)
	BuildShop(f)
	BuildEnd(f)
	BuildCashOut(f)
	BuildBacks(f)
	BuildOptions(f)
	BuildFx(f)

	-- Runs only while something is being dragged, like the tween driver.
	dragDriver = CreateFrame("Frame")
	dragDriver:Hide()
	dragDriver:SetScript("OnUpdate", DragUpdate)

	f:SetScript("OnShow", function() UI.Refresh() end)
	f:SetScript("OnHide", function()
		EndDrag()
		UI.CloseBacks()
		UI.CloseOptions()
	end)
	tinsert(UISpecialFrames, "FlightDeckFrame") -- Escape closes it
	return f
end

---------------------------------------------------------------------------------------------------
-- Refresh: puts every label and panel in line with the run. Skipped while an animation owns them.

function UI.RefreshPreview()
	local r = run()
	local f = frame
	local sel = r.phase == "play" and selectedList(r) or {}
	if #sel > 0 then
		local hand = L.Evaluate(L.Selected(r, sel))
		local chips, mult, lv = L.HandBase(r, hand)
		f.previewName:SetText(L.HAND_INFO[hand].name .. "  |cff999999lvl " .. lv .. "|r")
		SetReadout(chips, mult)
	else
		f.previewName:SetText(r.phase == "play" and "|cff808080Pick up to five cards|r" or "")
		SetReadout(nil)
	end
end

local function RefreshLeft(r)
	local f = frame
	local round = r.round
	local shop = r.phase == "shop"
	for _, w in ipairs({ f.legBar, f.legTitle, f.legBlock, f.legToken, f.goalPlate, f.stormText, f.scorePlate,
			f.readoutPlate, f.readout }) do
		w:SetShown(not shop)
	end
	for _, w in ipairs({ f.sign, f.signTag, f.nextLabel, f.nextText, f.nextTarget }) do w:SetShown(shop) end

	if shop then
		f.sign:SetAlpha(1)
		f.sign:SetPoint("TOP", f.left, "TOP", 0, SIGN_Y)
		f.nextText:SetText(L.LegName(r))
		f.nextTarget:SetText("Score at least " .. fmt(L.Target(r)))
	else
		local c = Backs.Color(r.leg)
		local st = round and round.storm and L.StormById(round.storm)
		f.legBar:SetColorTexture(c[1], c[2], c[3], 1)
		f.legBlock:SetColorTexture(c[1] * 0.45, c[2] * 0.45, c[3] * 0.45, 1)
		f.legTitle:SetText(L.LegName(r))
		SetToken(f.legToken, L.LegIcon(r), c)
		f.rewardText:SetText("Reward: |cffd9d9d9" .. L.LEGS[r.leg].reward .. " silver|r")
		f.stormText:SetText(st and (st.name .. ": " .. st.text) or "")
		if round then
			f.targetText:SetText(fmt(round.target))
			f.scoreText:SetText(fmt(round.score))
		end
	end
	if round then
		f.handsText:SetText(round.hands)
		f.discardsText:SetText(round.discards)
	end
	f.silverText:SetText(fmt(r.silver))
	f.anteText:SetText(r.ante .. "|cff999999 / " .. L.ANTES .. "|r")
	f.legText:SetText(r.leg .. "|cff999999 / " .. #L.LEGS .. "|r")
	UI.RefreshPreview()
end

local function RefreshTrinkets(r)
	for i, slot in ipairs(frame.trinketSlots) do
		local inst = r.trinkets[i]
		slot.inst = inst
		slot.index = i
		if not (drag and drag.w == slot) then
			A.Cancel(slot.slideTw)
			slot.px, slot.py = SLOT_X0 + (i - 1) * SLOT_GAP, SLOT_Y
			slot:SetPoint("TOPLEFT", frame, "TOPLEFT", slot.px, SLOT_Y)
		end
		slot:SetBackdropBorderColor(GILT_DIM[1], GILT_DIM[2], GILT_DIM[3], 1)
		if inst then
			local def = L.TRINKETS[inst.id]
			slot.icon:SetTexture(iconPath(def and def.icon))
			slot.icon:SetAlpha(1)
			slot.icon:Show()
		else
			slot.icon:Hide()
		end
	end
	RefreshSell()
end

-- Snaps the hand to the run, or deals it if the table is empty (a new leg, a new run, the first
-- time the window opens this session).
local function RefreshHand(r)
	if r.phase ~= "play" then
		ReleaseAll()
		frame.deck:Hide()
		return
	end
	local inHand = {}
	for _, card in ipairs(r.round.hand) do inHand[card] = true end
	local stale = {}
	for card, b in pairs(cardFrames) do
		if not inHand[card] then stale[#stale + 1] = b end
	end
	for _, b in ipairs(stale) do Release(b) end
	for card in pairs(selected) do
		if not inHand[card] then selected[card] = nil end
	end

	local missing = 0
	for _, card in ipairs(r.round.hand) do
		if not cardFrames[card] then missing = missing + 1 end
	end
	if missing > 0 then
		setBusy(true)
		A.After(DealNew(0.1), finish)
	else
		SetDeckCount(#r.round.pile)
		for i, card in ipairs(r.round.hand) do
			local b = cardFrames[card]
			SetCard(b, card, L.IsGrounded(r, card))
			b:SetAlpha(1)
			b:EnableMouse(true)
		end
		LayoutHand(r.round.hand)
	end
end

function UI.RefreshButtons()
	local r = run()
	local playing = r.phase == "play" and not busy
	local n = selectedCount()
	local f = frame
	for _, b in ipairs({ f.playButton, f.discardButton, f.sortRank, f.sortSuit }) do
		b:SetShown(r.phase == "play")
	end
	f.playButton:SetEnabled(playing and n > 0)
	f.discardButton:SetEnabled(playing and n > 0 and r.round.discards > 0)
	f.sortRank:SetEnabled(playing)
	f.sortSuit:SetEnabled(playing)
	f.optionsButton:SetEnabled(not busy and (r.phase == "play" or r.phase == "shop"))
end

local function RefreshShop(r)
	local s = frame.shop
	if r.phase ~= "shop" then
		s:Hide()
		return
	end
	s:Show()
	s.bg:SetAlpha(1)
	local p = r.lastPayout
	if p then
		s.payout:SetText(string.format("+%d silver  |cffbfbfbf(leg %d, unused hands %d, interest %d)|r", p.total, p.leg, p.hands, p.interest))
	else
		s.payout:SetText("")
	end
	for i, panelFrame in ipairs(s.items) do
		local item = r.shop and r.shop.items[i]
		panelFrame:SetPoint("TOPLEFT", s, "TOPLEFT", (i - 1) * (ITEM_W + ITEM_GAP) + 8, ITEM_Y)
		if item then
			panelFrame:Show()
			if item.kind == "trinket" then
				local def = L.TRINKETS[item.id]
				panelFrame.icon:SetTexture(iconPath(def.icon))
				panelFrame.name:SetText(def.name)
				panelFrame.desc:SetText(def.text)
			else
				local info = L.HAND_INFO[item.hand]
				local lv = r.levels[item.hand] or 1
				panelFrame.icon:SetTexture(iconPath("INV_Misc_Book_09"))
				panelFrame.name:SetText("Tome: " .. info.name)
				panelFrame.desc:SetText(string.format("Raise %s to level %d (+%d Chips, +%d Mult).", info.name, lv + 1, info.lvChips, info.lvMult))
			end
			if item.sold then
				panelFrame.buy:SetText("Sold")
				panelFrame.buy:SetEnabled(false)
				panelFrame.price:SetText("|cff999999" .. item.cost .. " silver|r")
				panelFrame:SetAlpha(0.5)
			else
				panelFrame.buy:SetText("Buy")
				panelFrame.buy:SetEnabled(r.silver >= item.cost)
				local c = r.silver >= item.cost and "ffd100" or "ff6655"
				panelFrame.price:SetText("|cff" .. c .. item.cost .. " silver|r")
				panelFrame:SetAlpha(1)
			end
		else
			panelFrame:Hide()
		end
	end
	s.reroll:SetText("Reroll  (" .. r.rerollCost .. " silver)")
	s.reroll:SetEnabled(r.silver >= r.rerollCost)
	s.next:SetText("Next Leg")
end

local function RefreshEnd(r)
	local e = frame.endPanel
	if r.phase ~= "won" and r.phase ~= "lost" then
		e:Hide()
		frame.wash:Hide()
		return
	end
	e:Show()
	frame.wash:Show()
	local won = r.phase == "won"
	if won then
		e.title:SetText("Journey's End")
		e.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		frame.wash.tex:SetColorTexture(0.55, 0.42, 0.08, 0.35)
		e.byLabel:SetText("Landed after")
	else
		e.title:SetText("Grounded")
		e.title:SetTextColor(1, 0.33, 0.28)
		frame.wash.tex:SetColorTexture(0.62, 0.10, 0.08, 0.45)
		e.byLabel:SetText("Grounded by")
	end
	local t = r.tally or { played = 0, discarded = 0, bought = 0, rerolls = 0, hands = {} }
	local most, n = L.MostPlayed(r)
	local v = e.values
	v.best:SetText(fmt(r.bestHand))
	v.most:SetText(most and (L.HAND_INFO[most].name .. "  |cff999999(" .. n .. ")|r") or "-")
	v.played:SetText(t.played)
	v.discarded:SetText(t.discarded)
	v.bought:SetText(t.bought)
	v.rerolls:SetText(t.rerolls)
	v.ante:SetText(r.ante)
	v.legs:SetText(r.legsCleared)
	local st = r.round and r.round.storm and L.StormById(r.round.storm)
	e.byName:SetText(st and st.name or L.LegName(r))
	SetToken(e.byToken, L.LegIcon(r), Backs.Color(r.leg))
end

-- Everything but the cards. The animations call it directly when they hand over to a new panel.
RefreshPanels = function(r)
	RefreshLeft(r)
	RefreshTrinkets(r)
	RefreshShop(r)
	RefreshEnd(r)
	UI.RefreshButtons()
end

function UI.Refresh()
	if not frame or not frame:IsShown() then return end
	frame.subtitle:SetText(UnitOnTaxi and UnitOnTaxi("player") and "in flight" or "on the ground")
	if busy then return end
	local r = run()
	RefreshPanels(r)
	RefreshHand(r)
	UI.RefreshButtons()
end

function UI.Show()
	UI.Create()
	frame:Show()
end

function UI.Hide()
	if frame then frame:Hide() end
end

function UI.Toggle()
	UI.Create()
	frame:SetShown(not frame:IsShown())
end

function UI.IsShown()
	return frame ~= nil and frame:IsShown()
end

-- For tests: the frame showing a card, if any, and how many cards are on the table.
function UI.CardFrame(card)
	return cardFrames[card]
end

-- For tests: the hottest each fire burned during the last hand (0 if it never lit).
function UI.FirePeak()
	return frame.handFire.peak, frame.totalFire.peak
end

-- For tests: what is being dragged ("card" or "trinket"), if anything.
function UI.Dragging()
	return drag and drag.kind or nil
end

function UI.CardCount()
	local n = 0
	for _ in pairs(cardFrames) do n = n + 1 end
	return n
end
