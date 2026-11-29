-- Flames for a hand that beats the leg's target. An emitter spawns additive flame tongues along a
-- horizontal span; each rises, sways, shrinks and cools from yellow through orange to red before it
-- fades, with a few embers flying higher and a pulsing glow underneath. The hotter the hand
-- (how many times over the target it scores), the faster, taller and whiter the fire, and at ten
-- times over it burns blue. Each emitter has its own frame, shown only while something burns.

local ADDON, ns = ...

local F = {}
ns.Fire = F

local MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"
local MAX_PARTICLES = 160

-- 0 below the target, 1 at it, 2 at twice it, 3 at four times, 4 (blue) at ten times.
function F.Level(score, target)
	if not target or target <= 0 or not score or score < target then return 0 end
	local ratio = score / target
	if ratio >= 10 then return 4 end
	if ratio >= 4 then return 3 end
	if ratio >= 2 then return 2 end
	return 1
end

-- Birth, middle and death colours of a flame at each level.
F.PALETTES = {
	{ { 1.00, 0.85, 0.35 }, { 1.00, 0.42, 0.05 }, { 0.55, 0.04, 0.00 } },
	{ { 1.00, 0.92, 0.55 }, { 1.00, 0.50, 0.08 }, { 0.70, 0.08, 0.00 } },
	{ { 1.00, 1.00, 0.85 }, { 1.00, 0.62, 0.15 }, { 0.80, 0.12, 0.02 } },
	{ { 0.85, 0.95, 1.00 }, { 0.30, 0.55, 1.00 }, { 0.12, 0.05, 0.60 } },
}

-- Flames per second (for a 150 pixel span), flame width (height is 1.6 times it), rise speed,
-- embers per second. Enough flames overlap that they read as one sheet rather than separate spikes.
F.TUNING = {
	{ rate = 75,  size = 22, rise = 42, embers = 4 },
	{ rate = 105, size = 27, rise = 54, embers = 8 },
	{ rate = 140, size = 32, rise = 66, embers = 14 },
	{ rate = 175, size = 36, rise = 80, embers = 22 },
}

local function rand(a, b)
	return a + (b - a) * math.random()
end

local function lerp3(c1, c2, c3, p)
	local a, b, q
	if p < 0.5 then a, b, q = c1, c2, p * 2 else a, b, q = c2, c3, (p - 0.5) * 2 end
	return a[1] + (b[1] - a[1]) * q, a[2] + (b[2] - a[2]) * q, a[3] + (b[3] - a[3]) * q
end

local Emitter = {}
Emitter.__index = Emitter

-- parent: the frame whose TOPLEFT the span is measured from. levelOffset: frame level above it.
function F.NewEmitter(parent, levelOffset)
	local e = setmetatable({
		parent = parent, live = {}, pool = {}, level = 0, peak = 0, on = false,
		acc = 0, emberAcc = 0, time = 0, glowAlpha = 0, x0 = 0, x1 = 150, y = 0,
	}, Emitter)
	local f = CreateFrame("Frame", nil, parent)
	f:SetAllPoints(parent)
	f:SetFrameLevel(parent:GetFrameLevel() + (levelOffset or 30))
	f:Hide()
	e.frame = f
	-- A dark scorch under the fire, so additive flames stay saturated over the green felt.
	local shade = f:CreateTexture(nil, "BACKGROUND", nil, -1)
	shade:SetTexture(MEDIA .. "glow")
	shade:SetVertexColor(0, 0, 0)
	shade:SetAlpha(0)
	e.shade = shade
	local glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetTexture(MEDIA .. "glow")
	glow:SetBlendMode("ADD")
	glow:SetAlpha(0)
	e.glow = glow
	f:SetScript("OnUpdate", function(_, elapsed) e:Update(elapsed) end)
	e:SetSpan(0, 150, 0)
	return e
end

-- Flames rise from the line y, between x0 and x1, in the parent's TOPLEFT coordinates.
function Emitter:SetSpan(x0, x1, y)
	self.x0, self.x1, self.y = x0, x1, y
	self.glow:ClearAllPoints()
	self.glow:SetPoint("CENTER", self.parent, "TOPLEFT", (x0 + x1) / 2, y + 8)
	self.glow:SetSize((x1 - x0) + 60, 56)
	self.shade:ClearAllPoints()
	self.shade:SetPoint("CENTER", self.parent, "TOPLEFT", (x0 + x1) / 2, y + 22)
	self.shade:SetSize((x1 - x0) + 90, 110)
end

-- Lights the fire, or makes it hotter. It never cools during a hand; Stop() puts it out.
function Emitter:SetLevel(n)
	n = math.min(4, n or 0)
	if n <= 0 then return end
	if n > self.level then self.level = n end
	if n > self.peak then self.peak = n end
	if not self.on then
		self.on = true
		self.frame:Show()
	end
