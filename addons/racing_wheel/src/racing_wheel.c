/*
 * RacingWheel: a tiny GDExtension giving Godot access to a force feedback
 * steering wheel (Logitech G29 and friends) through the Linux evdev interface.
 *
 * Godot only exposes gamepad rumble, not real force feedback, hence this file.
 * It has no dependency besides libc and gdextension_interface.h.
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
 *   set_leds(count)              light 0..5 rev LEDs
 */
#include "gdextension_interface.h"

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define VENDOR_LOGITECH 0x046d
/* Sign turning "positive force = push the wheel right" into an evdev level. */
#define FORCE_SIGN -1.0
#define LED_COUNT 5
#define BITS_PER_LONG (8 * sizeof(long))
#define TEST_BIT(bit, array) (((array)[(bit) / BITS_PER_LONG] >> ((bit) % BITS_PER_LONG)) & 1UL)
#define BIT_LONGS(max) ((max) / BITS_PER_LONG + 1)

typedef struct {
	int fd;
	int effect_id;
	int last_level;
	int has_report;
	int led_fds[LED_COUNT];
	int last_leds;
	struct input_absinfo axes[ABS_CNT];
	unsigned long keys[BIT_LONGS(KEY_MAX)];
} Wheel;

/* ---------------------------------------------------------------- device */

/* Product ids of the wheels driven by the kernel's Logitech FF drivers. */
static int is_wheel(const struct input_id *id) {
	static const unsigned short products[] = {
		0xc24f, /* G29 */
		0xc260, /* G29 (PS4 mode) */
		0xc262, /* G920 */
		0xc266, /* G923 (PS) */
		0xc26e, /* G923 (Xbox) */
		0xc29b, /* G27 */
		0xc299, /* G25 */
		0xc294, /* Driving Force */
		0xc298, /* Driving Force Pro */
		0xc29a, /* Driving Force GT */
	};
	if (id->vendor != VENDOR_LOGITECH) {
		return 0;
	}
	for (size_t i = 0; i < sizeof(products) / sizeof(products[0]); i++) {
		if (id->product == products[i]) {
			return 1;
		}
	}
	return 0;
}

/* Reads one hexadecimal file of /sys/class/input/<event>/device/id, 0 on failure. */
static unsigned short read_sysfs_id(const char *event_name, const char *field) {
	char path[320];
	snprintf(path, sizeof(path), "/sys/class/input/%s/device/id/%s", event_name, field);
	int fd = open(path, O_RDONLY | O_CLOEXEC);
	if (fd < 0) {
		return 0;
	}
	char text[16] = { 0 };
	ssize_t length = read(fd, text, sizeof(text) - 1);
	close(fd);
	return length > 0 ? (unsigned short)strtoul(text, NULL, 16) : 0;
}

/* Identifies a device without opening it. Closing an evdev node blocks for several
 * milliseconds in the kernel: trying them all froze the game on each search. */
static int is_wheel_event(const char *event_name) {
	struct input_id id = { 0 };
	id.vendor = read_sysfs_id(event_name, "vendor");
	if (id.vendor != VENDOR_LOGITECH) {
		return 0;
	}
	id.product = read_sysfs_id(event_name, "product");
	return is_wheel(&id);
}

static void open_leds(Wheel *w, const char *event_name) {
	char dir_path[300];
	snprintf(dir_path, sizeof(dir_path), "/sys/class/input/%s/device/device/leds", event_name);
	DIR *dir = opendir(dir_path);
	if (!dir) {
		return;
	}
	struct dirent *entry;
	while ((entry = readdir(dir))) {
		const char *rpm = strstr(entry->d_name, "::RPM");
		int index = rpm ? atoi(rpm + 5) - 1 : -1;
		if (index < 0 || index >= LED_COUNT || w->led_fds[index] >= 0) {
			continue;
		}
		char path[600];
		snprintf(path, sizeof(path), "%s/%s/brightness", dir_path, entry->d_name);
		w->led_fds[index] = open(path, O_WRONLY | O_CLOEXEC);
	}
	closedir(dir);
}

