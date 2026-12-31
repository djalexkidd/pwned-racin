# Pwned Racin' - project guide

Low-poly arcade/sim racing game inspired by *Hard Drivin'* (Atari, 1989), made with
Godot 4.8 and GDScript. Two modes: TIME TRIAL (three laps against the clock with checkpoints and
two-way traffic) and RACE (three laps against seven computer-driven cars). Stunts, and an INSTANT REPLAY on every crash. Built around a Logitech G29 with real force
feedback. `README.md` holds the player-facing side (controls table, tips); this file is for
whoever changes the code.

## Conventions

- The user speaks French: answer in French. Code, comments and in-game text are in **English**.
- Look: 3D low-poly, flat single-colour surfaces, no textures. References are in `inspirations/`
  (`game.png`, `game-instant-replay.png`, `transmission.jpg`): check them before changing visuals.
- Fonts: `PressStart.ttf` for the dashboard and small arcade text, `LiberationSerif-Regular.ttf`
  for big titles, messages, menus and the countdown.
- Everything is generated in code: meshes, scenery, UI and all sounds except the files in
  `assets/sounds/`. `scenes/main.tscn` only holds the `Main` node.
- Typed GDScript, tabs, `##` doc comments on classes and non-obvious members, tuning values as
  named constants at the top of the file.
- 1 unit = 1 metre, speeds in m/s, forward is -Z. Physics runs at 120 Hz (Jolt).

## Commands

```sh
godot --path .                          # play
godot --headless --path . --import      # after adding files or a class_name; also shows parse errors
addons/racing_wheel/build.sh            # rebuild the wheel extension (C compiler + kernel headers)
addons/racing_wheel/build.sh windows    # rebuild the DLL (MinGW-w64, or Zig through WINDOWS_CC)
godot --headless --path . --export-release Linux    # also "Windows Desktop", Web and Android, one at a time; into builds/ (create the folders)

# Tests: quit with a non-zero code on failure. --fixed-fps runs them faster than real time.
godot --headless --fixed-fps 60 --path . --script tests/<name>.gd -- --no-wheel
```

| Test | Covers |
| --- | --- |
| `menu_test` | Menus, transmission screen, pause, replay skip, missed loop, time up |
| `clutch_test` | N/D lever in automatic. Stick gearbox: refusals, stalling, ignition, launch, H lever, key after a crash |
| `steering_test` | Steering and force feedback direction, 0-100, braking, auto reverse |
| `keyboard_test` | Skid pad then a lap with real key presses: no slides, no help for the gamepad. `--harddrivin`, `--autocross`, `--skill=N`, `--skip-lap`, `--lap-only` |
| `wheel_layout_test` | Pedals, buttons and rotation of the G29 and SideWinder layouts, with a simulated wheel |
| `hall_test` | Ranking, separate tables, saving, initials entry |
| `rival_test` | RACE mode: grid, reset, replay, bumps, then a whole race. `--harddrivin`, `--littleramp`, `--steppingstones`, `--autocross`, `--superstunt`, `--seed=N`, `--difficulty=N`, `--skip-race`, `--race-only` |
| `finish_crash_test` | Crashes around the finish line, wrecks at the respawn point |
| `harddrivin_test` | Circuit selection; dimensions, continuous road, fork, respawn of the Hard Drivin' circuit |
| `little_ramp_test` | Little Ramp: dimensions, continuous road, both jumps from the respawn points, gravity, falling off |
| `stepping_stones_test` | The same checks on Stepping Stones |
| `autocross_test` | Autocross: dimensions, order of the checkpoints, continuous and clear road, respawn points |
| `super_stunt_test` | The same checks on Super Stunt, then each stunt driven from its respawn point |
| `stunt_test` | Prints survival of the stunts by speed (no pass/fail); `--harddrivin`, `--littleramp`, `--steppingstones`, `--superstunt` for those circuits |
| `race_test` | Autopilot drives a whole race; `--no-traffic` for a clean baseline; `--speed` / `--stunt` for the Hard Drivin' routes, `--littleramp`, `--steppingstones`, `--autocross`, `--superstunt` |
| `network_test` | Network games between two processes: search, lobby, ghosts, collisions, results, late arrival. **Real time: no `--fixed-fps`**; uses the real ports, so one at a time |
| `reverse_test` | A circuit in REVERSE: centreline, road, fork, each stunt from its respawn point, a whole lap; without argument, also the choice on the screens. `--harddrivin`, `--littleramp`, `--steppingstones`, `--autocross`, `--superstunt` |
| `cow_test` | The cow in front of each barn: standing on the ground, off the road, moos when hit but not in the replay |
| `touch_test` | Fingers on the screen: menus, pedals, steering, tilt, stick gearbox, initials. **Needs `--touch`**, no gamepad; `--out=DIR` saves pictures |
| `signs_test` | Speeds on the road signs of every circuit in both units |
| `replay_sync_test` | "PWNED" word against the impact. **Real time: no `--fixed-fps`**; also run with `--short` |
| `screenshots` | Saves pictures of the landmarks (`--out=DIR`, `--crash` for the replay, `--harddrivin`, `--littleramp`, `--steppingstones`, `--autocross`, `--superstunt`, `--race`). Needs a display |
| `artwork` | Not a test: draws the icons (`assets/icon/`) and the itch.io cover, `--out=DIR`. Needs a display |
| `wheel_check` | Hardware: **physically nudges the wheel**. No `--no-wheel` here |

