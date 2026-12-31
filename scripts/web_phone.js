// What Godot lacks in the browser of a phone: the tilt sensor, and a full screen in landscape.
// Loaded by web_phone.gd.
window.webPhone = (() => {
	// Gravity in the axes of the screen, like Input.get_gravity(): m/s², x to the right, y up.
	const api = { x: 0, y: 0, z: 0, watch };
	// iOS measures the other way round, whatever the browser.
	const sign = navigator.vendor.startsWith("Apple") ? 1 : -1;
	let watching = false;

	function onMotion({ accelerationIncludingGravity: a }) {
		if (!a || a.x === null) return;
		const turn = (screen.orientation?.angle ?? window.orientation ?? 0) * Math.PI / 180;
		const cos = Math.round(Math.cos(turn)), sin = Math.round(Math.sin(turn));
		// Smoothed: unlike the gravity sensor of Android, this one also feels the shakes.
		const mix = (from, to) => from + (to * sign - from) * 0.25;
		api.x = mix(api.x, a.x * cos - a.y * sin);
		api.y = mix(api.y, a.x * sin + a.y * cos);
		api.z = mix(api.z, a.z);
	}

	function watch() {
		if (watching) return;
		watching = true;
		window.addEventListener("devicemotion", onMotion);
		if (typeof DeviceMotionEvent.requestPermission !== "function") return;
		// iOS asks the user, and only while a finger leaves the screen. Chrome has it too, but sends the events anyway.
		window.addEventListener("touchend", () => {
			DeviceMotionEvent.requestPermission().then((answer) => {
				if (answer !== "granted") return;
				window.removeEventListener("devicemotion", onMotion);
				window.addEventListener("devicemotion", onMotion);
			}).catch(() => {});
		}, { once: true, capture: true });
	}

	// Browsers want a touch for this. iPhones have no full screen: the page stays as it is.
	window.addEventListener("touchend", () => {
		const page = document.documentElement;
		const full = document.fullscreenElement ? Promise.resolve() : page.requestFullscreen?.({ navigationUI: "hide" });
		full?.then(() => screen.orientation?.lock?.("landscape")).catch(() => {});
	}, { capture: true, once: true });

	const notice = document.createElement("div");
	notice.id = "turn-phone";
	notice.textContent = "TURN YOUR PHONE";
	const style = document.createElement("style");
	style.textContent = "#turn-phone { display: none; position: fixed; inset: 0; z-index: 10; background: #000; color: #ffe020;" +
		" font: 9vw serif; align-items: center; justify-content: center; }" +
		"@media (orientation: portrait) { #turn-phone { display: flex; } }";
	document.head.append(style);
	document.body.append(notice);
	return api;
})();
