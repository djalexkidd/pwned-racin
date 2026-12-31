// Browser side of the force feedback wheel, through WebHID (Chrome, Edge and other Chromium browsers).
// Same protocol and same force mixing as addons/racing_wheel: racing_wheel.c and device_windows.h explain them.
// Loaded by web_wheel.gd.
window.racingWheel = (() => {
	const VENDOR = 0x046d;
	const PRODUCTS = [0xc24f, 0xc266, 0xc29b, 0xc299, 0xc29a]; // G29 (PS3 mode), G923 PS, G27, G25, Driving Force GT
	const TRAVEL = 900;
	const PERIOD_MS = 4;
	const FORCE_SMOOTHING = 0.006, VIBRATION_SMOOTHING = 0.015, SPEED_SMOOTHING = 0.012;
	const MAX_DAMPING_FORCE = 0.35;
	const FORCE_TIMEOUT = 0.5, VIBRATION_TIMEOUT = 0.15;
	const MAX_FREQUENCY = 100;
	const HATS = [[0, -1], [1, -1], [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1]];

	const hid = navigator.hid;
	const now = () => performance.now() / 1000;
	const clamp = (value, limit) => Math.max(-limit, Math.min(limit, value || 0));
	const usable = (d) => d.vendorId === VENDOR && PRODUCTS.includes(d.productId) &&
		d.collections.some((c) => c.usagePage === 1 && (c.usage === 4 || c.usage === 5));

	let device = null, opening = false, timer = 0, writing = false;
	let fields = [];
	let leds = 0, sentLeds = -1, level = 0;
	let force = 0, speed = 0, lastTurns = null, last = 0;
	const channels = [0, 1, 2, 3].map(() => ({ frequency: 0, wanted: 0, amplitude: 0, phase: 0 }));
	let target = 0, damping = 0, forceUpdated = -1, effectsUpdated = -1;

	const api = {
		// Read by the game. Axes are numbered like Linux evdev; buttons are a bit mask.
		connected: false, hasReport: false, product: 0, travel: TRAVEL,
		axis0: 0, axis1: 0, axis2: 0, axis5: 0, hatX: 0, hatY: 0, buttons: 0,

		// Asks the user for the wheel. Only works shortly after a key press or a click.
		request() {
			hid.requestDevice({ filters: PRODUCTS.map((productId) => ({ vendorId: VENDOR, productId })) })
				.then((devices) => openFirst(devices, true)).catch((error) => console.warn("Wheel:", error.message))
				.finally(() => document.querySelector("canvas").focus()); // The list of wheels took it.
		},
		setForce(value) {
			target = clamp(value, 1);
			forceUpdated = now();
		},
		setVibration(channel, frequency, amplitude) {
			channels[channel].frequency = Math.min(Math.abs(frequency), MAX_FREQUENCY);
			channels[channel].wanted = Math.abs(clamp(amplitude, 1));
			effectsUpdated = now();
		},
		setDamping(amount) {
			damping = Math.abs(clamp(amount, 1));
			effectsUpdated = now();
		},
		release() {
			target = damping = 0;
			for (const c of channels) c.wanted = 0;
		},
		setLeds(count) {
			leds = count;
		},
		close,
	};

	// Where each value stands in the reports, from the descriptor of the wheel.
	function readLayout(d) {
		const found = [];
		for (const report of d.collections.flatMap((c) => c.inputReports)) {
			let bit = 0;
			for (const item of report.items) {
				for (let i = 0; i < item.reportCount; i++, bit += item.reportSize) {
					const usage = item.isRange ? item.usageMinimum + i : item.usages?.[Math.min(i, item.usages.length - 1)];
					if (item.isConstant || usage === undefined) continue;
					found.push({ id: report.reportId, page: usage >>> 16, usage: usage & 0xffff, bit, size: item.reportSize,
						min: item.logicalMinimum, max: item.logicalMaximum });
				}
			}
		}
		return found;
	}

	function onReport({ reportId, data }) {
		let buttons = 0;
		for (const f of fields) {
			if (f.id !== reportId || f.bit + f.size > data.byteLength * 8) continue;
			let value = 0;
			for (let i = 0; i < f.size; i++) {
				const at = f.bit + i;
				value += (data.getUint8(at >> 3) >> (at & 7) & 1) * 2 ** i;
			}
			if (f.page === 9 && f.usage >= 1 && f.usage <= 25) {
				buttons |= value << (f.usage - 1);
			} else if (f.page === 1 && f.usage === 0x39) {
				[api.hatX, api.hatY] = HATS[value - f.min] || [0, 0];
			} else if (f.page === 1 && f.usage >= 0x30 && f.usage <= 0x35) {
				api["axis" + (f.usage - 0x30)] = (value - f.min) / (f.max - f.min);
			}
		}
		api.buttons = buttons;
		api.hasReport = true;
	}

	const send = (d, ...bytes) => {
		const command = new Uint8Array(7);
		command.set(bytes);
		return d.sendReport(0, command);
	};

	// Skips the turn while the previous command is still on its way.
	function sendNext(...bytes) {
		if (writing) return false;
		writing = true;
		send(device, ...bytes).catch(() => {}).finally(() => { writing = false; });
		return true;
	}

	function step() {
		const time = now();
		const dt = Math.max(0.0005, Math.min(0.05, time - last));
		last = time;
		const effects = time - effectsUpdated < VIBRATION_TIMEOUT;
		const wantedForce = time - forceUpdated < FORCE_TIMEOUT ? target : 0;
		if (api.hasReport) {
			const turns = api.axis0 * TRAVEL / 360;
			const raw = lastTurns === null ? 0 : (turns - lastTurns) / dt;
			speed += (raw - speed) * (1 - Math.exp(-dt / SPEED_SMOOTHING));
			lastTurns = turns;
		}
		force += (wantedForce - force) * (1 - Math.exp(-dt / FORCE_SMOOTHING));
		if (Math.abs(wantedForce - force) < 0.0002) force = wantedForce;
		let total = force - clamp(speed * (effects ? damping : 0), MAX_DAMPING_FORCE);
		for (const c of channels) {
			const wanted = effects ? c.wanted : 0;
			c.amplitude += (wanted - c.amplitude) * (1 - Math.exp(-dt / VIBRATION_SMOOTHING));
			if (wanted === 0 && c.amplitude < 0.001) {
				c.amplitude = c.phase = 0;
				continue;
			}
			c.phase = (c.phase + c.frequency * dt) % 1;
			total += c.amplitude * Math.sin(c.phase * 2 * Math.PI);
		}
		// As in the C extension, a level below 0x80 pushes the wheel right.
		const wantedLevel = 0x80 + Math.floor(Math.trunc(-clamp(total, 1) * 32767) / 256);
		if (wantedLevel !== level) {
			if (wantedLevel === 0x80 ? sendNext(0x13) : sendNext(0x11, 0x08, wantedLevel, 0x80)) level = wantedLevel;
		} else if (leds !== sentLeds && sendNext(0xf8, 0x12, (1 << leds) - 1)) {
			sentLeds = leds;
		}
	}

	async function openFirst(devices, asked = false) {
		const wheel = devices.find(usable);
		if (!wheel || device || opening) return;
		opening = true;
		try {
			if (!wheel.opened) await wheel.open();
			fields = readLayout(wheel);
			wheel.oninputreport = onReport;
			// 900 degrees, no automatic centring, no force left by another program.
			await send(wheel, 0xf8, 0x81, 0x84, 0x03);
			await send(wheel, 0xf5);
			await send(wheel, 0x13);
			device = wheel;
			level = 0x80;
			sentLeds = -1;
			force = speed = 0;
			lastTurns = null;
			last = now();
			api.product = wheel.vendorId * 65536 + wheel.productId;
			api.connected = true;
			timer = setInterval(step, PERIOD_MS);
		} catch (error) {
			console.warn("Wheel:", error.message);
			wheel.close().catch(() => {});
			if (asked) alert("The wheel could not be opened: " + error.message);
		}
		opening = false;
	}

	function forget() {
		clearInterval(timer);
		device = null;
		api.connected = api.hasReport = false;
		api.release();
	}

	function close() {
		if (!device) return;
		const wheel = device;
		forget();
		send(wheel, 0x13).then(() => send(wheel, 0xf8, 0x12, 0)).then(() => wheel.close()).catch(() => {});
	}

	hid.addEventListener("disconnect", (event) => {
		if (event.device === device) forget();
	});
	// A wheel allowed on an earlier visit comes back by itself.
	const reconnect = () => hid.getDevices().then((devices) => openFirst(devices)).catch(() => {});
	hid.addEventListener("connect", reconnect);
	// The browser slows the timer of a hidden page down: do not leave a force on.
	document.addEventListener("visibilitychange", () => {
		if (document.hidden && device) {
			api.release();
			force = 0;
			for (const c of channels) c.amplitude = 0;
			level = 0x80;
			send(device, 0x13).catch(() => {});
		}
	});
	window.addEventListener("pagehide", close);
	reconnect();
	return api;
})();
