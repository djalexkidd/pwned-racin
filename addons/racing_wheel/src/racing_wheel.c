/*
 * RacingWheel: a tiny GDExtension giving Godot access to a force feedback
 * steering wheel (Logitech G29 and friends, Microsoft SideWinder): evdev on Linux
 * (device_linux.h), raw HID reports or DirectInput on Windows (device_windows.h).
 *
 * Godot only exposes gamepad rumble, not real force feedback, hence this file.
 * It has no dependency besides the system libraries and gdextension_interface.h.
 *
 * The game only updates once per rendered frame, too coarse for vibrations and
 * for damping. A thread therefore owns the force while the wheel is open: it
 * mixes everything and updates the wheel 250 times per second.
 *
 * Exposed to GDScript as the RefCounted class `RacingWheel`:
 *   open() -> bool               find and open the wheel, disable autocenter
 *   close()                      stop all forces and release the device
 *   poll() -> bool               refresh axes and buttons, false if unplugged
 *   get_axis(abs_code) -> float  raw position normalised to 0..1
 *   get_hat(abs_code) -> int     D-pad axis, -1..1
 *   get_button(index) -> bool    button index in joystick numbering
 *   has_report() -> bool         false until the wheel sent its first report
 *   set_force(force) -> bool     constant force, -1 (left) .. 1 (right)
 *   set_vibration(channel, frequency, amplitude)
 *                                sine added to the force; Hz, amplitude 0..1
 *   set_damping(amount)          force resisting each turn per second of rotation
 *   release()                    drop the force, vibrations and damping at once
 *   set_leds(count)              light 0..5 rev LEDs
 *   get_product() -> int         USB ids, vendor << 16 | product, 0 when closed
 *   get_travel() -> float        degrees the wheel turns, lock to lock
 */
#include "gdextension_interface.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define VENDOR_LOGITECH 0x046d
#define VENDOR_MICROSOFT 0x045e
#define LED_COUNT 5
#define VIBRATION_CHANNELS 4
#define FORCE_PERIOD_NS 4000000L
/* Time constant hiding the steps between two updates from the game, in seconds. */
#define FORCE_SMOOTHING 0.006
#define VIBRATION_SMOOTHING 0.015
#define SPEED_SMOOTHING 0.012
#define MAX_DAMPING_FORCE 0.35
/* Everything fades out when the game stops updating it, e.g. if it freezes. */
#define FORCE_TIMEOUT 0.5
#define VIBRATION_TIMEOUT 0.15

/* How each wheel is driven on Windows; Linux only needs a driver with constant force. */
typedef enum { WINDOWS_NONE, WINDOWS_HID, WINDOWS_DIRECTINPUT } WindowsAccess;

typedef struct {
	unsigned short vendor, product;
	double travel; /* Degrees, lock to lock. */
	int force_ticks; /* Periods of the force thread between two forces, for slow wheels. */
	WindowsAccess windows;
} Model;

static const Model models[] = {
	{ VENDOR_LOGITECH, 0xc24f, 900.0, 1, WINDOWS_HID }, /* G29 */
	{ VENDOR_LOGITECH, 0xc260, 900.0, 1, WINDOWS_NONE }, /* G29 (PS4 mode) */
	{ VENDOR_LOGITECH, 0xc262, 900.0, 1, WINDOWS_NONE }, /* G920 */
	{ VENDOR_LOGITECH, 0xc266, 900.0, 1, WINDOWS_HID }, /* G923 (PS) */
	{ VENDOR_LOGITECH, 0xc26e, 900.0, 1, WINDOWS_NONE }, /* G923 (Xbox) */
	{ VENDOR_LOGITECH, 0xc29b, 900.0, 1, WINDOWS_HID }, /* G27 */
	{ VENDOR_LOGITECH, 0xc299, 900.0, 1, WINDOWS_HID }, /* G25 */
	{ VENDOR_LOGITECH, 0xc294, 900.0, 1, WINDOWS_NONE }, /* Driving Force */
	{ VENDOR_LOGITECH, 0xc298, 900.0, 1, WINDOWS_NONE }, /* Driving Force Pro */
	{ VENDOR_LOGITECH, 0xc29a, 900.0, 1, WINDOWS_HID }, /* Driving Force GT */
	{ VENDOR_MICROSOFT, 0x0034, 240.0, 2, WINDOWS_DIRECTINPUT }, /* SideWinder Force Feedback Wheel */
};