- `race_test`, `rival_test`, `stunt_test` and `screenshots` also take `--reverse` (the landmarks of `screenshots` are those of the normal direction).
- Always pass `--no-wheel` in automated runs, otherwise the game grabs and moves the real wheel.
- `race_test` uses random traffic. The autopilot is a modest driver and sometimes runs out of
  time, so a `GAME_OVER` is not a regression by itself: run it a few times, or use `--no-traffic`.
- Set `main.settings.persistent = false` before adding `Main` to the tree, so that tests never
  overwrite the player's options, records or hall of fame.
- Set `main.settings.circuit` there too: tests must not depend on the last circuit played.
- To make traffic intangible in a test, set `vehicle.solid = false` (not the collision layers,
  which `TrafficVehicle` manages itself).
- A script with a parse error can make a test print errors forever: run `--import` first and cap
  the output.
- Screenshots without disturbing the desktop, with GPU rendering:
  `kwin_wayland --virtual --width 1280 --height 720 --no-lockscreen --socket wl-test &`, then
  `WAYLAND_DISPLAY=wl-test godot --display-driver wayland --audio-driver Dummy ...`; kill that kwin
  process afterwards.

## Architecture

`Main` (`scripts/main.gd`) builds everything in `_ready()` and runs the state machine:

    TITLE -> TRANSMISSION -> COUNTDOWN -> RACING -> FINISHED -> NAME_ENTRY -> HALL -> TITLE
                                           |  ^ \-> GAME_OVER (time up)
                                           v  |
                                       CRASHED -> REPLAY          HALL and TEXT_ENTRY also open from TITLE