static void set_leds(Wheel *w, int count) {
	if (count == w->last_leds) {
		return;
	}
	w->last_leds = count;
	for (int i = 0; i < LED_COUNT; i++) {
		if (w->led_fds[i] >= 0) {
			ssize_t ignored = pwrite(w->led_fds[i], i < count ? "1" : "0", 1, 0);
			(void)ignored;
		}
	}
}

static int upload_force(Wheel *w, int level) {
	struct ff_effect effect;
	memset(&effect, 0, sizeof(effect));
	effect.type = FF_CONSTANT;
	effect.id = w->effect_id;
	effect.direction = 0x4000;
	effect.u.constant.level = (short)level;
	if (ioctl(w->fd, EVIOCSFF, &effect) < 0) {
		return 0;
	}
	w->effect_id = effect.id;
	w->last_level = level;
	return 1;
}

static void close_wheel(Wheel *w) {
	if (w->fd < 0) {
		return;
	}
	if (w->effect_id >= 0) {
		upload_force(w, 0);
		ioctl(w->fd, EVIOCRMFF, w->effect_id);
	}
	w->last_leds = -1;
	set_leds(w, 0);
	for (int i = 0; i < LED_COUNT; i++) {
		if (w->led_fds[i] >= 0) {
			close(w->led_fds[i]);
			w->led_fds[i] = -1;
		}
	}
	close(w->fd);
	w->fd = -1;
	w->effect_id = -1;
}

static int poll_wheel(Wheel *w) {
	static const int codes[] = { ABS_X, ABS_Y, ABS_Z, ABS_RZ, ABS_HAT0X, ABS_HAT0Y };
	if (w->fd < 0) {
		return 0;
	}
	int any = 0;
	for (size_t i = 0; i < sizeof(codes) / sizeof(codes[0]); i++) {
		if (ioctl(w->fd, EVIOCGABS(codes[i]), &w->axes[codes[i]]) < 0) {
			if (errno == ENODEV) {
				close_wheel(w);
				return 0;
			}
			continue;
		}
		any |= w->axes[codes[i]].value != 0;
	}
	/* Until its first report the kernel shows 0 everywhere, which would read as
	 * "wheel hard left, all pedals floored". Released pedals report their max. */
	if (any) {
		w->has_report = 1;
	}
	memset(w->keys, 0, sizeof(w->keys));
	ioctl(w->fd, EVIOCGKEY(sizeof(w->keys)), w->keys);
	return 1;
}

static int open_wheel(Wheel *w) {
	if (w->fd >= 0) {
		return 1;
	}
	DIR *dir = opendir("/dev/input");
	if (!dir) {
		return 0;
	}
	struct dirent *entry;
	while (w->fd < 0 && (entry = readdir(dir))) {
		if (strncmp(entry->d_name, "event", 5) != 0 || !is_wheel_event(entry->d_name)) {
			continue;
		}
		char path[300];
		snprintf(path, sizeof(path), "/dev/input/%s", entry->d_name);
		int fd = open(path, O_RDWR | O_CLOEXEC | O_NONBLOCK);
		if (fd < 0) {
			continue;
		}
		unsigned long ff[BIT_LONGS(FF_MAX)] = { 0 };
		if (ioctl(fd, EVIOCGBIT(EV_FF, sizeof(ff)), ff) < 0 || !TEST_BIT(FF_CONSTANT, ff)) {
			close(fd);
			continue;
		}
		w->fd = fd;
		w->effect_id = -1;
		w->has_report = 0;
		w->last_leds = -1;
		open_leds(w, entry->d_name);
	}
	closedir(dir);
	if (w->fd < 0) {
		return 0;
	}

	struct input_event event;
	memset(&event, 0, sizeof(event));
	event.type = EV_FF;
	event.code = FF_GAIN;
	event.value = 0xffff;
	ssize_t ignored = write(w->fd, &event, sizeof(event));
	event.code = FF_AUTOCENTER;
	event.value = 0;
	ignored = write(w->fd, &event, sizeof(event));
	if (upload_force(w, 0)) {
		event.code = (unsigned short)w->effect_id;
		event.value = 1;
		ignored = write(w->fd, &event, sizeof(event));
	}
	(void)ignored;
	set_leds(w, 0);
	poll_wheel(w);
	return 1;
}