static const Model *find_model(unsigned long vendor, unsigned long product) {
	for (size_t i = 0; i < sizeof(models) / sizeof(models[0]); i++) {
		if (vendor == models[i].vendor && product == models[i].product) {
			return &models[i];
		}
	}
	return NULL;
}

#ifdef _WIN32
#include "device_windows.h"
#else
#include "device_linux.h"
#endif

typedef struct {
	double frequency;
	double amplitude;
} Vibration;

typedef struct {
	Device device;
	Thread thread;
	int thread_running;
	Lock lock; /* Guards the fields below, down to `effects_updated`. */
	int quit;
	double force;
	double damping;
	Vibration vibrations[VIBRATION_CHANNELS];
	double force_updated, effects_updated;
	int last_level;
	int last_leds;
} Wheel;

/* ----------------------------------------------------------------- wheel */

static void set_leds(Wheel *w, int count) {
	if (device_is_open(&w->device) && count != w->last_leds) {
		w->last_leds = count;
		device_leds(&w->device, count);
	}
}

static double clamp(double value, double limit) {
	return value != value ? 0.0 : value > limit ? limit : value < -limit ? -limit : value;
}

THREAD_FUNCTION(force_loop, userdata) {
	Wheel *w = userdata;
	double force = 0.0, speed = 0.0, last_turns = 0.0;
	double amplitudes[VIBRATION_CHANNELS] = { 0 }, phases[VIBRATION_CHANNELS] = { 0 };
	int has_turns = 0, tick = 0;
	const Model *model = w->device.model;
	/* A vibration needs a few forces per cycle. */
	const double max_frequency = 0.4e9 / ((double)FORCE_PERIOD_NS * model->force_ticks);
	double last = now();
	for (;;) {
		device_wait(&w->device);
		double time = now(), dt = time - last;
		last = time;
		dt = dt < 0.0005 ? 0.0005 : dt > 0.05 ? 0.05 : dt;

		Vibration vibrations[VIBRATION_CHANNELS];
		lock(&w->lock);
		int quit = w->quit;
		int effects = time - w->effects_updated < VIBRATION_TIMEOUT;
		double target = time - w->force_updated < FORCE_TIMEOUT ? w->force : 0.0;
		double damping = effects ? w->damping : 0.0;
		memcpy(vibrations, w->vibrations, sizeof(vibrations));
		unlock(&w->lock);
		if (quit) {
			THREAD_RETURN;
		}

		double turns;
		if (device_steering(&w->device, &turns)) {
			turns *= model->travel / 360.0;
			double raw = has_turns ? (turns - last_turns) / dt : 0.0;
			speed += (raw - speed) * (1.0 - exp(-dt / SPEED_SMOOTHING));
			last_turns = turns;
			has_turns = 1;
		}
		force += (target - force) * (1.0 - exp(-dt / FORCE_SMOOTHING));
		if (fabs(target - force) < 0.0002) {
			force = target;
		}
		double total = force - clamp(speed * damping, MAX_DAMPING_FORCE);
		for (int i = 0; i < VIBRATION_CHANNELS; i++) {
			double wanted = effects ? vibrations[i].amplitude : 0.0;
			amplitudes[i] += (wanted - amplitudes[i]) * (1.0 - exp(-dt / VIBRATION_SMOOTHING));
			if (wanted == 0.0 && amplitudes[i] < 0.001) {
				amplitudes[i] = phases[i] = 0.0;
				continue;
			}
			phases[i] = fmod(phases[i] + fmin(vibrations[i].frequency, max_frequency) * dt, 1.0);
			total += amplitudes[i] * sin(phases[i] * 2.0 * M_PI);
		}
		if (++tick % model->force_ticks != 0) {
			continue;
		}
		int level = (int)(FORCE_SIGN * clamp(total, 1.0) * 32767.0);
		if (level != w->last_level && device_force(&w->device, level)) {
			w->last_level = level;
		}
	}
}

static void release_wheel(Wheel *w) {
	lock(&w->lock);
	w->force = w->damping = 0.0;
	memset(w->vibrations, 0, sizeof(w->vibrations));
	unlock(&w->lock);
}

static void close_wheel(Wheel *w) {
	if (!device_is_open(&w->device)) {
		return;
	}
	if (w->thread_running) {
		lock(&w->lock);
		w->quit = 1;
		unlock(&w->lock);
		thread_join(w->thread);
		w->thread_running = 0;
	}
	device_close(&w->device);
}

static int poll_wheel(Wheel *w) {
	if (!device_is_open(&w->device)) {
		return 0;
	}
	if (!device_poll(&w->device)) {
		close_wheel(w);
		return 0;
	}
	return 1;
}