| File | Role |
| --- | --- |
| `main.gd` | States, clock, checkpoints, respawn, menus (`_menu_items`, `_activate`, `_change_option`), cameras |
| `car.gd` | Player physics, both gearboxes, crash rules, force feedback computation |
| `controls.gd` | Merges wheel, gamepad and keyboard; `take(action)` for presses, `is_held(action)` |
| `circuits.gd` | List of the circuits and their names, `create(id)` |
| `harddrivin_track.gd`, `harddrivin_data.gd` | The arcade circuit (extends `Track`) and its road joints |
| `autocross_*.gd`, `super_stunt_*.gd` | The two circuits of Race Drivin' (extend `Track`): `_track` and `_data` |
| `stunt_car_track.gd` | Base of the Stunt Car Racer circuits (extends `Track`): road, gaps, walls |
| `little_ramp_*.gd`, `stepping_stones_*.gd` | Each of these circuits: `_track` (gaps, paces, zones, signs) and `_data` (road joints) |
| `track.gd` | Base class and original circuit: generates the road, its collision, the traffic path, `locate()`, respawn points |
| `traffic.gd`, `traffic_vehicle.gd` | 14 vehicles on rails, handed to the physics engine when hit |
| `rivals.gd`, `rival_driver.gd` | The seven opponents of the RACE mode: grid, ranking, recovery; their autopilot |
| `network.gd` | Network games: ENet session, roster, shared clock, search on the local network, ranking |
| `remote_car.gd`, `remote_cars.gd` | Cars driven on other machines: message format, extrapolation; their container |
| `network_menu.gd`, `text_entry.gd` | Menu pages of the network games; page to type a name or an address |
| `replay.gd` | Records the last seconds, plays them back from the side |
| `explosion.gd` | Fireball, wreckage, flames and smoke of the car in the replay |
| `autopilot.gd` | Drives the car seen in the aerial title view, the car after the finish, and the tests |
| `touch_controls.gd` | Fingers on a phone: steering, pedals, buttons over each screen |
| `hud.gd` | Dashboard, messages, menu drawing |
| `transmission_screen.gd`, `hall_screen.gd` | Full-screen black pages, drawn under the HUD |
| `windshield.gd` | Random glass cracks shown during `CRASHED` |
| `hall_of_fame.gd`, `settings.gd` | Saved data (`user://hall_of_fame.cfg`, `user://settings.cfg`) |
| `sfx.gd` | Synthesised sounds and `.ogg` playback |
| `scenery.gd`, `vehicle_models.gd`, `mesh_builder.gd` | Scenery, vehicles, flat-shaded mesh helper |

`World` (track, scenery, car, traffic) is pausable; `Main`, `Controls` and `Sfx` always process.

### Circuits

- `Main.load_circuit(id)` swaps `track`, `scenery` and `traffic` under `World`; each circuit is built
  once, when first needed. Never keep a reference to these three across a race start.
- `settings.circuit` is the choice, `track.id` what is loaded. Records and hall tables are per circuit;
  those of the original one keep their old names in the save files.
- Clock (`start_time`, `extensions`), respawn zones, autopilot limits and title camera belong to the track.

### REVERSE

- A reversed circuit is another circuit, whose id ends with `Circuits.REVERSE` ("harddrivin_reverse"): records, hall tables, network and rivals follow.
  `Circuits.IDS` are the normal ones, `all()` both. Compare `Circuits.base(track.id)`, or read `track.reversed`, `title(id)` for the name.
- `Circuits.create()` builds the circuit with `reversed` set, then calls `Track.turn_around()`: `_flip_lap` mirrors the centreline and the landmarks,
  `_set_reverse_landmarks` gives the checkpoints, zones, paces and signs, which have to be written for each circuit.
- The road is built in its normal direction: `_ready` swaps the fields of the lap (`LAP_FIELDS`, `_own_fields()`) with `_other_way` meanwhile.
  A new field that depends on the direction must be in one of these lists. `other_way(s)` converts a distance, both ways.
- START and FINISH trade places: `s = 0` is where the normal start line was. On Hard Drivin' the routes part where they used to merge, 24 m after the start.
- Geometry of the reverse direction only: `_reverse_ramps` (Stepping Stones: flat edges could not be jumped from) and the flare of the split loop.
- `hop_zones` make the autopilot aim far ahead over the four stones: with its usual aim, the corrections grow at each landing until it leaves the road.
- The choice is on the `reset` action (`Main._take_reverse`), also `back` on button B of the SideWinder.

### Road signs

- Speeds on the road signs are written in mph ("50 MPH", "70 MPH +", "SLOW 35"): `Scenery` converts them when
  `settings.metric` is set. `Main` passes the unit on when a circuit is loaded and when the option changes.

### Hard Drivin' circuit

