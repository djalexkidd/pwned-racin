/*
 * DirectInput side of RacingWheel on Windows, for the wheels whose driver does the
 * translation. Included by device_windows.h only.
 *
 * Forces need exclusive access. If another program (or Godot itself) holds the wheel,
 * it is opened without them, so that it can still steer.
 */
#define DIRECTINPUT_VERSION 0x0800
#include <initguid.h>

#include <dinput.h>

#define DI_BUTTONS 32
#define DI_AXIS_MAX 65535
/* Failures in a row before the wheel is considered unplugged. */
#define DI_PATIENCE 100

/* Same order as the axis numbers of evdev. */
typedef struct {
	LONG axes[AXIS_COUNT];
	DWORD hat;
	BYTE buttons[DI_BUTTONS];
} DirectState;

typedef struct {
	IDirectInput8A *system;
	IDirectInputDevice8A *device; /* NULL when closed. */
	IDirectInputEffect *effect; /* NULL without force feedback. */
	HWND window;
	DirectState first;
	int has_first;
	int failures;
} Direct;

static int direct_set(IDirectInputDevice8A *device, REFGUID property, DWORD value) {
	DIPROPDWORD p = { { sizeof(p), sizeof(p.diph), 0, DIPH_DEVICE }, value };
	return SUCCEEDED(IDirectInputDevice8_SetProperty(device, property, &p.diph));
}

static int direct_format(IDirectInputDevice8A *device) {
	const GUID *axes[AXIS_COUNT] = { &GUID_XAxis, &GUID_YAxis, &GUID_ZAxis, &GUID_RxAxis, &GUID_RyAxis, &GUID_RzAxis };
	DIOBJECTDATAFORMAT objects[AXIS_COUNT + 1 + DI_BUTTONS];
	DWORD count = 0;
	memset(objects, 0, sizeof(objects));
	for (int i = 0; i < AXIS_COUNT; i++) {
		objects[count].pguid = axes[i];
		objects[count].dwOfs = (DWORD)(offsetof(DirectState, axes) + sizeof(LONG) * i);
		objects[count++].dwType = DIDFT_OPTIONAL | DIDFT_AXIS | DIDFT_ANYINSTANCE;
	}
	objects[count].pguid = &GUID_POV;
	objects[count].dwOfs = offsetof(DirectState, hat);
	objects[count++].dwType = DIDFT_OPTIONAL | DIDFT_POV | DIDFT_ANYINSTANCE;
	for (int i = 0; i < DI_BUTTONS; i++) {
		objects[count].dwOfs = (DWORD)(offsetof(DirectState, buttons) + i);
		objects[count++].dwType = DIDFT_OPTIONAL | DIDFT_BUTTON | DIDFT_MAKEINSTANCE(i);
	}
	DIDATAFORMAT format = { sizeof(format), sizeof(objects[0]), DIDF_ABSAXIS, sizeof(DirectState), count, objects };
	if (FAILED(IDirectInputDevice8_SetDataFormat(device, &format))) {
		return 0;
	}
	DIPROPRANGE range = { { sizeof(range), sizeof(range.diph), 0, DIPH_DEVICE }, 0, DI_AXIS_MAX };
	if (FAILED(IDirectInputDevice8_SetProperty(device, DIPROP_RANGE, &range.diph))) {
		return 0;
	}
	direct_set(device, DIPROP_DEADZONE, 0);
	direct_set(device, DIPROP_SATURATION, 10000);
	return 1;
}

static void direct_create_effect(Direct *d) {
	DWORD axis = offsetof(DirectState, axes);
	LONG direction = 1;
	DICONSTANTFORCE force = { 0 };
	DIEFFECT effect;
	memset(&effect, 0, sizeof(effect));
	effect.dwSize = sizeof(effect);
	effect.dwFlags = DIEFF_CARTESIAN | DIEFF_OBJECTOFFSETS;
	effect.dwDuration = INFINITE;
	effect.dwGain = DI_FFNOMINALMAX;
	effect.dwTriggerButton = DIEB_NOTRIGGER;
	effect.cAxes = 1;
	effect.rgdwAxes = &axis;
	effect.rglDirection = &direction;
	effect.cbTypeSpecificParams = sizeof(force);
	effect.lpvTypeSpecificParams = &force;
	IDirectInputDevice8_SendForceFeedbackCommand(d->device, DISFFC_RESET);
	IDirectInputDevice8_SendForceFeedbackCommand(d->device, DISFFC_SETACTUATORSON);
	if (FAILED(IDirectInputDevice8_CreateEffect(d->device, &GUID_ConstantForce, &effect, &d->effect, NULL))) {
		d->effect = NULL;
	} else if (FAILED(IDirectInputEffect_Start(d->effect, 1, 0))) {
		IDirectInputEffect_Release(d->effect);
		d->effect = NULL;
	}
}

