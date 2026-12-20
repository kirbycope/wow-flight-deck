// The browser half of the web demo. Fetches the addon's Lua files and the stub, runs them in wasmoon
// (Lua 5.4 compiled to WebAssembly) through web/bridge.lua, steps the stub's clock once per animation
// frame, draws the window with web/render.js, and passes clicks, hovers, Escape and chat commands
// back in. Your run is kept in localStorage, the way the client keeps FlightDeckDB between sessions.

(function () {
	"use strict";

	const WASM = "https://cdn.jsdelivr.net/npm/wasmoon@1.16.0/dist/glue.wasm";
	const SAVE_KEY = "flightdeck.FlightDeckDB";
	const ICONS = "https://wow.zamimg.com/images/wow/icons/large/";

	const $ = sel => document.querySelector(sel);
	const stage = $("#stage");
	const holder = $("#holder");
	const chatLog = $("#chat-log");
	const chatInput = $("#chat-input");
	const status = $("#status");

	const files = {};
	let factory, lua, B;
	let scenario = "";
	let active = true;
	let dirty = true;
	let last = performance.now();
	let lastSave = 0;
	let size = { width: 848, height: 528 };
	let failed = false;

	function texture(path) {
		const parts = path.split("\\");
		const name = parts[parts.length - 1];
		if (/^Interface\\AddOns\\/i.test(path)) return { src: "media/" + name + ".png", mask: true };
		if (/^Interface\\Icons\\/i.test(path)) return { src: ICONS + name.toLowerCase() + ".jpg", mask: false };
		return null;
	}

	const renderer = FlightDeckRender.create(stage, {
		pad: 24,
		texture,
		onClick(id, ev) { input(() => B.click(id, ev.shiftKey)); },
		onEnter(id) { input(() => B.enter(id)); },
		onLeave(id) { input(() => B.leave(id)); },
		onCursor(x, y) { input(() => B.cursor(x, y)); },
		onPress(id) { input(() => B.press(id)); },
		onDragStart(id) { input(() => B.dragStart(id)); },
		onRelease(id) { input(() => B.release(id)); },
	});

	function fail(err) {
		failed = true;
		console.error(err);
		status.textContent = "Something went wrong running the addon: " + (err && err.message || err);
		status.hidden = false;
	}

	function input(fn) {
		if (!B || failed) return;
		try {
			fn();
		} catch (err) {
			fail(err);
			return;
		}
		dirty = true;
		active = true;
		// Until the next frame has stepped the clock, the last frame tree is out of date.
		if (window.flightDeck) window.flightDeck.busy = true;
		save();
	}

	function save(force) {
		if (scenario || !B) return;
		const now = performance.now();
		if (!force && now - lastSave < 500) return;
		lastSave = now;
		try {
			localStorage.setItem(SAVE_KEY, B.save());
		} catch (err) {
			console.warn("could not save the run", err);
		}
	}

	function chat(line) {
		const div = document.createElement("div");
		FlightDeckRender.richText(line, div);
		chatLog.appendChild(div);
		while (chatLog.childNodes.length > 60) chatLog.firstChild.remove();
		chatLog.scrollTop = chatLog.scrollHeight;
	}

	async function fetchText(path) {
		const res = await fetch("lua/" + path);
		if (!res.ok) throw new Error(`could not fetch ${path} (${res.status})`);
		return res.text();
	}

	async function load() {
		const toc = await fetchText("FlightDeck/FlightDeck.toc");
		files["FlightDeck/FlightDeck.toc"] = toc;
		const list = ["tests/wow_stub.lua", "web/frames.lua", "web/scenarios.lua", "web/bridge.lua"];
		for (const line of toc.split(/\r?\n/)) {
			if (/\.lua$/.test(line.trim())) list.push("FlightDeck/" + line.trim());
		}
		await Promise.all(list.map(async p => { files[p] = await fetchText(p); }));
		factory = new wasmoon.LuaFactory(WASM);
	}

	async function boot(name) {
		scenario = name || "";
		if (lua) lua.global.close();
		lua = await factory.createEngine();
		lua.global.set("read", path => {
			if (!(path in files)) throw new Error("no such file: " + path);
			return files[path];
		});
		B = await lua.doString('return assert(load(read("web/bridge.lua"), "@web/bridge.lua"))(read)');
		const saved = scenario ? "" : (localStorage.getItem(SAVE_KEY) || "");
		B.start(saved, scenario, 1 + Math.floor(Math.random() * 2147483000));
		chatLog.textContent = "";
		$("#scenario-note").hidden = !scenario;
		$("#scenario").value = scenario;
		failed = false;
		status.hidden = true;
		dirty = true;
		active = true;
	}

	function fit() {
		// As large as fits the width and, where the screen allows, the height below the toolbar.
		const availW = Math.max(320, holder.parentElement.clientWidth);
		const top = holder.getBoundingClientRect().top + window.scrollY;
		const availH = window.innerHeight - top - 12;
		let scale = Math.min(1.5, availW / size.width);
		if (availH > 360) scale = Math.min(scale, availH / size.height);
		stage.style.transform = `scale(${scale})`;
		holder.style.height = size.height * scale + "px";
		holder.style.width = size.width * scale + "px";
	}

	function frame(now) {
		const dt = Math.min(0.1, (now - last) / 1000);
		last = now;
		if (B && !failed && (active || dirty)) {
			try {
				active = B.step(dt);
				const data = JSON.parse(B.frame());
				window.flightDeck = { data, busy: active };
				for (const line of data.chat || []) chat(line);
				const shown = data.rootVisible !== false && data.regions.length > 0;
				$("#closed").hidden = shown;
				$("#flight").textContent = data.flying ? "Land" : "Take a flight";
				if (shown) {
					const out = renderer.draw(data);
					if (out.width !== size.width || out.height !== size.height) {
						size = { width: out.width, height: out.height };
						stage.style.width = size.width + "px";
						stage.style.height = size.height + "px";
						fit();
					}
				} else {
					renderer.draw({ regions: [], rootVisible: false });
				}
				dirty = false;
				if (active) save();
			} catch (err) {
				fail(err);
			}
		}
		requestAnimationFrame(frame);
	}

	// Controls ---------------------------------------------------------------------------------------

	function command(line) {
		input(() => B.chat(line));
	}

	$("#flight").addEventListener("click", () => input(() => {
		if ($("#flight").textContent === "Land") B.land(); else B.takeoff();
	}));
	$("#toggle").addEventListener("click", () => command("/flightdeck"));
	$("#open").addEventListener("click", () => command("/flightdeck"));
	$("#new-run").addEventListener("click", () => command("/flightdeck new"));
	$("#speed").addEventListener("change", ev => command("/flightdeck speed " + ev.target.value));
	$("#scenario").addEventListener("change", ev => boot(ev.target.value).catch(fail));
	$("#back").addEventListener("click", () => boot("").catch(fail));
	$("#chat-form").addEventListener("submit", ev => {
		ev.preventDefault();
		const line = chatInput.value.trim();
		if (!line) return;
		chatInput.value = "";
		chat("|cff999999> " + line.replace(/\|/g, "||") + "|r");
		command(line);
	});
	document.addEventListener("keydown", ev => {
		if (ev.key === "Escape" && document.activeElement !== chatInput) input(() => B.escape());
		if (ev.key === "Enter" && document.activeElement !== chatInput) {
			ev.preventDefault();
			chatInput.focus();
		}
	});
	window.addEventListener("resize", fit);
	window.addEventListener("pagehide", () => save(true));

	(async () => {
		try {
			await load();
			await document.fonts.ready;
			stage.style.width = size.width + "px";
			stage.style.height = size.height + "px";
			fit();
			await boot("");
			for (const { name, title } of JSON.parse(B.scenarios())) {
				const opt = document.createElement("option");
				opt.value = name;
				opt.textContent = title;
				$("#scenario").appendChild(opt);
			}
			$("#loading").hidden = true;
			requestAnimationFrame(frame);
		} catch (err) {
			$("#loading").hidden = true;
			fail(err);
		}
	})();
})();