- `harddrivin_circuit.md` documents the source data. `HardDrivinData` holds the joints in metres,
  recentred: x = Y - 1590, z = 1370 - X. The game does not need the ROM.
- Two routes, SPEED and STUNT. `use_route()` swaps all the centreline arrays and landmarks, so the rest
  of the code sees a single lap; missing landmarks are `Track.ABSENT`. Samples and distances match on
  both routes up to the fork, where `follow()` picks the branch the car is on.
- `s = 0` is the finish line, the race starts at `start_distance` (194 m), so the first lap is shorter.
- Joints are resampled every 2 m and smoothed. The loop is generated by `_loop_profile` (same height and
  place as the original, but a teardrop) and the road narrows there. The banking height is recomputed.
- `flags` tells `_road_segment` what to build. `_mark_openings` opens embankments over other roads,
  `_mark_overlaps` shares the road at the fork and the merge. The ground is cut along the underpasses.
- Traffic only runs on the speed route: rails cannot cross the open bridge.
- The smoothing (`HEIGHT_REACH`) decides whether the drop-off and the bridge are survivable: run
  `stunt_test -- --harddrivin` after touching it.

### Race Drivin' circuits

- `AutocrossData` and `SuperStuntData` hold the joints decoded from the segment tables of the arcade ROM (set `racedriv`, DSK board
  ROMs 4030 / 4031: 49 segments at 0xc078, 725 at 0x101c4, 64 bytes each). 40 units = 1 foot, so 131.2336 = 1 m;
  x = (Y - cy) / 131.2336, z = (cx - X) / 131.2336, centre (21000, 2900) and (-46000, -30800). The game does not need the ROM.
- As in the arcade, START stands after FINISH: `s = 0` is the finish line and the first lap is shorter. No traffic.
- Autocross is flat; cones are only visual, bales and barriers are solid and kept off the road.
- Super Stunt: `SuperStuntTrack` generates the split loop and the corkscrews at the size of the original, the rest comes from the joints.
  The mountain outlines are approximate; `super_stunt_test` checks that nothing of it crosses the road.
- `set_flight(car, s)`, called by `Main` and `Rivals` on every tick, holds the car on the stunts: gravity that carries it over the opening
  of the loop at any speed, `flight_up` (upside down there), `road_pull` on the launch hill and in the corkscrew. They are liberties:
  with plain physics the car leaves the 60° slopes and the corkscrew needs a lot of steering.
- A twisted quad is a 16 cm bump in its middle, on which the car scrapes: hence the strips of `_twisted_quad` in the corkscrew.
- The floor of the tunnel is round: use `lane_point()` and `place_frame()`, not `frame_at()`, for anything off the centre.
  Embankments stop at the surface of the mountain (`_ground_under`), otherwise they would cross the tunnel.
- `lane_zones` make the computer pass beside the wreck, `twisted_zones` make it steer by the road just ahead,
  `speed_zones` slow it down where a turn ends on a descent.
- Run `super_stunt_test`, `stunt_test -- --superstunt` and `rival_test -- --superstunt` after touching any of this.

### Stunt Car Racer circuits

- `LittleRampData` and `SteppingStonesData` hold the joints decoded from the Amiga disk of Stunt Car Racer, checked against the data of the
  open source remake (`stuntcarremake`). 30 units = 1 m, 120 for heights. The game does not need the disk.
- The geometry is the original's; the only liberty is `AIR_GRAVITY`: `Car.air_gravity` applies while no wheel touches
  the ground. `Main` restores full gravity below the road (`fall_limit`), so that falling off wrecks the car.
- Stepping Stones has less gravity and `air_steadiness`, which lines a flying car up with its path: without it the car dives and
  its nose hits the next stone. All four stones must be cleared at one speed: check the whole range with `stunt_test`.
- Over the gaps the centreline is a straight line from edge to edge, flagged `NO_ROAD`: `locate()`, the progress and
  the autopilot follow the flight. `_pit` builds the road at the bottom.
