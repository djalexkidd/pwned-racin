# Pwned Racin'

A low-poly arcade driving simulation inspired by *Hard Drivin'*: three laps against
the clock with a jump, a banked turn, a bridge, a loop, two-way traffic, and an
instant replay every time you wreck the car. Or a race against seven computer-driven cars. Or against your friends, on the network.

    godot --path .

Requires Godot 4.8. The force feedback wheel works on Linux and, experimentally, on 64-bit Windows
(G29 with its switch on PS3, G923 PS, G27, G25, Driving Force GT, Microsoft SideWinder Force Feedback Wheel USB; not the G920). Keyboard and gamepad work everywhere.

In a browser, the game is played with the keyboard or a gamepad: no wheel nor network games there.

On Android and in the browser of a phone, everything is done with the fingers: slide a thumb on the left to steer, or tilt the phone (OPTIONS, CONTROLS), pedals on the right.
The buttons disappear when a gamepad is connected. The strength of the phone's vibration is in the same page.

## Controls

| Action | Logitech G29 | Keyboard | Gamepad |
| --- | --- | --- | --- |
| Steer / throttle / brake | Wheel and pedals | Arrows or WASD (ZQSD) | Left stick, triggers |
| Shift up / down | Right / left paddle, or H-shifter | E / Q (E / A on AZERTY) | RB / LB |
| Clutch | Left pedal | Shift | A |
| Ignition key (after stalling) | Enter button inside the red dial | Enter | A |
| Handbrake | Square | Space | X |
| Driver / chase view | Triangle | C | Y |
| Back on the road; REVERSE when choosing a circuit | Share | R | Select / Back |
| Pause | Options | Esc | Start |
| Menus, skip replay | D-pad, Cross, Circle | Arrows, Enter, Backspace | D-pad, A, B |

On the SideWinder wheel, which has two pedals and no D-pad:

| Button | On the road | In the menus |
| --- | --- | --- |
| Right / left paddle | Shift up / down | Right / left |
| X, Y, Z (left) | View, clutch, handbrake | Up, -, down |
| A, B, C (right) | Ignition key, back on the road, pause | OK, back, back |

Before each race, choose the transmission by steering left or right and the circuit with up / down
(D-pad on the wheel), then turn the key (10 seconds). The button that puts the car back on the road (R, Share, Select / Back, or B on the
SideWinder) turns the circuit around: see REVERSE below.

**AUTO - NO CLUTCH** shifts by itself; hold the brake at a standstill to reverse. With the
H-shifter, put the lever in any of the four gears (D), no clutch needed; the middle is neutral.
No H-shifter on your wheel? Press a paddle once to drive without it.
**STICK - MUST USE CLUTCH** refuses any gear unless the clutch is down. Release it slowly with
some throttle: dumping it, or stopping in gear, stalls the engine. To restart, push the clutch
down (or select neutral) and turn the ignition key. After a crash or a reset (back on the road) the engine is off with both gearboxes: turn the key. Reverse is one gear below neutral.
Force feedback strength and wheel rotation are in the options menu.

With the **keyboard**, the car helps: it keeps enough grip to turn when a pedal is floored, and steers no more than its tyres can take.
Hold the handbrake to slide on purpose. The wheel and the gamepad get no such help.

The options menu also has:

- **STICK SENSITIVITY** (50 to 200%): how fast the gamepad steers around the centre of the stick. Pushed to the end, it always gives full lock.
- **GAMEPAD VIBRATION**: crashes, landings, grass, sliding tyres, gears. 0% turns it off.
- **ENGINE VOLUME** and **WIND VOLUME** (0% by default), on top of the general VOLUME.
- **BOTS** (1 to 7, 7 by default): how many rivals in the RACE mode, from the next start on.
- **BOT DIFFICULTY** (1 to 5, 3 by default): the rivals of the RACE mode, from the next start on. Network games have their own number of bots and difficulty, on the HOST A GAME page.

**FRAME RATE** (options menu) brings back the choppy picture of 1989: ARCADE 1989 (15 pictures per second)
or MEGA DRIVE (6). Only the picture is slowed down, not the physics nor the wheel.

## Game modes

- **TIME TRIAL**: three laps against the clock, among two-way traffic. Checkpoints give extra time.
  Too hard? With TIME TRIAL selected in the main menu: up, up, down, down, left, right, left, right, Circle, Cross
  (Backspace, Enter on the keyboard) for unlimited time, until you return to the title screen.
- **RACE**: three laps against seven rivals (fewer if you like, see BOTS in the options), no clock and no traffic. You start last: finish first. Light contact is fine,
  hard hits wreck both cars. Rivals keep racing while you restart after a crash.

## Network games

**NETWORK GAME** in the main menu, for up to 8 cars. Set PLAYER NAME and CAR COLOR there (the colour is also used offline), then:

- **HOST A GAME**: choose the mode, then its duration, or the number of bots (0 to 6, as far as the grid has room) and their difficulty, and
  OPEN THE GAME. The transmission screen shows WAITING FOR PLAYERS... until somebody joins. The host chooses the circuit,
  everybody their own transmission. The start is given when everybody has turned their key, or 30 seconds after the last arrival.
