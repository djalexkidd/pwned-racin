/*
 * Windows side of RacingWheel: raw HID reports, both ways, or DirectInput
 * (device_directinput.h) depending on the model.
 * Included by racing_wheel.c only. device_linux.h offers the same functions.
 *
 * DirectInput is avoided for the Logitech wheels on purpose: its forces need exclusive access to the wheel,
 * which Godot's own joystick code may already hold. The commands are those of the
 * Linux driver (hid-lg4ff), so that forces have the same strength and sign.
 *
 * Raw HID is only for wheels speaking that protocol, in their native mode (PS3 position of the
 * switch of the G29). G920 and G923 Xbox use another one (HID++).
 */
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>

#include <hidsdi.h>
#include <setupapi.h>

#ifndef CREATE_WAITABLE_TIMER_HIGH_RESOLUTION
#define CREATE_WAITABLE_TIMER_HIGH_RESOLUTION 0x00000002
#endif
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

/* Same convention as evdev: a level below zero pushes the wheel right. */
#define FORCE_SIGN -1.0
#define MAX_REPORT 256
#define COMMAND_SIZE 7
#define WRITE_TIMEOUT_MS 100
#define BUTTON_COUNT 25
/* Axis numbers seen by the game, those of evdev. */
#define AXIS_COUNT 6
#define HAT_X 16
#define HAT_Y 17

typedef SRWLOCK Lock;
typedef HANDLE Thread;
#define lock_init(l) InitializeSRWLock(l)
#define lock_free(l) ((void)(l))
#define lock(l) AcquireSRWLockExclusive(l)
#define unlock(l) ReleaseSRWLockExclusive(l)
#define THREAD_FUNCTION(name, arg) static DWORD WINAPI name(LPVOID arg)
#define THREAD_RETURN return 0
#define thread_start(t, function, arg) ((*(t) = CreateThread(NULL, 0, function, arg, 0, NULL)) != NULL)
#define thread_join(t) (WaitForSingleObject(t, INFINITE), CloseHandle(t))

typedef struct {
	double axes[AXIS_COUNT];
	int hat_x, hat_y;
	unsigned long buttons;
	int has_report;
} Inputs;

/* Direction 0..7 clockwise from the top, anything else when released. */
static void set_hat(Inputs *in, LONG direction) {
	static const signed char hats[8][2] = { { 0, -1 }, { 1, -1 }, { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 } };
	int pressed = direction >= 0 && direction < 8;
	in->hat_x = pressed ? hats[direction][0] : 0;
	in->hat_y = pressed ? hats[direction][1] : 0;
}

/* Turns the levels of FORCE_SIGN into those of DirectInput. */
#define DIRECT_SIGN 1
#include "device_directinput.h"

typedef struct {
	const Model *model; /* NULL when closed. */
	Direct direct; /* Used instead of the HID fields with WINDOWS_DIRECTINPUT. */
	HANDLE handle;
	PHIDP_PREPARSED_DATA preparsed;
	HANDLE timer;
	/* Reports are read and written by the force thread only, once it runs. */
	OVERLAPPED reading, writing;
	int read_pending, write_pending;
	unsigned char input[MAX_REPORT], output[MAX_REPORT];
	DWORD input_size, output_size;
	LONG axis_min[AXIS_COUNT], axis_max[AXIS_COUNT];
	LONG hat_min;
	int sent_leds;
	Inputs latest;
	Lock lock; /* Guards the fields below. */
	Inputs shared;
	int leds;
	int lost;
	/* Copy for the game, refreshed by device_poll(). */
	Inputs inputs;
	int has_report;
} Device;

static double now(void) {
	LARGE_INTEGER count, frequency;
	QueryPerformanceCounter(&count);
	QueryPerformanceFrequency(&frequency);
	return (double)count.QuadPart / (double)frequency.QuadPart;
}

static void device_wait(Device *d) {
	LARGE_INTEGER due;
	due.QuadPart = -(FORCE_PERIOD_NS / 100);
	if (!d->timer || !SetWaitableTimer(d->timer, &due, 0, NULL, NULL, FALSE)) {
		Sleep(FORCE_PERIOD_NS / 1000000);
		return;
	}
	WaitForSingleObject(d->timer, 100);
}