- `pace_zones` make the computer hold the right speed before a jump, whatever its own top speed.
- Respawn zones start far enough before each gap to reach its speed from a standstill: `little_ramp_test` and
  `stepping_stones_test` check it.
  Run it, `stunt_test -- --littleramp` and `rival_test -- --littleramp` (or `--steppingstones`) after touching the gravity or the paces.
- No traffic, as rails cannot cross the gaps: `traffic_count` is 0 and `traffic_frames` empty.

### Original track

- A figure-eight of about 2.7 km. The plan is a polyline with rounded corners (`corners` in
  `_build_centreline`), closed by the loop; then heights and banking are added.
- In lap order: start (red-roofed house, gas station), under the bridge, trapezoid jump, banked
  turn, bridge, loop, back to the start.
- Distances along the lap (`s`) start at the finish line. `locate(pos, hint)` only searches near
  the last index: this is what keeps the bridge crossing and the loop unambiguous.
- The loop is a geodesic (constant slant), so holding the wheel straight goes through it. It needs
  about 90 km/h. Skipping it stalls the progress and puts the car back before it.
  Falling out of it (`Main._fell_from_loop`) starts no countdown until the car is back on its wheels, so that the accident is seen.
- Traffic goes through the loop, both ways, without slowing down (`traffic_loop`).
- The banked turn needs its long blends (`BANK_BLEND`): shorter ones threw the car in the air.
- `curvature_at` is measured in plan view on purpose, so that slopes do not count as turns.
- After changing the layout, check `respawn_zones`, the checkpoints, `extensions`, and run
  `stunt_test` and `race_test`.

### Car

- `RigidBody3D` with four ray-cast suspensions and slip-angle tyres limited by a friction circle.
- Crashes: landing above `LANDING_LIMIT` (the jump wrecks the car from about 80 km/h), impact above
  `IMPACT_LIMIT`, traffic above `TRAFFIC_IMPACT_LIMIT`, or lying on the roof.
- `driver_override` replaces the driver. It also disables the stick gearbox, stalling and the car's
  force feedback.
- **AUTO - NO CLUTCH**: shifts alone, no clutch; braking at a standstill reverses. The lever must be in any of the four
  gears (all mean D); in N the car is in neutral and accelerating shows "PUT STICK ON D". Without a
  lever it is always in D. A missing lever looks like one in N: `Controls.has_shifter` is assumed true
  once the wheel reports, until a paddle is pressed.
- **STICK - MUST USE CLUTCH**: starts in neutral. Without the clutch, a gear is refused and grinds.
  The engine has its own inertia and is coupled by a progressive clutch (`CLUTCH_GRIPS`,
  `CLUTCH_OPEN`); it stalls below `STALL_RPM`. It restarts with the clutch down or in neutral.
- Keyboard help (`_key_help`, only while `Controls.keyboard_driving`): the front slip angle, the yaw rate and the drift are limited through the steering,
  and the pedals only get the grip left by the turn. Never for a wheel, a gamepad, `driver_override` or with the handbrake.
  Run `keyboard_test` on its three circuits after touching the tyres, the `KEY_` constants or the key rates of `Controls`.
- After a crash the engine is off in both modes (`cut_engine()`) and "TURN KEY TO START" shows. The
  race clock keeps running while restarting. Any `respawn()` does the same: manual reset, or being off the road
  for too long.

### Wheel and force feedback

- Godot only supports rumble, hence `addons/racing_wheel`: a dependency-free C GDExtension
  (class `RacingWheel`) using evdev on Linux (`device_linux.h`) and, on Windows, raw HID reports (`device_windows.h`) or
  DirectInput (`device_directinput.h`).
  `racing_wheel.c` holds what they share: force mixing and Godot binding. Both built libraries are x86_64: rebuild both after a change.
- `models` in `racing_wheel.c` lists the wheels: USB ids, rotation, force rate, access on Windows. `Controls.LAYOUTS` gives their
  pedals and buttons (default: `LOGITECH`). A new wheel needs both; never open an unknown one, its pedals could read as floored.