static void direct_close(Direct *d) {
	if (d->effect) {
		IDirectInputEffect_Stop(d->effect);
		IDirectInputEffect_Release(d->effect);
	}
	if (d->device) {
		IDirectInputDevice8_Unacquire(d->device);
		IDirectInputDevice8_Release(d->device);
	}
	if (d->system) {
		IDirectInput8_Release(d->system);
	}
	if (d->window) {
		DestroyWindow(d->window);
	}
	memset(d, 0, sizeof(*d));
}

typedef struct {
	const Model *model;
	GUID instance;
} DirectSearch;

static BOOL CALLBACK direct_found(LPCDIDEVICEINSTANCEA item, LPVOID userdata) {
	DirectSearch *search = userdata;
	/* Data1 of the product GUID of a USB device holds its two ids. */
	const Model *model = find_model(LOWORD(item->guidProduct.Data1), HIWORD(item->guidProduct.Data1));
	if (!model || model->windows != WINDOWS_DIRECTINPUT) {
		return DIENUM_CONTINUE;
	}
	search->model = model;
	search->instance = item->guidInstance;
	return DIENUM_STOP;
}

static const Model *direct_open(Direct *d) {
	memset(d, 0, sizeof(*d));
	HINSTANCE module = GetModuleHandleA(NULL);
	if (FAILED(DirectInput8Create(module, DIRECTINPUT_VERSION, &IID_IDirectInput8A, (void **)&d->system, NULL))) {
		d->system = NULL;
		return NULL;
	}
	DirectSearch search = { 0 };
	IDirectInput8_EnumDevices(d->system, DI8DEVCLASS_GAMECTRL, direct_found, &search, DIEDFL_ATTACHEDONLY);
	if (!search.model || FAILED(IDirectInput8_CreateDevice(d->system, &search.instance, &d->device, NULL))) {
		d->device = NULL;
		direct_close(d);
		return NULL;
	}
	/* The window must belong to this process; the one of the game is not known here. */
	d->window = CreateWindowExA(0, "STATIC", "RacingWheel", 0, 0, 0, 0, 0, HWND_MESSAGE, NULL, module, NULL);
	if (!direct_format(d->device)) {
		direct_close(d);
		return NULL;
	}
	direct_set(d->device, DIPROP_AUTOCENTER, DIPROPAUTOCENTER_OFF);
	direct_set(d->device, DIPROP_FFGAIN, DI_FFNOMINALMAX);
	if (SUCCEEDED(IDirectInputDevice8_SetCooperativeLevel(d->device, d->window, DISCL_EXCLUSIVE | DISCL_BACKGROUND)) &&
			SUCCEEDED(IDirectInputDevice8_Acquire(d->device))) {
		direct_create_effect(d);
	} else if (FAILED(IDirectInputDevice8_SetCooperativeLevel(d->device, d->window, DISCL_NONEXCLUSIVE | DISCL_BACKGROUND)) ||
			FAILED(IDirectInputDevice8_Acquire(d->device))) {
		direct_close(d);
		return NULL;
	}
	return search.model;
}

/* Returns 0 on failure, and sets `lost` once the wheel is gone. */
static int direct_read(Direct *d, Inputs *in, int *lost) {
	DirectState state;
	IDirectInputDevice8_Poll(d->device);
	if (FAILED(IDirectInputDevice8_GetDeviceState(d->device, sizeof(state), &state))) {
		if (SUCCEEDED(IDirectInputDevice8_Acquire(d->device)) && d->effect) {
			IDirectInputEffect_Start(d->effect, 1, 0);
		}
		*lost = ++d->failures > DI_PATIENCE;
		return 0;
	}
	d->failures = 0;
	if (!d->has_first) {
		d->first = state;
		d->has_first = 1;
	}
	for (int i = 0; i < AXIS_COUNT; i++) {
		in->axes[i] = (double)state.axes[i] / DI_AXIS_MAX;
		/* Before the first report every pedal would read as floored: wait for one
		 * at rest (maximum), or for anything to move. */
		in->has_report |= i > 0 && state.axes[i] > DI_AXIS_MAX * 3 / 4;
	}
	in->has_report |= memcmp(&state, &d->first, sizeof(state)) != 0;
	set_hat(in, LOWORD(state.hat) == 0xffff ? -1 : (LONG)((state.hat + 2250) / 4500 % 8));
	in->buttons = 0;
	for (int i = 0; i < BUTTON_COUNT; i++) {
		in->buttons |= (state.buttons[i] & 0x80 ? 1UL : 0UL) << i;
	}
	return 1;
}

/* Level -32767..32767. Returns 0 on failure. */
static int direct_force(Direct *d, int level) {
	if (!d->effect) {
		return 0;
	}
	DICONSTANTFORCE force = { DIRECT_SIGN * level * DI_FFNOMINALMAX / 32767 };
	DIEFFECT effect;
	memset(&effect, 0, sizeof(effect));
	effect.dwSize = sizeof(effect);
	effect.cbTypeSpecificParams = sizeof(force);
	effect.lpvTypeSpecificParams = &force;
	return SUCCEEDED(IDirectInputEffect_SetParameters(d->effect, &effect, DIEP_TYPESPECIFICPARAMS));
}
