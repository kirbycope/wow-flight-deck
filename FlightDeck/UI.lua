-- The Flight Deck window. Each card on the table has its own frame, bound to that card's table, so a
-- card can be followed as it is dealt from the deck, lifted, sorted, played, scored and thrown away.
-- Positions are kept in table coordinates (b.x, b.y = top left at scale 1) and applied by place().
-- While an animation is running the window is `busy`: input is ignored and Refresh() leaves the
-- numbers alone, so the counters the animation is ticking are not overwritten by the final values.

local ADDON, ns = ...
local L, A, Fire = ns.Logic, ns.Anim, ns.Fire

local UI = {}
ns.UI = UI

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local SUIT_TEX = { MEDIA .. "spade", MEDIA .. "heart", MEDIA .. "club", MEDIA .. "diamond" }
local SUIT_COLOR = {
	{ 0.10, 0.10, 0.14 },
	{ 0.80, 0.10, 0.12 },
	{ 0.10, 0.10, 0.14 },
	{ 0.80, 0.10, 0.12 },
}
local CARD_FACE = { 0.97, 0.95, 0.88 }
local CARD_GROUNDED = { 0.55, 0.55, 0.58 }
local CARD_BACK = { 0.13, 0.22, 0.45 }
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
local FIRE_X0, FIRE_X1, FIRE_Y = 22, LEFT_W - 6, -352 -- just under the Chips x Mult readout

local frame
local busy = false
local selected = {}   -- [card] = true
local cardFrames = {} -- [card] = frame
local pool = {}
local hovered         -- the card frame under the mouse

local function fmt(n)
	n = math.floor((n or 0) + 0.5)
	if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
	return tostring(n)
end

local function trimNumber(x)
	if x == math.floor(x) then return tostring(x) end
	return string.format("%.1f", x)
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
local function place(b)
	local sc = math.max(0.05, b.sc or 1)
	local sx = math.max(0.02, b.sx or 1)
	b:SetScale(sc)
	b:SetWidth(CARD_W * sx)
	local left = b.x + CARD_W / 2 - CARD_W * sx * sc / 2
	local top = b.y - CARD_H / 2 + CARD_H * sc / 2
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", frame.table, "TOPLEFT", left / sc, top / sc)
end

local function SetFaceUp(b, up)
	b.faceUp = up
	b.back:SetShown(not up)
	b.backIcon:SetShown(not up)
	b.rank:SetShown(up)
	b.rankLow:SetShown(up)
	b.small:SetShown(up)
	b.big:SetShown(up)
end

local function SetBorder(b)
	if b.card and selected[b.card] then
		b:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
	else
		b:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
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
	b.big:SetTexture(SUIT_TEX[card.s])
	b.big:SetVertexColor(c[1], c[2], c[3])
	local face = grounded and CARD_GROUNDED or CARD_FACE
	b:SetBackdropColor(face[1], face[2], face[3], 1)
	b.grounded = grounded
	SetBorder(b)
end

local OnCardClick, OnCardEnter, OnCardLeave
local RefreshPanels