- SideWinder (045e:0034, standard USB PID): gas on axis 1, brake on 5, 240° (estimate), buttons 0-2 = A B C (right),
  3-5 = X Y Z (left), 6 / 7 = left / right paddle. No clutch pedal, lever nor D-pad: Y is the clutch, and buttons have a second action
  in the menus. It gets one force every 8 ms because its
  USB port takes one packet per 4 ms. DirectInput on Windows, opened without forces if exclusive access is refused.
- On Windows, no DirectInput for the Logitech wheels: its forces need exclusive access, which Godot's joystick code may hold. The commands are those
  of the kernel's `hid-lg4ff`, axes and buttons keep their evdev numbers. No G920 / G923 Xbox (HID++).
- The extension mixes and sends the force from its own thread at 250 Hz: physics ticks run in bursts,
  once per rendered frame, too coarse for vibrations and damping. The game only sets targets:
  `set_force`, `set_vibration(channel, Hz, amplitude)`, `set_damping`. They fade out when not
  refreshed (0.5 s for the force, 0.15 s for the rest), so set them on every tick.
- `Car._update_force_feedback`: torque from the front tyres (pneumatic trail that vanishes past peak
  grip, caster trail, uneven drag, bumps), soft-compressed, plus compensation of the wheel's gear
  friction. `_update_vibrations` fills the four channels (surface, tyres, engine, jolt). If the
  force feels too strong or weak, tune `FULL_TORQUE`; if it rattles when straight, lower
  `GEAR_FRICTION`.
- Force sign: positive pushes the wheel **right**. Verified on the real G29, whose evdev level is
  inverted (`FORCE_SIGN`).
- Until the wheel sends its first report the kernel shows 0 on every axis, which would read as all
  pedals floored: `has_report()` guards against it. Released pedals read their maximum.
- evdev axes: 0 steering, 1 clutch, 2 throttle, 5 brake. Buttons are counted from 0 in the code.
- The ignition key is the Enter button inside the red dial, "button 24" for the user (index 23).
  Index 24 (PS) is accepted too, in case of a numbering mix-up. Cross only validates menus.
- Gamepad: `Car._update_rumble` sets the two motors through `Controls.set_rumble`, on `active_pad` only (the last one that drove).
- `Main._set_state` calls `Controls.release_wheel()` (force, vibrations, damping), so none carries over to the next screen. A state that wants
  force (transmission centring, initials notches) sets it on each physics tick.

### Web build

- `WebWheel` (`web_wheel.gd`) stands for `RacingWheel` in a browser, over `web_wheel.js` (WebHID, Logitech protocol). The force mixing is a copy
  of `racing_wheel.c`: change both. The wheel comes asynchronously, after CONNECT WHEEL (needs a key press or a click) or alone after a reload; the
  browser forgets a wheel without a serial number, like the G29, once it is unplugged or the browser closed.
- No threads, no GDExtension, Compatibility renderer, neither NETWORK GAME nor QUIT. `JavaScriptBridge.eval` turns booleans into ints: `== true` fails.

### Android build

- `Main.touch` and `Controls.touch` are null except on Android, in the browser of a phone, or with `--touch` on a computer. No wheel there: `addons/` is not exported.
- `TouchControls` only knows areas and fingers. `Main._update_touch` tells it the screen, `Controls` turns it into the usual state and actions.
  It is hidden while a gamepad is connected (`Controls.pad_connected`), but the menus still react to fingers.
- The shift and ignition buttons press the clutch, then act once it is down (`TOUCH_CLUTCHED`).
- Tilt steering reads the gravity sensor, which Android derives from the gyroscope: no drift. The sensors are enabled in `project.godot`.
- The Web build does the same in the browser of a phone (`WebPhone`, `web_phone.js`): it adds the tilt sensor, the full screen in landscape
  on the first touch, and a notice in portrait. Vibrations there have no strength, only a length. Never tested on an iPhone.