static int open_wheel(Wheel *w) {
	if (device_is_open(&w->device)) {
		return 1;
	}
	if (!device_open(&w->device)) {
		return 0;
	}
	w->last_level = 0;
	w->last_leds = -1;
	set_leds(w, 0);
	release_wheel(w);
	w->quit = 0;
	if (!poll_wheel(w)) {
		return 0;
	}
	w->thread_running = thread_start(&w->thread, force_loop, w);
	if (!w->thread_running) {
		close_wheel(w);
		return 0;
	}
	return 1;
}

static int set_force(Wheel *w, double force) {
	if (!device_is_open(&w->device)) {
		return 0;
	}
	lock(&w->lock);
	w->force = clamp(force, 1.0);
	w->force_updated = now();
	unlock(&w->lock);
	return 1;
}

static void set_vibration(Wheel *w, int channel, double frequency, double amplitude) {
	if (channel < 0 || channel >= VIBRATION_CHANNELS) {
		return;
	}
	lock(&w->lock);
	w->vibrations[channel].frequency = fabs(clamp(frequency, 100.0));
	w->vibrations[channel].amplitude = fabs(clamp(amplitude, 1.0));
	w->effects_updated = now();
	unlock(&w->lock);
}

static void set_damping(Wheel *w, double amount) {
	lock(&w->lock);
	w->damping = fabs(clamp(amount, 1.0));
	w->effects_updated = now();
	unlock(&w->lock);
}

/* ---------------------------------------------------------- Godot binding */

#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default")))
#endif

typedef struct {
	void *opaque;
} Name; /* StringName and String are both one pointer wide. */

static GDExtensionClassLibraryPtr library;
static GDExtensionInterfaceClassdbConstructObject2 construct_object;
static GDExtensionInterfaceObjectSetInstance object_set_instance;
static GDExtensionInterfaceStringNameNewWithLatin1Chars string_name_new;
static GDExtensionInterfaceStringNewWithUtf8Chars string_new;
static GDExtensionInterfaceClassdbRegisterExtensionClass4 register_class;
static GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
static GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
static GDExtensionVariantFromTypeConstructorFunc variant_from_bool, variant_from_int, variant_from_float;
static GDExtensionTypeFromVariantConstructorFunc int_from_variant, float_from_variant;
static Name class_name, parent_name;

typedef enum { M_OPEN, M_CLOSE, M_POLL, M_GET_AXIS, M_GET_HAT, M_GET_BUTTON, M_HAS_REPORT, M_SET_FORCE, M_SET_LEDS, M_SET_VIBRATION, M_SET_DAMPING, M_RELEASE, M_GET_PRODUCT, M_GET_TRAVEL, M_COUNT } MethodId;

#define MAX_ARGS 3

typedef struct {
	const char *name;
	GDExtensionVariantType ret;
	int argc;
	GDExtensionVariantType args[MAX_ARGS];
} Method;

