class_name Circuits
extends RefCounted
## The circuits a race can be run on, in the order of the selection screen.

const PWNED := "pwned"
const HARD_DRIVIN := "harddrivin"
const IDS: Array[String] = [PWNED, HARD_DRIVIN]
const TITLES := { PWNED: "PWNED RACIN'", HARD_DRIVIN: "HARD DRIVIN'" }


static func create(id: String) -> Track:
	return HardDrivinTrack.new() if id == HARD_DRIVIN else Track.new()


## The circuit `change` places further in the list, wrapping around.
static func next(id: String, change: int) -> String:
	return IDS[posmod(IDS.find(id) + change, IDS.size())]