static double get_axis(Wheel *w, int code) {
	if (code < 0 || code >= ABS_CNT) {
		return 0.0;
	}
	const struct input_absinfo *a = &w->axes[code];
	if (a->maximum <= a->minimum) {
		return 0.0;
	}
	return (double)(a->value - a->minimum) / (double)(a->maximum - a->minimum);
}

static int get_button(Wheel *w, int index) {
	if (index < 0 || index > 24) {
		return 0;
	}
	int code = index < 16 ? BTN_JOYSTICK + index : BTN_TRIGGER_HAPPY + index - 16;
	return (int)TEST_BIT(code, w->keys);
}

static int set_force(Wheel *w, double force) {
	if (w->fd < 0) {
		return 0;
	}
	force = force != force ? 0.0 : force > 1.0 ? 1.0 : force < -1.0 ? -1.0 : force;
	int level = (int)(FORCE_SIGN * force * 32767.0);
	if (level == w->last_level) {
		return 1;
	}
	return upload_force(w, level);
}

/* ---------------------------------------------------------- Godot binding */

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

typedef enum { M_OPEN, M_CLOSE, M_POLL, M_GET_AXIS, M_GET_HAT, M_GET_BUTTON, M_HAS_REPORT, M_SET_FORCE, M_SET_LEDS, M_COUNT } MethodId;

typedef struct {
	const char *name;
	GDExtensionVariantType ret;
	GDExtensionVariantType arg; /* NIL when the method takes no argument. */
} Method;

static const Method methods[M_COUNT] = {
	[M_OPEN] = { "open", GDEXTENSION_VARIANT_TYPE_BOOL, GDEXTENSION_VARIANT_TYPE_NIL },
	[M_CLOSE] = { "close", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_NIL },
	[M_POLL] = { "poll", GDEXTENSION_VARIANT_TYPE_BOOL, GDEXTENSION_VARIANT_TYPE_NIL },
	[M_GET_AXIS] = { "get_axis", GDEXTENSION_VARIANT_TYPE_FLOAT, GDEXTENSION_VARIANT_TYPE_INT },
	[M_GET_HAT] = { "get_hat", GDEXTENSION_VARIANT_TYPE_INT, GDEXTENSION_VARIANT_TYPE_INT },
	[M_GET_BUTTON] = { "get_button", GDEXTENSION_VARIANT_TYPE_BOOL, GDEXTENSION_VARIANT_TYPE_INT },
	[M_HAS_REPORT] = { "has_report", GDEXTENSION_VARIANT_TYPE_BOOL, GDEXTENSION_VARIANT_TYPE_NIL },
	[M_SET_FORCE] = { "set_force", GDEXTENSION_VARIANT_TYPE_BOOL, GDEXTENSION_VARIANT_TYPE_FLOAT },
	[M_SET_LEDS] = { "set_leds", GDEXTENSION_VARIANT_TYPE_NIL, GDEXTENSION_VARIANT_TYPE_INT },
};

typedef union {
	GDExtensionBool b;
	int64_t i;
	double f;
} Value;