/* Identifies a device by its path (...hid#vid_046d&pid_c24f...), without opening it. */
static const Model *path_model(const char *path) {
	char lower[512];
	size_t length = 0;
	for (; path[length] && length < sizeof(lower) - 1; length++) {
		char c = path[length];
		lower[length] = c >= 'A' && c <= 'Z' ? (char)(c + 32) : c;
	}
	lower[length] = 0;
	const char *vendor = strstr(lower, "vid_"), *product = strstr(lower, "pid_");
	return vendor && product ? find_model(strtoul(vendor + 4, NULL, 16), strtoul(product + 4, NULL, 16)) : NULL;
}

/* evdev number of a HID axis, -1 for the others. */
static int axis_code(USAGE usage) {
	return usage >= 0x30 && usage <= 0x35 ? usage - 0x30 : -1; /* X, Y, Z, Rx, Ry, Rz */
}

/* Reads the layout of the reports. Returns 0 if this is not the steering interface. */
static int read_layout(Device *d) {
	HIDP_CAPS caps;
	if (HidP_GetCaps(d->preparsed, &caps) != HIDP_STATUS_SUCCESS || caps.UsagePage != 0x01 ||
			(caps.Usage != 0x04 && caps.Usage != 0x05) || caps.OutputReportByteLength < COMMAND_SIZE + 1 ||
			caps.OutputReportByteLength > MAX_REPORT || caps.InputReportByteLength > MAX_REPORT) {
		return 0;
	}
	d->input_size = caps.InputReportByteLength;
	d->output_size = caps.OutputReportByteLength;

	HIDP_VALUE_CAPS values[32];
	USHORT count = sizeof(values) / sizeof(values[0]);
	if (HidP_GetValueCaps(HidP_Input, values, &count, d->preparsed) != HIDP_STATUS_SUCCESS) {
		return 0;
	}
	for (USHORT i = 0; i < count; i++) {
		const HIDP_VALUE_CAPS *v = &values[i];
		if (v->UsagePage != 0x01) {
			continue;
		}
		USAGE first = v->IsRange ? v->Range.UsageMin : v->NotRange.Usage;
		USAGE last = v->IsRange ? v->Range.UsageMax : first;
		for (unsigned usage = first; usage <= last; usage++) {
			int code = axis_code((USAGE)usage);
			if (usage == 0x39) {
				d->hat_min = v->LogicalMin;
			} else if (code >= 0) {
				d->axis_min[code] = v->LogicalMin;
				/* A maximum of 65535 may come out as -1. */
				d->axis_max[code] = v->LogicalMax > v->LogicalMin || v->BitSize > 30 ? v->LogicalMax : (1L << v->BitSize) - 1;
			}
		}
	}
	return d->axis_max[0] > d->axis_min[0];
}

static void parse_report(Device *d) {
	Inputs *in = &d->latest;
	PCHAR report = (PCHAR)d->input;
	ULONG value;
	for (int i = 0; i < AXIS_COUNT; i++) {
		if (d->axis_max[i] > d->axis_min[i] && HidP_GetUsageValue(HidP_Input, 0x01, 0, (USAGE)(0x30 + i), &value,
				d->preparsed, report, d->input_size) == HIDP_STATUS_SUCCESS) {
			in->axes[i] = ((double)value - d->axis_min[i]) / ((double)d->axis_max[i] - d->axis_min[i]);
		}
	}
	if (HidP_GetUsageValue(HidP_Input, 0x01, 0, 0x39, &value, d->preparsed, report, d->input_size) == HIDP_STATUS_SUCCESS) {
		set_hat(in, (LONG)value - d->hat_min);
	}
	USAGE pressed[64];
	ULONG count = sizeof(pressed) / sizeof(pressed[0]);
	if (HidP_GetUsages(HidP_Input, 0x09, 0, pressed, &count, d->preparsed, report, d->input_size) == HIDP_STATUS_SUCCESS) {
		in->buttons = 0;
		for (ULONG i = 0; i < count; i++) {
			if (pressed[i] >= 1 && pressed[i] <= BUTTON_COUNT) {
				in->buttons |= 1UL << (pressed[i] - 1);
			}
		}
	}
	in->has_report = 1;
}

