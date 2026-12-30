class_name Circuits
extends RefCounted
## The circuits a race can be run on, in the order of the selection screen.

const PWNED := "pwned"
const HARD_DRIVIN := "harddrivin"
const LITTLE_RAMP := "littleramp"
const STEPPING_STONES := "steppingstones"
const AUTOCROSS := "autocross"
const SUPER_STUNT := "superstunt"
const IDS: Array[String] = [PWNED, HARD_DRIVIN, AUTOCROSS, SUPER_STUNT, LITTLE_RAMP, STEPPING_STONES]
const TITLES := {
	PWNED: "PWNED RACIN'", HARD_DRIVIN: "HARD DRIVIN'", LITTLE_RAMP: "LITTLE RAMP", STEPPING_STONES: "STEPPING STONES",
	AUTOCROSS: "AUTOCROSS TRACK", SUPER_STUNT: "SUPER STUNT TRACK",
}


## Ends the id of a circuit driven the other way round. It counts as another circuit, with its own records.
const REVERSE := "_reverse"


static func create(id: String) -> Track:
	var backwards := is_reverse(id)
	var track: Track
	match base(id):
		HARD_DRIVIN:
			track = HardDrivinTrack.new(backwards)
		AUTOCROSS:
			track = AutocrossTrack.new(backwards)
		SUPER_STUNT:
			track = SuperStuntTrack.new(backwards)
		LITTLE_RAMP:
			track = LittleRampTrack.new(backwards)
		STEPPING_STONES:
			track = SteppingStonesTrack.new(backwards)
		_:
			track = Track.new(backwards)
	if backwards:
		track.turn_around()
	return track


## The circuit `change` places further in the list, wrapping around, in the same direction.
static func next(id: String, change: int) -> String:
	var found := IDS[posmod(IDS.find(base(id)) + change, IDS.size())]
	return found + REVERSE if is_reverse(id) else found


static func is_reverse(id: String) -> bool:
	return id.ends_with(REVERSE)


## The circuit in its normal direction, one of IDS.
static func base(id: String) -> String:
	return id.trim_suffix(REVERSE)


## The same circuit in the other direction.
static func turned(id: String) -> String:
	return base(id) if is_reverse(id) else id + REVERSE


static func exists(id: Variant) -> bool:
	return id is String and base(id) in IDS


## Every circuit in both directions.
static func all() -> Array[String]:
	var out := IDS.duplicate()
	for id in IDS:
		out.append(turned(id))
	return out


static func title(id: String) -> String:
	return TITLES[base(id)] + (" REVERSE" if is_reverse(id) else "")