static Value dispatch(MethodId id, Wheel *w, Value arg) {
	Value r = { .i = 0 };
	switch (id) {
		case M_OPEN: r.b = (GDExtensionBool)open_wheel(w); break;
		case M_CLOSE: close_wheel(w); break;
		case M_POLL: r.b = (GDExtensionBool)poll_wheel(w); break;
		case M_GET_AXIS: r.f = get_axis(w, (int)arg.i); break;
		case M_GET_HAT: r.i = arg.i >= 0 && arg.i < ABS_CNT ? w->axes[arg.i].value : 0; break;
		case M_GET_BUTTON: r.b = (GDExtensionBool)get_button(w, (int)arg.i); break;
		case M_HAS_REPORT: r.b = (GDExtensionBool)w->has_report; break;
		case M_SET_FORCE: r.b = (GDExtensionBool)set_force(w, arg.f); break;
		case M_SET_LEDS: set_leds(w, (int)arg.i); break;
		case M_COUNT: break;
	}
	return r;
}

static void method_call(void *userdata, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr *args,
		GDExtensionInt argc, GDExtensionVariantPtr ret, GDExtensionCallError *error) {
	const Method *m = userdata;
	int expected = m->arg != GDEXTENSION_VARIANT_TYPE_NIL;
	if (argc != expected) {
		error->error = argc < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		error->expected = expected;
		return;
	}
	Value arg = { .i = 0 };
	if (m->arg == GDEXTENSION_VARIANT_TYPE_INT) {
		int_from_variant(&arg, (GDExtensionVariantPtr)args[0]);
	} else if (m->arg == GDEXTENSION_VARIANT_TYPE_FLOAT) {
		float_from_variant(&arg, (GDExtensionVariantPtr)args[0]);
	}
	Value r = dispatch((MethodId)(m - methods), instance, arg);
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
	Value arg = { .i = 0 };
	if (m->arg != GDEXTENSION_VARIANT_TYPE_NIL) {
		memcpy(&arg, args[0], sizeof(arg)); /* int and float are both 64 bits. */
	}
	Value r = dispatch((MethodId)(m - methods), instance, arg);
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
	w->fd = -1;
	w->effect_id = -1;
	for (int i = 0; i < LED_COUNT; i++) {
		w->led_fds[i] = -1;
	}
	object_set_instance(object, &class_name, w);
	return object;
}

static void free_instance(void *userdata, GDExtensionClassInstancePtr instance) {
	(void)userdata;
	if (instance) {
		close_wheel(instance);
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

	static Name empty_name, empty_string, arg_name;
	string_name_new(&empty_name, "", 1);
	string_name_new(&arg_name, "value", 1);
	string_new(&empty_string, "");
	for (int i = 0; i < M_COUNT; i++) {
		Name method_name;
		string_name_new(&method_name, methods[i].name, 1);
		GDExtensionPropertyInfo ret = { methods[i].ret, &empty_name, &empty_name, 0, &empty_string, 6 };
		GDExtensionPropertyInfo arg = { methods[i].arg, &arg_name, &empty_name, 0, &empty_string, 6 };
		GDExtensionClassMethodArgumentMetadata arg_meta = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
		GDExtensionClassMethodInfo method;
		memset(&method, 0, sizeof(method));
		method.name = &method_name;
		method.method_userdata = (void *)&methods[i];
		method.call_func = method_call;
		method.ptrcall_func = method_ptrcall;
		method.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
		method.has_return_value = methods[i].ret != GDEXTENSION_VARIANT_TYPE_NIL;
		method.return_value_info = &ret;
		method.argument_count = methods[i].arg != GDEXTENSION_VARIANT_TYPE_NIL;
		method.arguments_info = &arg;
		method.arguments_metadata = &arg_meta;
		register_method(library, &class_name, &method);
	}
}

static void deinitialize(void *userdata, GDExtensionInitializationLevel level) {
	(void)userdata;
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
		unregister_class(library, &class_name);
	}
}

__attribute__((visibility("default"))) GDExtensionBool racing_wheel_init(GDExtensionInterfaceGetProcAddress get_proc,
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