/* Handles every report received so far, without waiting. Returns 0 if the wheel is gone. */
static int read_reports(Device *d) {
	for (int i = 0; i < 64; i++) {
		DWORD size = 0;
		if (!d->read_pending) {
			ResetEvent(d->reading.hEvent);
			if (!ReadFile(d->handle, d->input, d->input_size, NULL, &d->reading) && GetLastError() != ERROR_IO_PENDING) {
				return 0;
			}
			d->read_pending = 1;
		}
		if (!GetOverlappedResult(d->handle, &d->reading, &size, FALSE)) {
			if (GetLastError() == ERROR_IO_INCOMPLETE) {
				return 1;
			}
			d->read_pending = 0;
			return 0;
		}
		d->read_pending = 0;
		if (size > 0) {
			parse_report(d);
		}
	}
	return 1;
}

/* Waits for the last command to leave, at most `timeout` ms. Returns 0 if it has not. */
static int finish_write(Device *d, DWORD timeout) {
	if (d->write_pending) {
		if (WaitForSingleObject(d->writing.hEvent, timeout) != WAIT_OBJECT_0) {
			return 0;
		}
		d->write_pending = 0;
	}
	return 1;
}

/* Returns 0, without waiting, if the previous command is still on its way. */
static int send_command(Device *d, const unsigned char command[COMMAND_SIZE]) {
	if (!finish_write(d, 0)) {
		return 0;
	}
	memset(d->output, 0, sizeof(d->output)); /* The first byte is the report number, 0. */
	memcpy(d->output + 1, command, COMMAND_SIZE);
	ResetEvent(d->writing.hEvent);
	if (!WriteFile(d->handle, d->output, d->output_size, NULL, &d->writing) && GetLastError() != ERROR_IO_PENDING) {
		return 0;
	}
	d->write_pending = 1;
	return 1;
}

static int send_leds(Device *d, int count) {
	const unsigned char command[COMMAND_SIZE] = { 0xf8, 0x12, (unsigned char)((1 << count) - 1) };
	return send_command(d, command);
}

/* Sets the level of the constant force, -32767..32767. Returns 0 on failure. */
static int device_force(Device *d, int level) {
	if (d->direct.device) {
		return direct_force(&d->direct, level);
	}
	int strength = 0x80 + (int)floor(level / 256.0);
	const unsigned char play[COMMAND_SIZE] = { 0x11, 0x08, (unsigned char)strength, 0x80 };
	const unsigned char stop[COMMAND_SIZE] = { 0x13 };
	return send_command(d, strength == 0x80 ? stop : play);
}

/* The force thread sends them, between two forces. */
static void device_leds(Device *d, int count) {
	lock(&d->lock);
	d->leds = count < 0 ? 0 : count > LED_COUNT ? LED_COUNT : count;
	unlock(&d->lock);
}

/* Steering position, 0..1. Called on every period of the force thread, it also does
 * the rest of the exchanges with the wheel. Returns 0 on failure. */
static int device_steering(Device *d, double *position) {
	int lost = 0, fresh = 1;
	if (d->direct.device) {
		fresh = direct_read(&d->direct, &d->latest, &lost);
	} else {
		lost = !read_reports(d);
	}
	lock(&d->lock);
	d->shared = d->latest;
	d->lost |= lost;
	int leds = d->leds;
	unlock(&d->lock);
	if (d->handle && leds != d->sent_leds && send_leds(d, leds)) {
		d->sent_leds = leds;
	}
	*position = d->latest.axes[0];
	return fresh && !lost && d->latest.has_report;
}

static void device_init(Device *d) {
	memset(d, 0, sizeof(*d));
	lock_init(&d->lock);
}

static int device_is_open(const Device *d) {
	return d->model != NULL;
}

/* Called once the force thread is over. */
static void device_close(Device *d) {
	if (d->direct.device) {
		direct_close(&d->direct);
		if (d->timer) {
			CloseHandle(d->timer);
		}
		device_init(d);
		return;
	}
	if (finish_write(d, WRITE_TIMEOUT_MS)) {
		device_force(d, 0);
	}
	if (finish_write(d, WRITE_TIMEOUT_MS)) {
		send_leds(d, 0);
	}
	finish_write(d, WRITE_TIMEOUT_MS);
	/* The system must be done with the buffers before they are freed. */
	DWORD size;
	CancelIoEx(d->handle, NULL);
	if (d->read_pending) {
		GetOverlappedResult(d->handle, &d->reading, &size, TRUE);
	}
	if (d->write_pending) {
		GetOverlappedResult(d->handle, &d->writing, &size, TRUE);
	}
	CloseHandle(d->handle);
	CloseHandle(d->reading.hEvent);
	CloseHandle(d->writing.hEvent);
	if (d->timer) {
		CloseHandle(d->timer);
	}
	HidD_FreePreparsedData(d->preparsed);
	device_init(d);
}