- **JOIN A GAME**: games on the local network are listed; otherwise ENTER IP ADDRESS (the host's screen shows it).

- **TIME TRIAL**: the best lap within the chosen time wins, as many laps as you like. The other cars are see-through and cannot
  be touched. No traffic. RESTART LAP in the pause menu goes back to the start line. Can be joined at any time.
- **RACE**: the first after three laps wins. The other cars are solid. Cannot be joined once started.

There is no instant replay, and the pause menu does not stop the game. Network laps do not count for the records.

The host's firewall must let UDP ports 19890 (game) and 19891 (search) in. With firewalld:
`sudo firewall-cmd --add-port=19890-19891/udp` (add `--permanent` to keep it). A firewall on the joining computer may hide the list of games:
type the address instead. Over the Internet, the host must forward port 19890.

## Circuits

- **PWNED RACIN'** (2.7 km): the original figure-eight.
- **HARD DRIVIN'**: the arcade circuit at full scale (see `harddrivin_circuit.md`). At the top of the
  first hill, go straight on for the SPEED TRACK (4.5 km, fast, with traffic) or turn right for the
  STUNT TRACK (3.2 km: drop-off, open bridge, 38 m loop, jump, banked turn). Choose again on every lap.
- **AUTOCROSS TRACK** (0.9 km): from *Race Drivin'* (1990), at full scale: short, flat and twisty. Turn in at the red
  cones, clip the inside at the white ones, accelerate at the blue ones. No traffic.
- **SUPER STUNT TRACK** (6.1 km): also from *Race Drivin'*: a mountain road, a jump through a loop, the loop itself, open at the
  top, a double corkscrew, a 94 m high launch hill and a tunnel with a wreck in the middle. No traffic.
- **LITTLE RAMP** (3.4 km): the first circuit of *Stunt Car Racer* (1989) at full scale, on top of a wall without
  rails: a 140 m jump, a step to jump up to, banked turns and a 62 m high hill. No traffic, even in TIME TRIAL.
- **STEPPING STONES** (3.9 km): the second circuit of *Stunt Car Racer*, up to 98 m above the ground: a jump, a climb with
  a pit at its top, then four 68 m gaps in a row. No traffic either.

**REVERSE** drives any of them the other way round, in every mode, with its own records and halls of fame. The roads are the same, but for the edges
of three jumps of STEPPING STONES, raised by less than a metre, and the split loop of SUPER STUNT, whose edge to land on is flared on the other half:
without that they could not be crossed. On HARD DRIVIN' the choice comes right after the start: STUNT TRACK on the left, SPEED TRACK on the right.

## Hall of fame

Each circuit has its own AUTO and STICK tables, and others in REVERSE. Finishing a time trial with one of the ten best times earns a place.
Turn the wheel to pick each of the three initials, then press the red dial or the throttle.
Circle erases. The tables are then shown, before returning to the main menu, where HALL OF FAME opens them again (left / right changes circuit, the REVERSE button its direction). Tables are saved in `hall_of_fame.cfg` in Godot's user data folder.

## Driving tips

- Jump: 45 mph (70 km/h) at most, or the landing wrecks the car.
- Loop: at least 60 mph (95 km/h), keep the wheel straight. Traffic goes through it too, both ways: stay in your lane.
- Hard Drivin' open bridge: 40 to 55 mph (65 to 90 km/h). Slower falls short, faster lands too hard.
- Super Stunt: 80 to 87 mph (130 to 140 km/h) for the jump, at least 70 mph (110 km/h) for the split loop, at least 45 mph (70 km/h) for
  the corkscrews, 65 to 105 mph (100 to 170 km/h) at the foot of the launch hill. In the tunnel, climb the wall to pass the wreck.
- Little Ramp: 95 to 105 mph (150 to 170 km/h) for the big jump. For the second one, right after the banked turn,
  110 mph (177 km/h) or more: stay flat out.
- Stepping Stones: 90 to 105 mph (145 to 170 km/h) at the top of the climb, then hold 100 to 115 mph (160 to 185 km/h)
  over the four gaps, without lifting between them.
- In REVERSE: 70 mph (110 to 120 km/h) for the jump of Super Stunt and 65 to 85 mph (105 to 140 km/h) at the foot of its launch hill. On Little Ramp,
  slow down before the top of the hill, then at least 115 mph (185 km/h) for both jumps. On Stepping Stones, 103 to 115 mph (165 to 185 km/h) for the four gaps.

## Code

- `scripts/main.gd` game flow, timing, cameras and menus. Time budget constants are at the top.
- `scripts/track.gd` circuit generation: edit the corner list or constants to change the layout.
- `scripts/harddrivin_track.gd`, `scripts/harddrivin_data.gd` the arcade circuit and its road joints.
- `scripts/autocross_*.gd`, `scripts/super_stunt_*.gd` the circuits of Race Drivin' and their road joints.
- `scripts/stunt_car_track.gd` base of the Stunt Car Racer circuits; `little_ramp_*.gd` and `stepping_stones_*.gd` each of them and its road joints.
- `scripts/car.gd` vehicle physics, crash rules and force feedback.
- `scripts/transmission_screen.gd` transmission and circuit choice screen.
- `scripts/network.gd` network games: session, shared clock, search. `scripts/remote_car.gd` cars of the other players.
- `scripts/hall_of_fame.gd` saved tables, `scripts/hall_screen.gd` initials entry and display.
- `scripts/replay.gd` instant replay. `scripts/traffic.gd` traffic. `scripts/rivals.gd`, `scripts/rival_driver.gd` opponents. `scripts/hud.gd` dashboard.
- `addons/racing_wheel/` small C extension driving the wheel (evdev on Linux, raw HID or DirectInput on Windows), since Godot only
  supports rumble. Rebuild with `addons/racing_wheel/build.sh` (needs a C compiler), and `build.sh windows` for the DLL (MinGW-w64 or Zig).
- `tests/` autopilot and hardware checks; the command to run each is at the top of the file.

See `CLAUDE.md` for the architecture, the tests and known traps.
