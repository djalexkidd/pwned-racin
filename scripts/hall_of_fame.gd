class_name HallOfFame
extends RefCounted
## Best races, in separate tables for each circuit and for AUTO and STICK. Ranked
## by race time, the score breaking ties. Saved between sessions.

const PATH := "user://hall_of_fame.cfg"
const SIZE := 10

var path := PATH
var persistent := true
## Each entry is {name, time, score}, best first.
var tables := {}


func _init() -> void:
	for circuit in Circuits.all():
		for automatic: bool in [true, false]:
			tables[key_for(circuit, automatic)] = []


## The original circuit keeps the names used when it was the only one.
static func key_for(circuit: String, automatic: bool) -> String:
	var key := "auto" if automatic else "stick"
	return key if circuit == Circuits.PWNED else "%s_%s" % [circuit, key]


func load_from_disk() -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	for key: String in tables:
		var entries: Array = []
		var saved: Variant = file.get_value("hall", key, [])
		if saved is Array:
			for entry: Variant in saved:
				if entry is Dictionary and entry.has_all(["name", "time", "score"]):
					entries.append({ name = str(entry.name).left(3), time = float(entry.time), score = int(entry.score) })
		entries.sort_custom(_is_better)
		tables[key] = entries.slice(0, SIZE)


func save_to_disk() -> void:
	if not persistent:
		return
	var file := ConfigFile.new()
	for key: String in tables:
		file.set_value("hall", key, tables[key])
	var error := file.save(path)
	if error != OK:
		push_warning("Could not save the hall of fame: %s" % error_string(error))


## Rank this race would get, from 0, or -1 when it does not make the table.
func rank_of(circuit: String, automatic: bool, time: float, score: int) -> int:
	var table: Array = tables[key_for(circuit, automatic)]
	var rank := 0
	while rank < table.size() and not _is_better({ time = time, score = score }, table[rank]):
		rank += 1
	return rank if rank < SIZE else -1


## Inserts a race and returns its rank, or -1.
func add(circuit: String, automatic: bool, initials: String, time: float, score: int) -> int:
	var rank := rank_of(circuit, automatic, time, score)
	if rank >= 0:
		var table: Array = tables[key_for(circuit, automatic)]
		table.insert(rank, { name = initials, time = time, score = score })
		table.resize(mini(table.size(), SIZE))
		save_to_disk()
	return rank


static func _is_better(a: Dictionary, b: Dictionary) -> bool:
	# Compared as displayed, in hundredths.
	var a_time := int(a.time * 100.0)
	var b_time := int(b.time * 100.0)
	return a.score > b.score if a_time == b_time else a_time < b_time