- Options are names (`Main._options`), as the pages differ on a phone: CONTROLS holds those about driving, with the vibration of the phone.
- The release APK needs a key: `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` and `_PASSWORD`. Raise `version/code` at each release.
  Exporting restarts the adb server.

### Crash and replay

- Crash -> `CRASHED` (1.3 s still recorded, driver view with a cracked windshield, no text) -> `REPLAY` -> respawn with the engine off. The clock is
  stopped from the crash to the end of the replay.
- `instant-replay.ogg` plays during the replay. A random `pwnedN.ogg` starts one second later (`Replay.LEAD_IN`), and the replay begins just early enough for the shouted,
  saturated word "PWNED" to land exactly on the impact; its time in each file is in `Sfx.PWNED_WORD`.
  Any new or edited file needs its value measured.
- `_barn` puts a solid cow in front of each barn (`Scenery.farm_cows`), the herds are only visual. `Car.cow_hit` plays `moo.mp3`, live only:
  `_start_replay` cuts it.
- At the impact of the replay (never in the live crash) the car explodes and burns until the end. `Replay`
  steps `Explosion` itself, in real time; `Car.set_burnt` blackens the paint. `Replay.stop()` puts it all out.
- While the announcer speaks, the replay is eased towards the audio clock. If there is too little
  footage before the crash, the first frame is held.

### Race against rivals

- `Main.mode` is `TIME_TRIAL` or `RACE`. A race has no clock, traffic, records, nor initials: `_set_rivals` swaps the traffic
  (`Traffic.set_present`) for the `Rivals` node, which is only in the tree during races.
- Rivals are real `Car`s driven by `RivalDriver` (an `Autopilot` that overtakes). They crash, and come back after `WRECK_TIME`.
- They have their own `Track` instances, one per route, never in the tree: `use_route()` on the shared one would swap
  the arrays under them. Each rival picks a route at random on every lap. `race_distance` makes routes comparable.
- `hold()` freezes them during the replay only. During `CRASHED` and while the player turns the key, they go on.
- A car put back on the road is a ghost for the other cars until it is moving and alone (`_make_ghost`).
- Difficulty: five levels, a line each in `TOP_SPEEDS`, `SKILLS` (cornering), `ELASTIC_MAX` (they ease off ahead of the player, push behind) and
  `TUNINGS` (grip and engine of their cars, levels 4 and 5). Level 3 is the original balance. Circuits with `pace_zones` get neither more top speed
  nor faster corners from it. In a network game only the host's `net_difficulty` counts.
  Above `SKILL_MAX` they slide off the road. About two wrecks per race on Hard Drivin' is normal.
- Between racing cars only the closing speed counts (`CAR_IMPACT_LIMIT`): rubbing is allowed.
- Cars are on collision layer 2, like traffic: suspension rays (mask 1) must not land on another car.

### Network games

- `net.active()` is the switch: `Main.mode` keeps its meaning. Every machine simulates its own car only (the host its bots too), so
  steering never waits. The host owns the session (`_publish` sends it whole at each change); clients send reports (`_ready_up`, `_lap`...).
- `net.clock` is shared by all, in seconds: start, end, race and lap times all come from it. It advances with the physics ticks and drifts
  towards real time, as ticks run in bursts. Never use it with `--fixed-fps`.
- `RemoteCar` shows a car where it is *now*: the last state (30 per second, `encode()`) carried forward to `net.clock`. It is steered by its
  velocity, so that it pushes and is pushed. Its layer (4) keeps remote cars from touching each other. Each machine decides about the crashes of its own cars.
- TIME TRIAL: transparent cars without collisions, no traffic, laps from the finish line (`_first_line()`), neither records nor hall of fame.
- RACE: `Rivals` is in the tree on every machine, for the ghosts and `race_distance`, but only has a `field` on the host. Remote cars are its `guests`.
  Bots have ids -1, -2... in `net.roster`. The ranking is `net.standings()`.
