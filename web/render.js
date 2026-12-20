// Draws the frame tree web/frames.lua serialises: resolves anchors the way the client does, measures
// text, sorts regions by frame level and draw layer, and keeps one DOM element per drawn piece so it
// can redraw every animation frame. Used by the web demo (web/play.js) and, once per scenario, by the
// screenshot tool (tools/screenshot.py). Blizzard's panel button, close button, tooltip border and
// fonts are approximations; everything the addon itself sets (anchors, sizes, colours, alpha, text,
// textures) is drawn as given.
//
//   const r = FlightDeckRender.create(stage, { texture: path => url, pad: 24, onClick, onEnter, onLeave });
//   r.draw(data);  // data: the parsed JSON

(function () {
	"use strict";

	const LAYERS = { BACKGROUND: 0, BORDER: 1, ARTWORK: 2, OVERLAY: 3, HIGHLIGHT: 4 };
	const GOLD = [1, 0.82, 0], WHITE = [1, 1, 1], GREY = [0.5, 0.5, 0.5];
	// Size and colour of each of Blizzard's font objects the addon uses.
	const FONTS = {
		GameFontNormal: [12, GOLD], GameFontHighlight: [12, WHITE], GameFontDisable: [12, GREY],
		GameFontNormalSmall: [10, GOLD], GameFontHighlightSmall: [10, WHITE], GameFontDisableSmall: [10, GREY],
		GameFontNormalLarge: [16, GOLD], GameFontHighlightLarge: [16, WHITE], GameFontDisableLarge: [16, GREY],
		GameFontNormalHuge: [20, GOLD], GameFontHighlightHuge: [20, WHITE],
	};
	const STYLE = `
.fd-r { position: absolute; box-sizing: border-box; pointer-events: none; }
.fd-t { font-family: var(--fd-font); line-height: 1.12; display: flex; flex-direction: column; justify-content: center; overflow-wrap: break-word; }
.fd-hit { pointer-events: auto; }
.fd-click { cursor: pointer; }
.fd-drag { touch-action: none; }
.fd-btn { transition: filter 80ms; }
.fd-btn.fd-on:hover { filter: brightness(1.25); }
.fd-btn.fd-on:active { filter: brightness(0.85); transform: translateY(1px); }
.fd-close:hover { filter: brightness(1.3); }
.fd-tip { position: absolute; pointer-events: none; font-family: var(--fd-font); line-height: 1.2; padding: 7px 9px;
	background: rgba(9, 9, 24, 0.94); border: 2px solid #b7b7b7; border-radius: 5px; box-shadow: 0 0 0 1px #000, 0 3px 10px rgba(0,0,0,0.5);
	max-width: 260px; text-shadow: 1px 1px 0 #000; font-size: 12px; z-index: 100000; }
.fd-tip .fd-l { display: flex; justify-content: space-between; gap: 18px; white-space: nowrap; }
.fd-tip .fd-w { white-space: normal; }
.fd-tip .fd-h { font-size: 14px; }
`;

	function rgba(c, mul) {
		if (!c) return "transparent";
		mul = mul === undefined ? 1 : mul;
		const a = c[3] === undefined ? 1 : c[3];
		return `rgba(${Math.round(c[0] * 255 * mul)},${Math.round(c[1] * 255 * mul)},${Math.round(c[2] * 255 * mul)},${a})`;
	}

	// WoW's escapes: |cAARRGGBB colours text until |r, |n is a line break, || a pipe.
	function richText(s, el) {
		el.textContent = "";
		const re = /\|c([0-9a-fA-F]{8})|\|r|\|n|\|\||\n|[^|\n]+|\|/g;
		let target = el, m;
		s = String(s);
		while ((m = re.exec(s))) {
			const tok = m[0];
			if (m[1]) {
				const span = document.createElement("span");
				span.style.color = "#" + m[1].slice(2);
				el.appendChild(span);
				target = span;
			} else if (tok === "|r") {
				target = el;
			} else if (tok === "|n" || tok === "\n") {
				target.appendChild(document.createElement("br"));
			} else if (tok === "||") {
				target.appendChild(document.createTextNode("|"));
			} else {
				target.appendChild(document.createTextNode(tok));
			}
		}
	}

	function anchorXY(rect, p) {
		const x = p.includes("LEFT") ? rect.l : p.includes("RIGHT") ? rect.r : (rect.l + rect.r) / 2;
		const y = p.startsWith("TOP") ? rect.t : p.startsWith("BOTTOM") ? rect.b : (rect.t + rect.b) / 2;
		return [x, y];
	}

	function create(stage, opts) {
		opts = opts || {};
		const pad = opts.pad === undefined ? 24 : opts.pad;
		const texture = opts.texture || (() => null);
		const warnings = new Set();

		if (!document.getElementById("fd-style")) {
			const st = document.createElement("style");
			st.id = "fd-style";
			st.textContent = STYLE;
			document.head.appendChild(st);
		}
		stage.style.position = "relative";
		const measure = document.createElement("div");
		measure.style.cssText = "position:absolute;left:-10000px;top:0;visibility:hidden;";
		document.body.appendChild(measure);
		const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
		svg.setAttribute("width", "0");
		svg.setAttribute("height", "0");
		svg.style.position = "absolute";
		const defs = document.createElementNS("http://www.w3.org/2000/svg", "defs");
		svg.appendChild(defs);
		document.body.appendChild(svg);

		const measured = new Map();
		const elements = new Map(); // key -> { el, sig }
		const filters = new Map();
		let tipEl = null;

		function fontOf(r) {
			const base = FONTS[r.template];
			if (!base) warnings.add(`unknown font template ${r.template}`);
			const b = base || FONTS.GameFontNormal;
			return {
				size: r.fontSize || b[0],
				color: r.textColor || b[1],
				outline: !!(r.fontFlags && String(r.fontFlags).includes("OUTLINE")),
				shadow: r.shadow !== false,
			};
		}

		function textStyle(f, s) {
			const shadows = [];
			if (f.outline) {
				const o = Math.max(1, s);
				for (const [dx, dy] of [[-1, 0], [1, 0], [0, -1], [0, 1], [-1, -1], [1, 1], [-1, 1], [1, -1]]) {
					shadows.push(`${dx * o}px ${dy * o}px 0 #000`);
				}
			}
			if (f.shadow) shadows.push(`${s}px ${s}px 0 rgba(0,0,0,0.9)`);
			return `font-size:${f.size * s}px;color:${rgba(f.color)};text-shadow:${shadows.join(",") || "none"};`;
		}

		function measureText(text, f, s, width) {
			if (text === undefined || text === null || text === "") return { w: 0, h: 0 };
			const key = `${text}\u0001${f.size * s}\u0001${f.outline}\u0001${width}`;
			const hit = measured.get(key);
			if (hit) return hit;
			const span = document.createElement("span");
			span.className = "fd-t";
			span.style.cssText = textStyle(f, s) + "display:inline-block;font-family:var(--fd-font);line-height:1.12;" +
				(width !== null ? `width:${width}px;white-space:pre-wrap;` : "white-space:pre;");
			richText(text, span);
			measure.appendChild(span);
			const rect = span.getBoundingClientRect();
			span.remove();
			const out = { w: Math.ceil(rect.width), h: Math.ceil(rect.height) };
			measured.set(key, out);
			return out;
		}

		function tintFilter(c) {
			const key = c.join(",");
			if (filters.has(key)) return filters.get(key);
			const id = "fd-tint" + filters.size;
			const a = c[3] === undefined ? 1 : c[3];
			const f = document.createElementNS("http://www.w3.org/2000/svg", "filter");
			f.setAttribute("id", id);
			f.setAttribute("color-interpolation-filters", "sRGB");
			f.innerHTML = `<feColorMatrix type="matrix" values="${c[0]} 0 0 0 0  0 ${c[1]} 0 0 0  0 0 ${c[2]} 0 0  0 0 0 ${a} 0"/>`;
			defs.appendChild(f);
			filters.set(key, id);
			return id;
		}

		function draw(data) {
			const byId = new Map(data.regions.map(r => [r.id, r]));
			const root = byId.get(data.root);
			const used = new Set();
			let z = 0;

			const parentOf = r => (r.parent !== undefined && r.parent !== null ? byId.get(r.parent) : undefined);
			const scales = new Map();
			const effScale = r => {
				if (!r) return 1;
				if (scales.has(r.id)) return scales.get(r.id);
				const s = (r.frame ? (r.scale || 1) : 1) * (r === root ? 1 : effScale(parentOf(r)));
				scales.set(r.id, s);
				return s;
			};
			const effAlpha = r => {
				let a = 1;
				for (let w = r; w; w = w === root ? undefined : parentOf(w)) a *= (w.alpha === undefined ? 1 : w.alpha);
				return a;
			};
			const levelOf = r => r.frame ? (r.level || 0) : ((parentOf(r) || {}).level || 0);

			const rects = new Map();
			const resolving = new Set();
			function resolve(r) {
				if (rects.has(r.id)) return rects.get(r.id);
				if (r === root) {
					const rect = { l: pad, t: pad, r: pad + (r.w || 0), b: pad + (r.h || 0) };
					rects.set(r.id, rect);
					return rect;
				}
				if (resolving.has(r.id)) {
					warnings.add(`anchor loop at region ${r.id}`);
					return null;
				}
				resolving.add(r.id);
				const s = effScale(r);
				const xs = {}, ys = {};
				for (const p of r.points || []) {
					const rel = p.rel !== undefined && p.rel !== null ? byId.get(p.rel) : undefined;
					if (!rel) {
						warnings.add(`a region is anchored outside the window`);
						continue;
					}
					const rr = resolve(rel);
					if (!rr) continue;
					const [ax, ay] = anchorXY(rr, p.relPoint);
					const X = ax + p.x * s, Y = ay - p.y * s;
					xs[p.point.includes("LEFT") ? "L" : p.point.includes("RIGHT") ? "R" : "C"] = X;
					ys[p.point.startsWith("TOP") ? "T" : p.point.startsWith("BOTTOM") ? "B" : "M"] = Y;
				}
				resolving.delete(r.id);
				if (!Object.keys(xs).length) {
					rects.set(r.id, null);
					return null;
				}
				let W = r.w !== undefined && r.w !== null ? r.w * s : null;
				let H = r.h !== undefined && r.h !== null ? r.h * s : null;
				if (xs.L !== undefined && xs.R !== undefined) W = xs.R - xs.L;
				if (ys.T !== undefined && ys.B !== undefined) H = ys.B - ys.T;
				if (r.kind === "FontString") {
					const m = measureText(r.text, fontOf(r), s, W);
					if (W === null) W = m.w;
					if (H === null) H = m.h;
				}
				if (W === null) W = 0;
				if (H === null) H = 0;
				const l = xs.L !== undefined ? xs.L : xs.R !== undefined ? xs.R - W : xs.C - W / 2;
				const t = ys.T !== undefined ? ys.T : ys.B !== undefined ? ys.B - H : ys.M - H / 2;
				const rect = { l, t, r: l + W, b: t + H };
				rects.set(r.id, rect);
				return rect;
			}

			// One element per key; its attributes are rewritten only when its signature changes.
			function element(key, sig, build) {
				used.add(key);
				let e = elements.get(key);
				if (!e) {
					const el = document.createElement("div");
					el.className = "fd-r";
					stage.appendChild(el);
					e = { el, sig: null };
					elements.set(key, e);
				}
				if (e.sig !== sig) {
					build(e.el);
					e.sig = sig;
				}
				e.el.style.zIndex = String(++z);
				return e.el;
			}

			function geom(rect, alpha, extra) {
				return `left:${rect.l}px;top:${rect.t}px;width:${Math.max(0, rect.r - rect.l)}px;height:${Math.max(0, rect.b - rect.t)}px;` +
					(alpha < 1 ? `opacity:${alpha};` : "") + (extra || "");
			}

			// SetRotation turns a texture or a line of text about its centre; WoW counts anticlockwise.
			// Textures turn about their centre. FontStrings turn about their top-left corner, as they
			// do in the client.
			function spin(r) {
				if (!r.rotation) return "";
				const origin = r.kind === "FontString" ? "transform-origin:0 0;" : "";
				return `${origin}transform:rotate(${-r.rotation}rad);`;
			}

			function hookInput(el, r) {
				el.dataset.id = r.id;
				el.classList.toggle("fd-hit", !!(r.click || r.hover));
				el.classList.toggle("fd-click", !!r.click && r.enabled !== false);
				el.classList.toggle("fd-drag", !!r.drag);
			}

			function drawBackdrop(r, rect, s, alpha) {
				const bd = r.backdrop;
				const ins = bd.insets || {};
				const inner = {
					l: rect.l + (ins.left || 0) * s, t: rect.t + (ins.top || 0) * s,
					r: rect.r - (ins.right || 0) * s, b: rect.b - (ins.bottom || 0) * s,
				};
				if (bd.bgFile) {
					const css = geom(inner, alpha, `background:${rgba(r.bdColor || [1, 1, 1, 1])};`);
					element(r.id + ":bg", css, el => { el.style.cssText = css; });
				}
				if (!bd.edgeFile) return;
				const e = (bd.edgeSize || 1) * s;
				const border = r.bdBorder || [1, 1, 1, 1];
				let extra;
				if (/WHITE8X8$/i.test(bd.edgeFile)) {
					extra = `border:${e}px solid ${rgba(border)};`;
				} else {
					// UI-Tooltip-Border: a light bevelled rim with rounded corners, tinted by the border colour.
					const w = Math.max(1.5, e * 0.2);
					extra = `border:${w}px solid ${rgba(border, 0.9)};border-radius:${e * 0.42}px;` +
						`box-shadow:0 0 0 ${s}px rgba(0,0,0,0.55),inset 0 0 0 ${s}px rgba(0,0,0,0.45),inset 0 ${s}px 0 ${s}px rgba(255,255,255,0.12);`;
				}
				const css = geom(rect, alpha, extra);
				element(r.id + ":edge", css, el => { el.style.cssText = css; });
			}

			function drawText(key, r, rect, s, alpha, f) {
				f = f || fontOf(r);
				const j = r.justifyH || "CENTER";
				const align = j === "LEFT" ? "left" : j === "RIGHT" ? "right" : "center";
				const wrap = rect.r - rect.l > 0 ? "pre-wrap" : "pre";
				const css = geom(rect, alpha, textStyle(f, s) + `text-align:${align};white-space:${wrap};` + spin(r));
				const sig = css + "\u0001" + r.text;
				element(key, sig, el => {
					el.className = "fd-r fd-t";
					el.style.cssText = css;
					const inner = document.createElement("div");
					richText(r.text, inner);
					el.textContent = "";
					el.appendChild(inner);
				});
			}

			function drawTexture(r, rect, alpha) {
				let extra = (r.blend === "ADD" ? "mix-blend-mode:plus-lighter;" : "") + spin(r);
				let img = null;
				if (r.color) {
					const c = r.vertex ? r.color.map((v, i) => v * (r.vertex[i] === undefined ? 1 : r.vertex[i])) : r.color;
					extra += `background:${rgba(c)};`;
				} else if (r.texture && /WHITE8X8$/i.test(r.texture)) {
					extra += `background:${rgba(r.vertex || [1, 1, 1, 1])};`;
				} else if (r.texture) {
					const url = texture(r.texture);
					if (!url) {
						warnings.add(`no image for ${r.texture}`);
						extra += "background:repeating-linear-gradient(45deg,#f0f 0 4px,#606 4px 8px);";
					} else if (url.mask) {
						// The addon's own textures are white shapes, so the vertex colour fills them exactly.
						extra += `background:${rgba(r.vertex || [1, 1, 1, 1])};-webkit-mask:url("${url.src}") center/100% 100% no-repeat;mask:url("${url.src}") center/100% 100% no-repeat;`;
					} else {
						img = url.src;
						if (r.vertex) extra += `filter:url(#${tintFilter(r.vertex)});`;
					}
				} else {
					return;
				}
				const css = geom(rect, alpha, extra);
				element(r.id + ":tex", css + "\u0001" + img, el => {
					el.style.cssText = css;
					el.textContent = "";
					if (img) {
						const i = document.createElement("img");
						i.src = img;
						i.draggable = false;
						i.style.cssText = "width:100%;height:100%;display:block;";
						el.appendChild(i);
					}
				});
			}

			function drawPanelButton(r, rect, s, alpha) {
				const on = r.enabled !== false;
				const css = geom(rect, alpha,
					`border-radius:${3 * s}px;border:${s}px solid ${on ? "#1e0200" : "#111"};` +
					`background:${on ? "linear-gradient(#b82914 0%, #8a1608 45%, #5a0b03 100%)" : "linear-gradient(#5a5a5a 0%, #3c3c3c 45%, #262626 100%)"};` +
					`box-shadow:inset 0 ${s}px 0 rgba(255,220,160,${on ? 0.35 : 0.15}),inset 0 -${s}px 0 rgba(0,0,0,0.5),0 0 0 ${s}px rgba(212,160,60,${on ? 0.55 : 0.25});`);
				const el = element(r.id + ":btn", css + on, e => {
					e.style.cssText = css;
					e.className = "fd-r fd-btn" + (on ? " fd-on" : "");
				});
				hookInput(el, r);
				if (r.text !== undefined && r.text !== null && r.text !== "") {
					const f = { size: 12, color: on ? GOLD : GREY, outline: false, shadow: true };
					drawText(r.id + ":label", { text: r.text, justifyH: "CENTER" }, { l: rect.l, t: rect.t, r: rect.r, b: rect.b - s }, s, alpha, f);
				}
			}

			function drawCloseButton(r, rect, s, alpha) {
				const c = { l: rect.l + 7 * s, t: rect.t + 7 * s, r: rect.r - 7 * s, b: rect.b - 7 * s };
				const css = geom(c, alpha, `border-radius:${3 * s}px;background:linear-gradient(#a8200f,#5d0a03);` +
					`border:${1.5 * s}px solid #c9a24a;color:#f3d35a;font:bold ${13 * s}px sans-serif;display:flex;align-items:center;justify-content:center;`);
				const el = element(r.id + ":close", css, e => {
					e.style.cssText = css;
					e.className = "fd-r fd-close";
					e.textContent = "✕";
				});
				hookInput(el, r);
			}

			function drawHit(r, rect, alpha) {
				const css = geom(rect, 1);
				const el = element(r.id + ":hit", css, e => { e.style.cssText = css; });
				hookInput(el, r);
			}

			for (const r of data.regions) resolve(r);

			const items = [];
			if (data.rootVisible !== false) {
				for (const r of data.regions) {
					if (!r.visible) continue;
					const rect = rects.get(r.id);
					if (!rect) continue;
					const level = levelOf(r);
					if (r.frame) items.push({ key: [level, -1, 0, r.id], r, rect });
					else items.push({ key: [level, LAYERS[r.layer] ?? 2, r.sublevel || 0, r.id], r, rect });
				}
			}
			items.sort((a, b) => {
				for (let i = 0; i < 4; i++) if (a.key[i] !== b.key[i]) return a.key[i] - b.key[i];
				return 0;
			});
			// Hit areas go above everything drawn, in the same order, so the topmost frame takes the mouse.
			const hits = [];
			for (const it of items) {
				const { r, rect } = it;
				const s = effScale(r);
				const alpha = effAlpha(r);
				if (r.frame) {
					if (alpha <= 0) continue;
					if (r.backdrop) drawBackdrop(r, rect, s, alpha);
					if (r.template === "UIPanelButtonTemplate") drawPanelButton(r, rect, s, alpha);
					else if (r.template === "UIPanelCloseButton") drawCloseButton(r, rect, s, alpha);
					else if (r.click || r.hover) hits.push(it);
				} else if (alpha > 0) {
					if (r.kind === "FontString") {
						if (r.text !== undefined && r.text !== null && r.text !== "") drawText(r.id + ":text", r, rect, s, alpha);
					} else {
						drawTexture(r, rect, alpha);
					}
				}
			}
			for (const it of hits) drawHit(it.r, it.rect, 1);

			for (const [key, e] of elements) {
				if (!used.has(key)) {
					e.el.remove();
					elements.delete(key);
				}
			}

			drawTooltip(data.tooltip, rects);

			return {
				width: (root ? root.w || 0 : 0) + pad * 2,
				height: (root ? root.h || 0 : 0) + pad * 2,
				warnings: [...warnings],
			};
		}

		function drawTooltip(tip, rects) {
			if (!tip || !rects.get(tip.owner)) {
				if (tipEl) tipEl.style.display = "none";
				return;
			}
			if (!tipEl) {
				tipEl = document.createElement("div");
				tipEl.className = "fd-tip";
				stage.appendChild(tipEl);
			}
			const sig = JSON.stringify(tip);
			if (tipEl.dataset.sig !== sig) {
				tipEl.dataset.sig = sig;
				tipEl.textContent = "";
				tip.lines.forEach((line, i) => {
					const row = document.createElement("div");
					row.className = "fd-l" + (line.right === undefined && i > 0 ? " fd-w" : "") + (i === 0 ? " fd-h" : "");
					const left = document.createElement("span");
					left.style.color = rgba(line.lc || WHITE);
					richText(line.left, left);
					row.appendChild(left);
					if (line.right !== undefined) {
						const right = document.createElement("span");
						right.style.color = rgba(line.rc || WHITE);
						richText(line.right, right);
						row.appendChild(right);
					}
					tipEl.appendChild(row);
				});
			}
			tipEl.style.display = "block";
			const o = rects.get(tip.owner);
			const w = tipEl.offsetWidth, h = tipEl.offsetHeight;
			let x, y;
			switch (tip.anchor) {
				case "ANCHOR_BOTTOM": x = (o.l + o.r) / 2 - w / 2; y = o.b + 4; break;
				case "ANCHOR_TOP": x = (o.l + o.r) / 2 - w / 2; y = o.t - h - 4; break;
				case "ANCHOR_LEFT": x = o.l - w; y = o.t - h; break;
				default: x = o.r; y = o.t - h; break; // ANCHOR_RIGHT: bottom left on the owner's top right
			}
			tipEl.style.left = x + "px";
			tipEl.style.top = y + "px";
		}

		// Input: one listener on the stage, routed by the hit element's region id.
		let hovered = null;
		function idOf(target) {
			const el = target && target.closest ? target.closest(".fd-hit") : null;
			return el ? Number(el.dataset.id) : null;
		}
		stage.addEventListener("pointerover", ev => {
			const id = idOf(ev.target);
			if (id === hovered) return;
			if (hovered !== null && opts.onLeave) opts.onLeave(hovered);
			hovered = id;
			if (id !== null && opts.onEnter) opts.onEnter(id);
		});
		stage.addEventListener("pointerleave", () => {
			if (hovered !== null && opts.onLeave) opts.onLeave(hovered);
			hovered = null;
		});
		stage.addEventListener("click", ev => {
			const id = idOf(ev.target);
			if (id !== null && opts.onClick) opts.onClick(id, ev);
		});

		// Pressing, dragging and letting go, as the client reports them: a press on a frame, a drag
		// once the pointer has moved a few pixels with the button down on a frame that takes one, and
		// the release. The cursor goes in the window's own units, y up, like GetCursorPosition.
		const DRAG_THRESHOLD = 4;
		let press = null;
		function cursor(ev) {
			const box = stage.getBoundingClientRect();
			const s = stage.offsetWidth ? box.width / stage.offsetWidth : 1;
			if (opts.onCursor) opts.onCursor(ev.clientX / s, -ev.clientY / s);
		}
		stage.addEventListener("pointerdown", ev => {
			if (ev.button !== 0) return;
			const el = ev.target && ev.target.closest ? ev.target.closest(".fd-hit") : null;
			if (!el) return;
			const id = Number(el.dataset.id);
			press = { id, x: ev.clientX, y: ev.clientY, drag: el.classList.contains("fd-drag"), dragging: false };
			if (press.drag) ev.preventDefault(); // no text selection or native drag while dragging
			cursor(ev);
			if (opts.onPress) opts.onPress(id);
		});
		window.addEventListener("pointermove", ev => {
			if (!press) return;
			cursor(ev);
			if (press.drag && !press.dragging && Math.hypot(ev.clientX - press.x, ev.clientY - press.y) > DRAG_THRESHOLD) {
				press.dragging = true;
				if (opts.onDragStart) opts.onDragStart(press.id);
			}
		});
		function release(ev) {
			if (!press) return;
			const p = press;
			press = null;
			if (ev && ev.clientX !== undefined) cursor(ev);
			if (opts.onRelease) opts.onRelease(p.id);
		}
		window.addEventListener("pointerup", release);
		window.addEventListener("pointercancel", release);
		// A release in another window (Cmd-Tab or Alt-Tab mid-drag) never reaches this page.
		window.addEventListener("blur", release);
		document.addEventListener("visibilitychange", () => { if (document.hidden) release(); });

		return { draw, warnings };
	}

	window.FlightDeckRender = { create, richText };
})();