end

-- Stops new flames; the ones alive burn out on their own.
function Emitter:Stop()
	self.on = false
	self.level = 0
end

-- Puts everything out at once and forgets the peak.
function Emitter:Reset()
	self:Stop()
	for _, p in ipairs(self.live) do
		p.tex:Hide()
		self.pool[#self.pool + 1] = p
	end
	self.live = {}
	self.peak = 0
	self.glowAlpha = 0
	self.glow:SetAlpha(0)
	self.shade:SetAlpha(0)
	self.frame:Hide()
end

function Emitter:IsBurning()
	return self.on
end

function Emitter:Count()
	return #self.live
end

function Emitter:Spawn(ember)
	if #self.live >= MAX_PARTICLES then return end
	local tune = F.TUNING[self.level]
	local p = table.remove(self.pool)
	if not p then
		local tex = self.frame:CreateTexture(nil, "ARTWORK")
		tex:SetBlendMode("ADD")
		p = { tex = tex }
	end
	p.ember = ember
	p.tex:SetTexture(MEDIA .. (ember and "glow" or "flame"))
	p.palette = F.PALETTES[self.level]
	p.t = 0
	-- Flames near the middle of the span burn a little taller.
	local u = math.random()
	local middle = 1 - math.abs(u * 2 - 1)
	p.x = self.x0 + (self.x1 - self.x0) * u
	p.y = self.y + rand(-3, 3)
	p.sway = rand(2, 6)
	p.freq = rand(6, 11)
	p.phase = rand(0, math.pi * 2)
	if ember then
		p.life = rand(0.8, 1.3)
		p.size = rand(4, 7)
		p.vy = tune.rise * rand(1.4, 1.9)
		p.sway = p.sway * 2.5
	else
		p.life = rand(0.45, 0.85)
		p.size = tune.size * rand(0.7, 1.15) * (0.8 + 0.4 * middle)
		p.vy = tune.rise * rand(0.8, 1.25)
	end
	p.tex:Show()
	self.live[#self.live + 1] = p
	self:Place(p, 0)
end

function Emitter:Place(p, lp)
	local x = p.x + p.sway * math.sin(p.freq * p.t + p.phase)
	local y = p.y + p.vy * p.t
	local r, g, b = lerp3(p.palette[1], p.palette[2], p.palette[3], p.ember and lp * 0.6 or lp)
	local alpha
	if p.ember then
		alpha = 1 - lp
		p.tex:SetSize(p.size, p.size)
	else
		alpha = (lp < 0.12 and lp / 0.12 or 1) * (1 - lp) ^ 1.2
		local s = p.size * (1 - 0.55 * lp)
		p.tex:SetSize(s, s * 1.6)
	end
	p.tex:SetVertexColor(r, g, b)
	p.tex:SetAlpha(alpha)
	p.tex:ClearAllPoints()
	p.tex:SetPoint("BOTTOM", self.parent, "TOPLEFT", x, y)
end

function Emitter:Update(dt)
	dt = math.min(dt or 0, 0.1)
	self.time = self.time + dt
	local burning = self.on and self.level > 0
	if burning then
		local tune = F.TUNING[self.level]
		local width = math.max(0.5, math.min(2, (self.x1 - self.x0) / 150))
		self.acc = self.acc + dt * tune.rate * width
		while self.acc >= 1 do
			self.acc = self.acc - 1
			self:Spawn(false)
		end
		self.emberAcc = self.emberAcc + dt * tune.embers
		while self.emberAcc >= 1 do
			self.emberAcc = self.emberAcc - 1
			self:Spawn(true)
		end
		local target = 0.35 + 0.1 * self.level + 0.12 * math.sin(self.time * 9)
		self.glowAlpha = math.min(target, self.glowAlpha + dt * 3)
		local c = F.PALETTES[self.level][2]
		self.glow:SetVertexColor(c[1], c[2], c[3])
	else
		self.glowAlpha = math.max(0, self.glowAlpha - dt * 2)
	end
	self.glow:SetAlpha(self.glowAlpha)
	self.shade:SetAlpha(math.min(0.55, self.glowAlpha * 1.2))

	local i = 1
	while i <= #self.live do
		local p = self.live[i]
		p.t = p.t + dt
		local lp = p.t / p.life
		if lp >= 1 then
			p.tex:Hide()
			self.pool[#self.pool + 1] = p
			table.remove(self.live, i)
		else
			self:Place(p, lp)
			i = i + 1
		end
	end

	if not burning and #self.live == 0 and self.glowAlpha <= 0 then
		self.frame:Hide()
	end
end
