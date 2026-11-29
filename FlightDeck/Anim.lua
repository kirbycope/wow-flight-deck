-- A small tween engine. One hidden driver frame runs an OnUpdate only while something is moving, and
-- hides itself again the moment the last tween finishes, so an idle deck costs nothing per frame.
-- Sequences are built from delays on the same clock (A.After), never from C_Timer, so they all
-- speed up or slow down together with A.speed.

local _, ns = ...

local A = {}
ns.Anim = A

-- Multiplies every duration and delay: 1 normal, 0.5 fast, 0 instant. Core sets it from settings.
A.speed = 1

local active = {}
local driver = CreateFrame("Frame")
driver:Hide()

A.ease = {
	linear = function(p) return p end,
	out = function(p) local q = 1 - p return 1 - q * q * q end,
	["in"] = function(p) return p * p * p end,
	inout = function(p)
		if p < 0.5 then return 4 * p * p * p end
		local q = -2 * p + 2
		return 1 - q * q * q / 2
	end,
	-- Overshoots a little and settles: cards landing, banners popping.
	back = function(p)
		local c1 = 1.70158
		local q = p - 1
		return 1 + (c1 + 1) * q * q * q + c1 * q * q
	end,
}

driver:SetScript("OnUpdate", function(self, elapsed)
	local i = 1
	while i <= #active do
		local tw = active[i]
		local finished = false
		if tw.cancelled then
			table.remove(active, i)
		else
			if tw.delay > 0 then
				tw.delay = tw.delay - elapsed
			else
				if not tw.started then
					tw.started = true
					if tw.onStart then tw.onStart() end
				end
				tw.t = tw.t + elapsed
				local p = tw.dur > 0 and math.min(1, tw.t / tw.dur) or 1
				if tw.step and not tw.cancelled then tw.step(tw.ease(p), p) end
				finished = p >= 1
			end
			if finished then
				table.remove(active, i)
				if tw.onDone and not tw.cancelled then tw.onDone() end
			else
				i = i + 1
			end
		end
	end
	if #active == 0 then self:Hide() end
end)

-- step(easedProgress, rawProgress) runs every frame for dur seconds after opts.delay.
-- opts: delay, ease (a key of A.ease), onStart, onDone.
function A.Tween(dur, step, opts)
	opts = opts or {}
	local tw = {
		dur = (dur or 0) * A.speed,
		delay = (opts.delay or 0) * A.speed,
		t = 0,
		step = step,
		ease = A.ease[opts.ease or "out"] or A.ease.out,
		onStart = opts.onStart,
		onDone = opts.onDone,
	}
	active[#active + 1] = tw
	driver:Show()
	return tw
end

function A.After(delay, fn)
	return A.Tween(0, nil, { delay = delay, onDone = fn })
end

function A.Cancel(tw)
	if tw then tw.cancelled = true end
end

function A.CancelAll()
	for _, tw in ipairs(active) do tw.cancelled = true end
end

function A.IsRunning()
	return #active > 0
end

function A.Lerp(a, b, p)
	return a + (b - a) * p
end

-- Fades any region's alpha.
function A.Fade(region, from, to, dur, opts)
	region:SetAlpha(from)
	return A.Tween(dur, function(p) region:SetAlpha(A.Lerp(from, to, p)) end, opts)
end