local function CreateCard(parent)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(CARD_W, CARD_H)
	b:SetBackdrop({
		bgFile = WHITE,
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	b.rank:SetPoint("TOPLEFT", 7, -6)
	b.rank:SetShadowOffset(0, 0)
	b.small = b:CreateTexture(nil, "OVERLAY")
	b.small:SetSize(14, 14)
	b.small:SetPoint("TOPLEFT", 8, -26)
	b.big = b:CreateTexture(nil, "ARTWORK")
	b.big:SetSize(34, 34)
	b.big:SetPoint("CENTER", 5, -10)
	b.rankLow = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	b.rankLow:SetPoint("BOTTOMRIGHT", -7, 6)
	b.rankLow:SetShadowOffset(0, 0)
	b.back = b:CreateTexture(nil, "OVERLAY", nil, 1)
	b.back:SetPoint("TOPLEFT", 3, -3)
	b.back:SetPoint("BOTTOMRIGHT", -3, 3)
	b.back:SetColorTexture(CARD_BACK[1], CARD_BACK[2], CARD_BACK[3], 1)
	b.backIcon = b:CreateTexture(nil, "OVERLAY", nil, 2)
	b.backIcon:SetSize(34, 34)
	b.backIcon:SetPoint("CENTER")
	b.backIcon:SetTexture(iconPath("Ability_Mount_Gryphon_01"))
	b.backIcon:SetAlpha(0.75)
	b:SetScript("OnClick", function(self) OnCardClick(self) end)
	b:SetScript("OnEnter", function(self) OnCardEnter(self) end)
	b:SetScript("OnLeave", function(self) OnCardLeave(self) end)
	b.x, b.y, b.sc, b.sx = 0, 0, 1, 1
	return b
end

local function Acquire(card, x, y, faceUp)
	local b = table.remove(pool) or CreateCard(frame.table)
	b.free = false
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

local function Shake(b)
	local base
	A.Tween(0.3, function(_, p)
		b.x = base + 5 * math.sin(p * math.pi * 6) * (1 - p)
		place(b)
	end, { ease = "linear", onStart = function() base = b.x end,
		onDone = function() b.x = base place(b) end })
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
		if b then Move(b, targets[i].x, targets[i].y, dur, { delay = delay }) end
	end
end

local function SetDeckCount(n)
	frame.deckCount:SetText(n)
	frame.deck:SetShown(n > 0)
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

local function Banner(title, color, sub, hold)
	local b, s = frame.banner, frame.bannerSub
	b:SetText(title)
	b:SetTextColor(color[1], color[2], color[3])
	s:SetText(sub or "")
	b:Show()
	s:Show()
	hold = hold or 0.8
	A.Tween(0.3, function(p)
		b:SetPoint("CENTER", frame.table, "TOP", 0, -110 + 14 * (1 - p))
		b:SetAlpha(p)
		s:SetAlpha(p)
	end, { ease = "back" })
	A.Tween(0.3, function(p)
		b:SetAlpha(1 - p)
		s:SetAlpha(1 - p)
	end, { delay = 0.3 + hold, onDone = function() b:Hide() s:Hide() end })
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
			s:SetBackdropBorderColor(A.Lerp(GOLD[1], 0.3, p), A.Lerp(GOLD[2], 0.3, p), A.Lerp(GOLD[3], 0.3, p), 1)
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

local function finish()
	busy = false
	if frame then UI.Refresh() end
end

function UI.IsBusy()
	return busy
end

---------------------------------------------------------------------------------------------------
-- Card input

OnCardClick = function(self)
	if busy or not self.card then return end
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

OnCardEnter = function(self)
	if not self.card then return end
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:AddLine(L.CardName(self.card))
	GameTooltip:AddLine("+" .. L.CardChips(self.card) .. " Chips when scored", CHIP_BLUE[1], CHIP_BLUE[2], CHIP_BLUE[3])
	if self.grounded then
		GameTooltip:AddLine("Grounded by the storm: scores nothing.", 1, 0.3, 0.3)
	end
	GameTooltip:Show()
	if busy then return end
	hovered = self
	local r = run()
	if r.phase == "play" then LayoutHand(r.round.hand, 0.08) end
end

OnCardLeave = function(self)
	GameTooltip:Hide()
	if hovered ~= self then return end
	hovered = nil
	if busy then return end
	local r = run()
	if r.phase == "play" then LayoutHand(r.round.hand, 0.08) end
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
		f.previewValue:SetText(chipsMult(st.chipsAfter, st.multAfter))
		Ignite(st.chipsAfter * st.multAfter, result.target)
	end
end

function UI.Play()
	if busy then return end
	local r = run()
	local target = r.round.target
	local result, err = L.Play(r, selectedList(r))
	if not result then
		warn(err)
		return
	end
	result.target = target
	selected = {}
	busy = true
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
		f.previewValue:SetText(chipsMult(result.baseChips, result.baseMult))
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
		f.previewValue:SetText("")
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
		local hold = Banner("Smooth landing!", GOLD, "All " .. L.ANTES .. " antes cleared")
		A.After(hold, function()
			ReleaseAll()
			RefreshPanels(r)
			A.Fade(f.endPanel, 0, 1, 0.4, { onDone = finish })
		end)
		return
	end
	local p = r.lastPayout
	local hold = Banner("Leg cleared", GOLD, p and ("+" .. p.total .. " silver") or nil)
	if p then
		CountUp(f.silverText, r.silver - p.total, r.silver, 0.6, "Silver  |cffd9d9d9", "|r")
	end
	A.After(hold, function()
		ReleaseAll()
		f.deck:Hide()
		RefreshPanels(r)
		local shop = f.shop
		for i, item in ipairs(shop.items) do
			local x = (i - 1) * (172 + 12) + 8
			A.Fade(item, 0, 1, 0.25, { delay = (i - 1) * 0.08 })
			A.Tween(0.3, function(q)
				item:SetPoint("TOPLEFT", shop, "TOPLEFT", x, -44 - 40 * (1 - q))
			end, { delay = (i - 1) * 0.08, ease = "back" })
		end
		A.After(0.5, finish)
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
	local hold = Banner("Grounded", { 1, 0.35, 0.3 }, fmt(r.round.score) .. " of " .. fmt(r.round.target))
	A.After(hold, function()
		ReleaseAll()
		f.deck:Hide()
		RefreshPanels(r)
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
	busy = true
	UI.Message("")
	UI.RefreshButtons()
	frame.discardsText:SetText("Discards  |cffff5555" .. r.round.discards .. "|r")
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
	busy = true
	UI.Message("")
	sound("LOOT_WINDOW_COIN_SOUND")
	local ix, iy = (i - 1) * (172 + 12) + 8 + 86, -44 - 30
	if item.kind == "trinket" then
		local slot = #r.trinkets
		local sx, sy = slotCentre(slot)
		frame.trinketSlots[slot].icon:Hide()
		Fly(iconPath(L.TRINKETS[item.id].icon), ix, iy, sx, sy, 0.45, function()
			finish()
			BumpSlot(slot)
		end)
	else
		-- Flight manuals land on the Hand levels button.
		Fly(iconPath("INV_Misc_Book_09"), ix, iy, -110, -318, 0.5, function()
			finish()
			Float(L.HAND_INFO[item.hand].name .. "  lvl " .. r.levels[item.hand], GOLD, -110, -300, 15)
		end)
	end
	frame.silverText:SetText("Silver  |cffd9d9d9" .. r.silver .. "|r")
end

function UI.Reroll()
	if busy then return end
	local ok, err = L.Reroll(run())
	if not ok then
		warn(err)
		return
	end
	busy = true
	sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	RefreshPanels(run())
	for k, item in ipairs(frame.shop.items) do
		A.Fade(item, 0, 1, 0.2, { delay = (k - 1) * 0.06 })
	end
	A.After(0.3, finish)
end

function UI.NextLeg()
	if busy then return end
	local r = run()
	if not L.LeaveShop(r) then return end
	selected = {}
	busy = true
	UI.Message("")
	ReleaseAll()
	RefreshPanels(r)
	local st = r.round.storm and L.StormById(r.round.storm)
	local hold
	if st then
		sound("UI_RAID_BOSS_WHISPER_WARNING")
		hold = Banner(st.name, { 1, 0.45, 0.35 }, st.text, 1.1)
	else
		hold = Banner(L.LegName(r), { 1, 1, 1 }, "Ante " .. r.ante .. "  -  target " .. fmt(r.round.target), 0.6)
	end
	A.After(DealNew(hold * 0.5), finish)
end

---------------------------------------------------------------------------------------------------
-- Trinket row

local function TrinketTooltip(self)
	if not self.inst then return end
	local def = L.TRINKETS[self.inst.id]
	if not def then return end
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:AddLine(def.name, 1, 0.82, 0)
	GameTooltip:AddLine(def.text, 1, 1, 1, true)
	if def.current then GameTooltip:AddLine("Currently " .. def.current(run()), 0.5, 1, 0.5) end
	GameTooltip:AddLine("Shift-click to sell for " .. L.SellValue(self.inst) .. " silver.", 0.6, 0.6, 0.6)
	GameTooltip:Show()
end

local function OnTrinketClick(self)
	if busy or not self.inst or not IsShiftKeyDown() then return end
	local def = L.TRINKETS[self.inst.id]
	local value = L.SellValue(self.inst)
	local r = run()
	if not L.Sell(r, self.index) then return end
	GameTooltip:Hide()
	busy = true
	sound("LOOT_WINDOW_COIN_SOUND")
	UI.Message("Sold " .. (def and def.name or "trinket") .. " for " .. value .. " silver.", 0.8, 0.8, 0.8)
	local x, y = slotCentre(self.index)
	Float("+" .. value .. " silver", { 0.85, 0.85, 0.85 }, x, y, 14)
	A.Fade(self.icon, 1, 0, 0.25, { onDone = function()
		self.icon:SetAlpha(1)
		finish()
	end })
end

---------------------------------------------------------------------------------------------------
-- New run

function UI.NewRun()
	A.CancelAll()
	ReleaseAll()
	ns.Core.NewRun()
	selected = {}
	busy = false
	if not frame then return end
	frame.playedLabel:Hide()
	frame.banner:Hide()
	frame.bannerSub:Hide()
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

	local y = -10
	local function line(template, gap)
		local fs = text(left, template)
		fs:SetPoint("TOPLEFT", 10, y)
		fs:SetWidth(LEFT_W - 32)
		y = y - (gap or 20)
		return fs
	end
	f.anteText = line("GameFontNormal", 18)
	f.legText = line("GameFontHighlightLarge", 24)
	f.stormText = line("GameFontNormalSmall", 34)
	f.stormText:SetTextColor(1, 0.45, 0.35)
	f.targetLabel = line("GameFontDisableSmall", 14)
	f.targetLabel:SetText("TARGET")
	f.targetText = line("GameFontHighlightLarge", 28)
	f.scoreLabel = line("GameFontDisableSmall", 14)
	f.scoreLabel:SetText("SCORE")
	f.scoreText = line("GameFontNormalHuge", 40)
	f.handsText = line("GameFontHighlight", 20)
	f.discardsText = line("GameFontHighlight", 20)
	f.silverText = line("GameFontHighlight", 34)
	f.previewName = line("GameFontNormal", 20)
	f.previewValue = line("GameFontHighlightLarge", 20)
	-- The hand readout sits on its own layer, above the fire that lights under it.
	local readout = CreateFrame("Frame", nil, f)
	readout:SetAllPoints(left)
	readout:SetFrameLevel(left:GetFrameLevel() + 20)
	f.previewName:SetParent(readout)
	f.previewValue:SetParent(readout)
	outlined(f.previewValue, 16)

	local levels = CreateFrame("Button", nil, left, "UIPanelButtonTemplate")
	levels:SetSize(LEFT_W - 32, 22)
	levels:SetPoint("BOTTOMLEFT", 10, 10)
	levels:SetText("Hand levels")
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
		s:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
		s.icon = s:CreateTexture(nil, "ARTWORK")
		s.icon:SetPoint("TOPLEFT", 2, -2)
		s.icon:SetPoint("BOTTOMRIGHT", -2, 2)
		s.index = i
		s:SetScript("OnEnter", TrinketTooltip)
		s:SetScript("OnLeave", function() GameTooltip:Hide() end)
		s:SetScript("OnClick", OnTrinketClick)
		f.trinketSlots[i] = s
	end
end

local function BuildTable(f)
	local t = CreateFrame("Frame", nil, f)
	t:SetPoint("TOPLEFT", LEFT_W + 12, -108)
	t:SetPoint("BOTTOMRIGHT", -12, 12)
	f.table = t

	-- The deck: a short stack of card backs with the count under it.
	local deck = CreateFrame("Frame", nil, t, "BackdropTemplate")
	deck:SetSize(CARD_W, CARD_H)
	deck:SetPoint("TOPLEFT", t, "TOPLEFT", DECK_X, DECK_Y)
	deck:SetFrameLevel(t:GetFrameLevel() + 2)
	for k = 2, 1, -1 do
		local under = deck:CreateTexture(nil, "BACKGROUND")
		under:SetSize(CARD_W - 6, CARD_H - 6)
		under:SetPoint("TOPLEFT", 3 + k * 2, -3 - k * 2)
		under:SetColorTexture(CARD_BACK[1] * 0.6, CARD_BACK[2] * 0.6, CARD_BACK[3] * 0.6, 1)
	end
	local face = deck:CreateTexture(nil, "ARTWORK")
	face:SetPoint("TOPLEFT", 3, -3)
	face:SetPoint("BOTTOMRIGHT", -3, 3)
	face:SetColorTexture(CARD_BACK[1], CARD_BACK[2], CARD_BACK[3], 1)
	local icon = deck:CreateTexture(nil, "OVERLAY")
	icon:SetSize(34, 34)
	icon:SetPoint("CENTER")
	icon:SetTexture(iconPath("Ability_Mount_Gryphon_01"))
	icon:SetAlpha(0.75)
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

	s.header = s:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	s.header:SetPoint("TOP", 0, -2)
	s.payout = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	s.payout:SetPoint("TOP", s.header, "BOTTOM", 0, -4)

	s.items = {}
	local itemW, gap = 172, 12
	for i = 1, L.SHOP_TRINKETS + 1 do
		local p = panel(s, 0.08, 0.06, 0.04, 0.85)
		p:SetSize(itemW, 176)
		p:SetPoint("TOPLEFT", s, "TOPLEFT", (i - 1) * (itemW + gap) + 8, -44)
		p.icon = p:CreateTexture(nil, "ARTWORK")
		p.icon:SetSize(40, 40)
		p.icon:SetPoint("TOP", 0, -10)
		p.name = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		p.name:SetPoint("TOP", p.icon, "BOTTOM", 0, -6)
		p.name:SetWidth(itemW - 16)
		p.desc = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		p.desc:SetPoint("TOP", p.name, "BOTTOM", 0, -6)
		p.desc:SetWidth(itemW - 20)
		p.desc:SetJustifyH("CENTER")
		p.buy = button(p, "Buy", 120, function() UI.Buy(i) end)
		p.buy:SetPoint("BOTTOM", 0, 10)
		s.items[i] = p
	end

	s.reroll = button(s, "Reroll", 130, UI.Reroll)
	s.reroll:SetPoint("BOTTOMLEFT", 8, 34)
	s.next = button(s, "Next leg", 200, UI.NextLeg)
	s.next:SetPoint("BOTTOMRIGHT", -8, 34)
	s.hint = s:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	s.hint:SetPoint("BOTTOM", 0, 64)
	s.hint:SetText("Shift-click a trinket above to sell it.")
	s:Hide()
end

local function BuildEnd(f)
	local e = CreateFrame("Frame", nil, f.table)
	e:SetAllPoints()
	e:SetFrameLevel(f.table:GetFrameLevel() + 10)
	f.endPanel = e
	e.title = e:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	e.title:SetPoint("TOP", 0, -30)
	e.body = e:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	e.body:SetPoint("TOP", e.title, "BOTTOM", 0, -18)
	e.body:SetWidth(460)
	e.body:SetJustifyH("CENTER")
	e.newRun = button(e, "New run", 160, UI.NewRun)
	e.newRun:SetPoint("TOP", e.body, "BOTTOM", 0, -24)
	e:Hide()
end

local function BuildFx(f)
	-- Floating numbers, banners and the flying shop icon ride above everything on the table.
	local fx = CreateFrame("Frame", nil, f.table)
	fx:SetAllPoints()
	fx:SetFrameLevel(f.table:GetFrameLevel() + 40)
	f.fx = fx
	f.banner = fx:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	outlined(f.banner, 30)
	f.banner:SetPoint("CENTER", f.table, "TOP", 0, -110)
	f.banner:Hide()
	f.bannerSub = fx:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
	f.bannerSub:SetPoint("TOP", f.banner, "BOTTOM", 0, -6)
	f.bannerSub:Hide()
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
	BuildFx(f)

	f:SetScript("OnShow", function() UI.Refresh() end)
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
		f.previewValue:SetText(chipsMult(chips, mult))
	else
		f.previewName:SetText("")
		f.previewValue:SetText("")
	end
end

local function RefreshLeft(r)
	local f = frame
	f.anteText:SetText("Ante " .. r.ante .. " / " .. L.ANTES)
	local round = r.round
	f.legText:SetText(r.phase == "shop" and "Layover" or L.LegName(r))
	local st = round and round.storm and r.phase == "play" and L.StormById(round.storm)
	f.stormText:SetText(st and (st.name .. ": " .. st.text) or "")
	if round then
		f.targetText:SetText(fmt(round.target))
		f.scoreText:SetText(fmt(round.score))
		f.handsText:SetText("Hands  |cff66b3ff" .. round.hands .. "|r")
		f.discardsText:SetText("Discards  |cffff5555" .. round.discards .. "|r")
	end
	f.silverText:SetText("Silver  |cffd9d9d9" .. r.silver .. "|r")
	UI.RefreshPreview()
end

local function RefreshTrinkets(r)
	for i, slot in ipairs(frame.trinketSlots) do
		local inst = r.trinkets[i]
		slot.inst = inst
		slot:SetPoint("TOPLEFT", frame, "TOPLEFT", SLOT_X0 + (i - 1) * SLOT_GAP, SLOT_Y)
		slot:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
		if inst then
			local def = L.TRINKETS[inst.id]
			slot.icon:SetTexture(iconPath(def and def.icon))
			slot.icon:SetAlpha(1)
			slot.icon:Show()
		else
			slot.icon:Hide()
		end
	end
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
		busy = true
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
end

local function RefreshShop(r)
	local s = frame.shop
	if r.phase ~= "shop" then
		s:Hide()
		return
	end
	s:Show()
	s.header:SetText("Layover. Next: Ante " .. r.ante .. ", " .. L.LegName(r))
	local p = r.lastPayout
	if p then
		s.payout:SetText(string.format("+%d silver  (leg %d, unused hands %d, interest %d)", p.total, p.leg, p.hands, p.interest))
	else
		s.payout:SetText("")
	end
	for i, panelFrame in ipairs(s.items) do
		local item = r.shop and r.shop.items[i]
		panelFrame:SetPoint("TOPLEFT", s, "TOPLEFT", (i - 1) * (172 + 12) + 8, -44)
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
				panelFrame.name:SetText("Flight Manual: " .. info.name)
				panelFrame.desc:SetText(string.format("Raise %s to level %d (+%d Chips, +%d Mult).", info.name, lv + 1, info.lvChips, info.lvMult))
			end
			if item.sold then
				panelFrame.buy:SetText("Sold")
				panelFrame.buy:SetEnabled(false)
				panelFrame:SetAlpha(0.5)
			else
				panelFrame.buy:SetText("Buy  (" .. item.cost .. " silver)")
				panelFrame.buy:SetEnabled(r.silver >= item.cost)
				panelFrame:SetAlpha(1)
			end
		else
			panelFrame:Hide()
		end
	end
	s.reroll:SetText("Reroll  (" .. r.rerollCost .. ")")
	s.reroll:SetEnabled(r.silver >= r.rerollCost)
	s.next:SetText("Take off: " .. L.LegName(r))
end

local function RefreshEnd(r)
	local e = frame.endPanel
	if r.phase ~= "won" and r.phase ~= "lost" then
		e:Hide()
		return
	end
	e:Show()
	local stats = ns.Core.GetStats()
	if r.phase == "won" then
		e.title:SetText("Smooth landing!")
		e.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
	else
		e.title:SetText("Grounded")
		e.title:SetTextColor(1, 0.35, 0.3)
	end
	local round = r.round
	local lines = {}
	if r.phase == "lost" and round then
		lines[#lines + 1] = "Ante " .. r.ante .. ", " .. L.LegName(r) .. ": " .. fmt(round.score) .. " of " .. fmt(round.target)
	else
		lines[#lines + 1] = "All " .. L.ANTES .. " antes cleared."
	end
	lines[#lines + 1] = "Best hand " .. fmt(r.bestHand) .. ",  legs cleared " .. r.legsCleared
	lines[#lines + 1] = " "
	lines[#lines + 1] = string.format("Runs %d,  wins %d,  best ante %d,  best hand %s",
		stats.runs, stats.wins, stats.bestAnte, fmt(stats.bestHand))
	e.body:SetText(table.concat(lines, "\n"))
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

function UI.CardCount()
	local n = 0
	for _ in pairs(cardFrames) do n = n + 1 end
	return n
end