/* Refreshes axes and buttons. Returns 0 when the wheel is unplugged. */
static int device_poll(Device *d) {
	lock(&d->lock);
	d->inputs = d->shared;
	int lost = d->lost;
	unlock(&d->lock);
	d->has_report = d->inputs.has_report;
	return !lost;
}

/* Sleep() alone is only accurate to 16 ms. Missing before Windows 10 1803. */
static void open_timer(Device *d) {
	d->timer = CreateWaitableTimerExW(NULL, NULL, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
}

static int open_path(Device *d, const char *path, const Model *model) {
	HANDLE handle = CreateFileA(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
			FILE_FLAG_OVERLAPPED, NULL);
	if (handle == INVALID_HANDLE_VALUE) {
		return 0;
	}
	device_init(d);
	if (!HidD_GetPreparsedData(handle, &d->preparsed)) {
		CloseHandle(handle);
		return 0;
	}
	if (!read_layout(d)) {
		HidD_FreePreparsedData(d->preparsed);
		CloseHandle(handle);
		return 0;
	}
	d->model = model;
	d->handle = handle;
	open_timer(d);
	d->sent_leds = -1;
	d->reading.hEvent = CreateEventA(NULL, TRUE, FALSE, NULL);
	d->writing.hEvent = CreateEventA(NULL, TRUE, FALSE, NULL);
	return 1;
}

static int open_hid(Device *d) {
	GUID guid;
	HidD_GetHidGuid(&guid);
	HDEVINFO list = SetupDiGetClassDevsA(&guid, NULL, NULL, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
	if (list == INVALID_HANDLE_VALUE) {
		return 0;
	}
	SP_DEVICE_INTERFACE_DATA item = { .cbSize = sizeof(item) };
	for (DWORD i = 0; !d->handle && SetupDiEnumDeviceInterfaces(list, NULL, &guid, i, &item); i++) {
		union {
			SP_DEVICE_INTERFACE_DETAIL_DATA_A data;
			char bytes[1024];
		} detail;
		detail.data.cbSize = sizeof(detail.data);
		if (SetupDiGetDeviceInterfaceDetailA(list, &item, &detail.data, sizeof(detail), NULL, NULL)) {
			const Model *model = path_model(detail.data.DevicePath);
			if (model && model->windows == WINDOWS_HID) {
				open_path(d, detail.data.DevicePath, model);
			}
		}
	}
	SetupDiDestroyDeviceInfoList(list);
	if (!d->handle) {
		return 0;
	}
	/* 900 degrees, no automatic centring, no force left by another program. */
	static const unsigned char setup[][COMMAND_SIZE] = { { 0xf8, 0x81, 0x84, 0x03 }, { 0xf5 }, { 0x13 } };
	for (size_t i = 0; i < sizeof(setup) / sizeof(setup[0]); i++) {
		if (!send_command(d, setup[i]) || !finish_write(d, WRITE_TIMEOUT_MS)) {
			device_close(d);
			return 0;
		}
	}
	return 1;
}

static int device_open(Device *d) {
	if (open_hid(d)) {
		return 1;
	}
	device_init(d);
	d->model = direct_open(&d->direct);
	if (!d->model) {
		return 0;
	}
	open_timer(d);
	return 1;
}

static double device_axis(const Device *d, int code) {
	return code >= 0 && code < AXIS_COUNT ? d->inputs.axes[code] : 0.0;
}

static int device_button(const Device *d, int index) {
	return index >= 0 && index < BUTTON_COUNT ? (int)(d->inputs.buttons >> index & 1UL) : 0;
}

static int device_hat(const Device *d, int code) {
	return code == HAT_X ? d->inputs.hat_x : code == HAT_Y ? d->inputs.hat_y : 0;
}