- No replay: `CRASHED` goes straight to `respawn()`. Never pause the tree: `Car.hands_off` lets the car coast behind the menus.
- Raise `Network.PROTOCOL` whenever a message or `RemoteCar.encode()` changes. Data from the network is checked and names are cleaned (`clean_name`).

### Retro frame rate

- `settings.frame_rate` picks a rate in `Settings.FRAME_RATES` (estimates, no documented figure). `Main._pace_picture`
  toggles `RenderingServer.render_loop_enabled`, so the last picture stays on screen while the game loop goes on.
  Godot still draws offscreen then, hence the viewport update mode. `frame_post_draw` and `get_frames_drawn()` count
  those loops too: to measure the real rate, count the `wl_surface` commits with `WAYLAND_DEBUG=1`.
- Never do this with `Engine.max_fps`: physics, controls and force feedback would run in bursts. It is only set
  to `RETRO_LOOP_RATE` because skipped pictures no longer wait for vsync. Menus are always smooth.

### Game rules

- TIME TRIAL: start with `track.start_time` seconds, plus `track.extensions` at the checkpoints and the finish line.
- `KONAMI_CODE` on TIME TRIAL sets `infinite_time` until the title screen: no clock and no time bonus (`credit.ogg` then plays as
  `Sfx.CREDIT_TUNE`), but records and hall of
  fame still count, as they rank the race time.
- Hall of fame (TIME TRIAL only): ten entries per table, one table for AUTO and one for STICK on each circuit, in each direction. Finished races only,
  ranked by time, score breaking ties. After the initials the tables are shown, then the main menu.
- `credit.ogg` plays on TIME TRIAL, RACE and RACE AGAIN. The transmission (steering) and the
  circuit (up / down, REVERSE with the reset button) are chosen on their own screen (10 s limit), never in the options. RESTART RACE keeps the current one.

## Traps already met

- Moving a frozen kinematic body **sweeps** it instead of teleporting it: relocated traffic must stay
  a ghost for a few ticks (`GHOST_TICKS`), or it hits the respawning car.
- A crash can happen before any replay frame is recorded: `mark_crash` adds one, otherwise the game
  stays stuck in `CRASHED`.
- `-a.basis.z.method()` negates the *result* of the method: use parentheses or a variable.
- Setting `stream` on an `AudioStreamPlayer` stops it: sounds that must not be cut (credit, jingle,
  pwned) have their own player.
- Vehicle visuals are top-level nodes interpolated by hand, because the replay poses them itself.
- Opening and closing every `/dev/input/event*` takes about 170 ms, so `open_wheel` identifies devices
  through sysfs and only opens a real wheel. It is searched once, at startup: no hotplug, on purpose.
- The camera uses an off-centre frustum (`_set_lens`) to centre the view above the dashboard.

## Not verified on real hardware

The Windows DLL has never run on a real Windows. Under Wine it drives the G29 like the Linux build (steering, force sign and
strength, LEDs); buttons, moving pedals and unplugging were not checked. Wine must expose the wheel as raw HID: access to its
`/dev/hidraw*` (lost when it is plugged in again), and under `HKLM\System\CurrentControlSet\Services\winebus`, `Enable SDL` = 0, `DisableInput` = 1,
`EnableHidraw` (REG_MULTI_SZ) = `046D:C24F`. The SideWinder works there through DirectInput with the defaults of Wine, even with
the game window open; only its steering, forces and resting pedals were checked in the game, its button numbers through evdev.

In a browser, connection, resting axes and one push were checked on the real G29 (Chromium, Linux); buttons and driving only with a simulated WebHID device.

These were only tested with simulated input or silent audio: force feedback feel while driving,
pedal axis assignment, button numbers, H-pattern shifter, when the shift LEDs light up, clutch bite point, initials
notches, and the balance of all sounds by ear. Network games were only tested between two processes of one machine. Ask the user before assuming they are right.
