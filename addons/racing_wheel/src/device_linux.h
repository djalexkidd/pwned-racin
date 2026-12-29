/*
 * Linux side of RacingWheel: evdev for the inputs and the force, sysfs for the LEDs.
 * Included by racing_wheel.c only. device_windows.h offers the same functions.
 */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <pthread.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

/* Sign turning "positive force = push the wheel right" into an evdev level. */
#define FORCE_SIGN -1.0
#define BITS_PER_LONG (8 * sizeof(long))
#define TEST_BIT(bit, array) (((array)[(bit) / BITS_PER_LONG] >> ((bit) % BITS_PER_LONG)) & 1UL)
#define BIT_LONGS(max) ((max) / BITS_PER_LONG + 1)

typedef pthread_mutex_t Lock;
typedef pthread_t Thread;
#define lock_init(l) pthread_mutex_init(l, NULL)
#define lock_free(l) pthread_mutex_destroy(l)
#define lock(l) pthread_mutex_lock(l)
#define unlock(l) pthread_mutex_unlock(l)
#define THREAD_FUNCTION(name, arg) static void *name(void *arg)
#define THREAD_RETURN return NULL
#define thread_start(t, function, arg) (pthread_create(t, NULL, function, arg) == 0)
#define thread_join(t) pthread_join(t, NULL)

typedef struct {
	int fd;
	const Model *model;
	int effect_id;
	int has_report;
	int led_fds[LED_COUNT];
	struct input_absinfo axes[ABS_CNT];
	unsigned long keys[BIT_LONGS(KEY_MAX)];
} Device;

static double now(void) {
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (double)t.tv_sec + (double)t.tv_nsec * 1e-9;
}

static void device_wait(Device *d) {
	(void)d;
	const struct timespec period = { 0, FORCE_PERIOD_NS };
	nanosleep(&period, NULL);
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
static const Model *event_model(const char *event_name) {
	return find_model(read_sysfs_id(event_name, "vendor"), read_sysfs_id(event_name, "product"));
}

static void open_leds(Device *d, const char *event_name) {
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
		if (index < 0 || index >= LED_COUNT || d->led_fds[index] >= 0) {
			continue;
		}
		char path[600];
		snprintf(path, sizeof(path), "%s/%s/brightness", dir_path, entry->d_name);
		d->led_fds[index] = open(path, O_WRONLY | O_CLOEXEC);
	}
	closedir(dir);
}

static void device_leds(Device *d, int count) {
	for (int i = 0; i < LED_COUNT; i++) {
		if (d->led_fds[i] >= 0) {
			ssize_t ignored = pwrite(d->led_fds[i], i < count ? "1" : "0", 1, 0);
			(void)ignored;
		}
	}
}

/* Sets the level of the constant force, -32767..32767. Returns 0 on failure. */
static int device_force(Device *d, int level) {
	struct ff_effect effect;
	memset(&effect, 0, sizeof(effect));
	effect.type = FF_CONSTANT;
	effect.id = d->effect_id;
	effect.direction = 0x4000;
	effect.u.constant.level = (short)level;
	if (ioctl(d->fd, EVIOCSFF, &effect) < 0) {
		return 0;
	}
	d->effect_id = effect.id;
	return 1;
}

/* Steering position, 0..1. Returns 0 on failure. */
static int device_steering(Device *d, double *position) {
	struct input_absinfo a;
	if (ioctl(d->fd, EVIOCGABS(ABS_X), &a) < 0 || a.maximum <= a.minimum) {
		return 0;
	}
	*position = (double)(a.value - a.minimum) / (double)(a.maximum - a.minimum);
	return 1;
}

static void device_init(Device *d) {
	d->fd = -1;
	d->effect_id = -1;
	for (int i = 0; i < LED_COUNT; i++) {
		d->led_fds[i] = -1;
	}
}

static int device_is_open(const Device *d) {
	return d->fd >= 0;
}

/* Called once the force thread is over. */
static void device_close(Device *d) {
	if (d->effect_id >= 0) {
		device_force(d, 0);
		ioctl(d->fd, EVIOCRMFF, d->effect_id);
	}
	device_leds(d, 0);
	for (int i = 0; i < LED_COUNT; i++) {
		if (d->led_fds[i] >= 0) {
			close(d->led_fds[i]);
			d->led_fds[i] = -1;
		}
	}
	close(d->fd);
	d->fd = -1;
	d->effect_id = -1;
}

/* Refreshes axes and buttons. Returns 0 when the wheel is unplugged. */
static int device_poll(Device *d) {
	static const int codes[] = { ABS_X, ABS_Y, ABS_Z, ABS_RZ, ABS_HAT0X, ABS_HAT0Y };
	int any = 0;
	for (size_t i = 0; i < sizeof(codes) / sizeof(codes[0]); i++) {
		if (ioctl(d->fd, EVIOCGABS(codes[i]), &d->axes[codes[i]]) < 0) {
			if (errno == ENODEV) {
				return 0;
			}
			continue;
		}
		any |= d->axes[codes[i]].value != 0;
	}
	/* Until its first report the kernel shows 0 everywhere, which would read as
	 * "wheel hard left, all pedals floored". Released pedals report their max. */
	if (any) {
		d->has_report = 1;
	}
	memset(d->keys, 0, sizeof(d->keys));
	ioctl(d->fd, EVIOCGKEY(sizeof(d->keys)), d->keys);
	return 1;
}

static int device_open(Device *d) {
	DIR *dir = opendir("/dev/input");
	if (!dir) {
		return 0;
	}
	struct dirent *entry;
	while (d->fd < 0 && (entry = readdir(dir))) {
		const Model *model = strncmp(entry->d_name, "event", 5) == 0 ? event_model(entry->d_name) : NULL;
		if (!model) {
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
		d->fd = fd;
		d->model = model;
		d->effect_id = -1;
		d->has_report = 0;
		open_leds(d, entry->d_name);
	}
	closedir(dir);
	if (d->fd < 0) {
		return 0;
	}

	struct input_event event;
	memset(&event, 0, sizeof(event));
	event.type = EV_FF;
	event.code = FF_GAIN;
	event.value = 0xffff;
	ssize_t ignored = write(d->fd, &event, sizeof(event));
	event.code = FF_AUTOCENTER;
	event.value = 0;
	ignored = write(d->fd, &event, sizeof(event));
	if (device_force(d, 0)) {
		event.code = (unsigned short)d->effect_id;
		event.value = 1;
		ignored = write(d->fd, &event, sizeof(event));
	}
	(void)ignored;
	return 1;
}

static double device_axis(const Device *d, int code) {
	if (code < 0 || code >= ABS_CNT) {
		return 0.0;
	}
	const struct input_absinfo *a = &d->axes[code];
	if (a->maximum <= a->minimum) {
		return 0.0;
	}
	return (double)(a->value - a->minimum) / (double)(a->maximum - a->minimum);
}

static int device_button(const Device *d, int index) {
	if (index < 0 || index > 24) {
		return 0;
	}
	int code = index < 16 ? BTN_JOYSTICK + index : BTN_TRIGGER_HAPPY + index - 16;
	return (int)TEST_BIT(code, d->keys);
}

static int device_hat(const Device *d, int code) {
	return code >= 0 && code < ABS_CNT ? d->axes[code].value : 0;
}
