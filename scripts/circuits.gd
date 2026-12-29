class_name Circuits
extends RefCounted
## The circuits a race can be run on, in the order of the selection screen.

const PWNED := "pwned"
const HARD_DRIVIN := "harddrivin"
const LITTLE_RAMP := "littleramp"
const IDS: Array[String] = [PWNED, HARD_DRIVIN, LITTLE_RAMP]
const TITLES := { PWNED: "PWNED RACIN'", HARD_DRIVIN: "HARD DRIVIN'", LITTLE_RAMP: "LITTLE RAMP" }


static func create(id: String) -> Track:
	match id:
		HARD_DRIVIN:
			return HardDrivinTrack.new()
		LITTLE_RAMP:
			return LittleRampTrack.new()
	return Track.new()


## The circuit `change` places further in the list, wrapping around.
static func next(id: String, change: int) -> String:
	return IDS[posmod(IDS.find(id) + change, IDS.size())]