static const Method methods[M_COUNT] = {
	[M_OPEN] = { "open", GDEXTENSION_VARIANT_TYPE_BOOL, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
	[M_CLOSE] = { "close", GDEXTENSION_VARIANT_TYPE_NIL, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
	[M_POLL] = { "poll", GDEXTENSION_VARIANT_TYPE_BOOL, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
	[M_GET_AXIS] = { "get_axis", GDEXTENSION_VARIANT_TYPE_FLOAT, 1, { GDEXTENSION_VARIANT_TYPE_INT } },
	[M_GET_HAT] = { "get_hat", GDEXTENSION_VARIANT_TYPE_INT, 1, { GDEXTENSION_VARIANT_TYPE_INT } },
	[M_GET_BUTTON] = { "get_button", GDEXTENSION_VARIANT_TYPE_BOOL, 1, { GDEXTENSION_VARIANT_TYPE_INT } },
	[M_HAS_REPORT] = { "has_report", GDEXTENSION_VARIANT_TYPE_BOOL, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
	[M_SET_FORCE] = { "set_force", GDEXTENSION_VARIANT_TYPE_BOOL, 1, { GDEXTENSION_VARIANT_TYPE_FLOAT } },
	[M_SET_LEDS] = { "set_leds", GDEXTENSION_VARIANT_TYPE_NIL, 1, { GDEXTENSION_VARIANT_TYPE_INT } },
	[M_SET_VIBRATION] = { "set_vibration", GDEXTENSION_VARIANT_TYPE_NIL, 3, { GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_FLOAT, GDEXTENSION_VARIANT_TYPE_FLOAT } },
	[M_SET_DAMPING] = { "set_damping", GDEXTENSION_VARIANT_TYPE_NIL, 1, { GDEXTENSION_VARIANT_TYPE_FLOAT } },
	[M_RELEASE] = { "release", GDEXTENSION_VARIANT_TYPE_NIL, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
	[M_GET_PRODUCT] = { "get_product", GDEXTENSION_VARIANT_TYPE_INT, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
	[M_GET_TRAVEL] = { "get_travel", GDEXTENSION_VARIANT_TYPE_FLOAT, 0, { GDEXTENSION_VARIANT_TYPE_NIL } },
};

typedef union {
	GDExtensionBool b;
	int64_t i;
	double f;
} Value;

static Value dispatch(MethodId id, Wheel *w, const Value *args) {
	const Value arg = args[0];
	Value r = { .i = 0 };
	switch (id) {
		case M_OPEN: r.b = (GDExtensionBool)open_wheel(w); break;
		case M_CLOSE: close_wheel(w); break;
		case M_POLL: r.b = (GDExtensionBool)poll_wheel(w); break;
		case M_GET_AXIS: r.f = device_axis(&w->device, (int)arg.i); break;
		case M_GET_HAT: r.i = device_hat(&w->device, (int)arg.i); break;
		case M_GET_BUTTON: r.b = (GDExtensionBool)device_button(&w->device, (int)arg.i); break;
		case M_HAS_REPORT: r.b = (GDExtensionBool)w->device.has_report; break;
		case M_SET_FORCE: r.b = (GDExtensionBool)set_force(w, arg.f); break;
		case M_SET_LEDS: set_leds(w, (int)arg.i); break;
		case M_SET_VIBRATION: set_vibration(w, (int)args[0].i, args[1].f, args[2].f); break;
		case M_SET_DAMPING: set_damping(w, arg.f); break;
		case M_RELEASE: release_wheel(w); break;
		case M_GET_PRODUCT: r.i = device_is_open(&w->device) ? (int64_t)w->device.model->vendor << 16 | w->device.model->product : 0; break;
		case M_GET_TRAVEL: r.f = device_is_open(&w->device) ? w->device.model->travel : 0.0; break;
		case M_COUNT: break;
	}
	return r;
}

static void method_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	const Method *m = userdata;
	int expected = m->argc;
	if (argc != expected) {
		error->error = argc < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		error->expected = expected;
		return;
	}
	Value values[MAX_ARGS] = { { .i = 0 } };
	for (int i = 0; i < m->argc; i++) {
		if (m->args[i] == GDEXTENSION_VARIANT_TYPE_INT) {
			int_from_variant(&values[i], (GDExtensionVariantPtr)args[i]);
		} else {
			float_from_variant(&values[i], (GDExtensionVariantPtr)args[i]);
		}
	}
	Value r = dispatch((MethodId)(m - methods), instance, values);
	switch (m->ret) {
		case GDEXTENSION_VARIANT_TYPE_BOOL: variant_from_bool(ret, &r); break;
		case GDEXTENSION_VARIANT_TYPE_INT: variant_from_int(ret, &r); break;
		case GDEXTENSION_VARIANT_TYPE_FLOAT: variant_from_float(ret, &r); break;
		default: break;
	}
	error->error = GDEXTENSION_CALL_OK;
}

static void method_ptrcall(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr *args, GDExtensionTypePtr ret) {
	const Method *m = userdata;
	Value values[MAX_ARGS] = { { .i = 0 } };
	for (int i = 0; i < m->argc; i++) {
		memcpy(&values[i], args[i], sizeof(values[i])); /* int and float are both 64 bits. */
	}
	Value r = dispatch((MethodId)(m - methods), instance, values);
	if (m->ret == GDEXTENSION_VARIANT_TYPE_BOOL) {
		*(GDExtensionBool *)ret = r.b;
	} else if (m->ret != GDEXTENSION_VARIANT_TYPE_NIL) {
		memcpy(ret, &r, sizeof(r));
	}
}

static GDExtensionObjectPtr create_instance(void *userdata, GDExtensionBool notify) {
	(void)userdata;
	(void)notify;
	GDExtensionObjectPtr object = construct_object(&parent_name);
	Wheel *w = calloc(1, sizeof(Wheel));
	device_init(&w->device);
	lock_init(&w->lock);
	object_set_instance(object, &class_name, w);
	return object;
}

static void free_instance(void *userdata, GDExtensionClassInstancePtr instance) {
	(void)userdata;
	if (instance) {
		close_wheel(instance);
		lock_free(&((Wheel *)instance)->lock);
		free(instance);
	}
}

static void initialize(void *userdata, GDExtensionInitializationLevel level) {
	(void)userdata;
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	string_name_new(&class_name, "RacingWheel", 1);
	string_name_new(&parent_name, "RefCounted", 1);

	GDExtensionClassCreationInfo4 info;
	memset(&info, 0, sizeof(info));
	info.is_exposed = 1;
	info.create_instance_func = create_instance;
	info.free_instance_func = free_instance;
	register_class(library, &class_name, &parent_name, &info);

	static Name empty_name, empty_string, arg_names[MAX_ARGS];
	string_name_new(&empty_name, "", 1);
	string_name_new(&arg_names[0], "value", 1);
	string_name_new(&arg_names[1], "frequency", 1);
	string_name_new(&arg_names[2], "amplitude", 1);
	string_new(&empty_string, "");
	for (int i = 0; i < M_COUNT; i++) {
		Name method_name;
		string_name_new(&method_name, methods[i].name, 1);
		GDExtensionPropertyInfo ret = { methods[i].ret, &empty_name, &empty_name, 0, &empty_string, 6 };
		GDExtensionPropertyInfo args[MAX_ARGS];
		GDExtensionClassMethodArgumentMetadata args_meta[MAX_ARGS];
		for (int j = 0; j < MAX_ARGS; j++) {
			args[j] = (GDExtensionPropertyInfo){ methods[i].args[j], &arg_names[j], &empty_name, 0, &empty_string, 6 };
			args_meta[j] = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
		}
		GDExtensionClassMethodInfo method;
		memset(&method, 0, sizeof(method));
		method.name = &method_name;
		method.method_userdata = (void *)&methods[i];
		method.call_func = method_call;
		method.ptrcall_func = method_ptrcall;
		method.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
		method.has_return_value = methods[i].ret != GDEXTENSION_VARIANT_TYPE_NIL;
		method.return_value_info = &ret;
		method.argument_count = methods[i].argc;
		method.arguments_info = args;
		method.arguments_metadata = args_meta;
		register_method(library, &class_name, &method);
	}
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
	(void)userdata;
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
		unregister_class(library, &class_name);
	}
}

EXPORT GDExtensionBool racing_wheel_init(GDExtensionInterfaceGetProcAddress get_proc,
		GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *init) {
	library = p_library;
	construct_object = (GDExtensionInterfaceClassdbConstructObject2)get_proc("classdb_construct_object2");
	object_set_instance = (GDExtensionInterfaceObjectSetInstance)get_proc("object_set_instance");
	string_name_new = (GDExtensionInterfaceStringNameNewWithLatin1Chars)get_proc("string_name_new_with_latin1_chars");
	string_new = (GDExtensionInterfaceStringNewWithUtf8Chars)get_proc("string_new_with_utf8_chars");
	register_class = (GDExtensionInterfaceClassdbRegisterExtensionClass4)get_proc("classdb_register_extension_class4");
	unregister_class = (GDExtensionInterfaceClassdbUnregisterExtensionClass)get_proc("classdb_unregister_extension_class");
	register_method = (GDExtensionInterfaceClassdbRegisterExtensionClassMethod)get_proc("classdb_register_extension_class_method");
	GDExtensionInterfaceGetVariantFromTypeConstructor from_type =
			(GDExtensionInterfaceGetVariantFromTypeConstructor)get_proc("get_variant_from_type_constructor");
	GDExtensionInterfaceGetVariantToTypeConstructor to_type =
			(GDExtensionInterfaceGetVariantToTypeConstructor)get_proc("get_variant_to_type_constructor");
	if (!construct_object || !object_set_instance || !string_name_new || !string_new || !register_class ||
			!unregister_class || !register_method || !from_type || !to_type) {
		return 0;
	}
	variant_from_bool = from_type(GDEXTENSION_VARIANT_TYPE_BOOL);
	variant_from_int = from_type(GDEXTENSION_VARIANT_TYPE_INT);
	variant_from_float = from_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
	int_from_variant = to_type(GDEXTENSION_VARIANT_TYPE_INT);
	float_from_variant = to_type(GDEXTENSION_VARIANT_TYPE_FLOAT);

	init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	init->initialize = initialize;
	init->deinitialize = deinitialize;
	return 1;
}
