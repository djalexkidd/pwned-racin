# Pwned Racin'

A low-poly arcade driving simulation inspired by *Hard Drivin'*: three laps against
the clock with a jump, a banked turn, a bridge, a loop, two-way traffic, and an
instant replay every time you wreck the car.

    godot --path .

Requires Godot 4.8. Linux only for the force feedback wheel; keyboard and gamepad work everywhere.

## Controls

| Action | Logitech G29 | Keyboard | Gamepad |
| --- | --- | --- | --- |
| Steer / throttle / brake | Wheel and pedals | Arrows or WASD (ZQSD) | Left stick, triggers |
| Shift up / down | Right / left paddle, or H-shifter | E / Q (E / A on AZERTY) | RB / LB |
| Clutch | Left pedal | Shift | A |
| Ignition key (after stalling) | Enter button inside the red dial | Enter | A |
| Handbrake | Square | Space | X |
| Driver / chase view | Triangle | C | Y |
| Back on the road | Share | R | Back |
| Pause | Options | Esc | Start |
| Menus, skip replay | D-pad, Cross, Circle | Arrows, Enter, Backspace | D-pad, A, B |

Choose the transmission before each race by steering left or right, then turn the key (10 seconds).

**AUTO - NO CLUTCH** shifts by itself; hold the brake at a standstill to reverse.
**STICK - MUST USE CLUTCH** refuses any gear unless the clutch is down. Release it slowly with
some throttle: dumping it, or stopping in gear, stalls the engine. To restart, push the clutch
down (or select neutral) and turn the ignition key. After a crash the engine is off in both modes: turn the key. Reverse is one gear below neutral.
Force feedback strength and wheel rotation are in the options menu.

## Hall of fame

Finishing the three laps with one of the ten best times earns a place in the AUTO or STICK table.
Turn the wheel to pick each of the three initials, then press the red dial or the throttle.
Circle erases. The tables are then shown, before returning to the main menu, where HALL OF FAME opens them again. Tables are saved in `hall_of_fame.cfg` in Godot's user data folder.

## Driving tips

- Jump: 45 mph (70 km/h) at most, or the landing wrecks the car.
- Loop: at least 60 mph (95 km/h), keep the wheel straight. The detour is for traffic only.

## Code

- `scripts/main.gd` game flow, timing, cameras and menus. Time budget constants are at the top.
- `scripts/track.gd` circuit generation: edit the corner list or constants to change the layout.
- `scripts/car.gd` vehicle physics, crash rules and force feedback.
- `scripts/transmission_screen.gd` AUTO / STICK choice screen.
- `scripts/hall_of_fame.gd` saved tables, `scripts/hall_screen.gd` initials entry and display.
- `scripts/replay.gd` instant replay. `scripts/traffic.gd` traffic. `scripts/hud.gd` dashboard.
- `addons/racing_wheel/` small C extension driving the wheel through evdev, since Godot only
  supports rumble. Rebuild with `addons/racing_wheel/build.sh` (needs a C compiler).
- `tests/` autopilot and hardware checks; the command to run each is at the top of the file.

See `CLAUDE.md` for the architecture, the tests and known traps.
