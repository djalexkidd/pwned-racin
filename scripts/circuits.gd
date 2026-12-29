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


static func create(id: String) -> Track:
	match id:
		HARD_DRIVIN:
			return HardDrivinTrack.new()
		AUTOCROSS:
			return AutocrossTrack.new()
		SUPER_STUNT:
			return SuperStuntTrack.new()
		LITTLE_RAMP:
			return LittleRampTrack.new()
		STEPPING_STONES:
			return SteppingStonesTrack.new()
	return Track.new()


## The circuit `change` places further in the list, wrapping around.
static func next(id: String, change: int) -> String:
	return IDS[posmod(IDS.find(id) + change, IDS.size())]
