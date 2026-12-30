class_name RemoteCars
extends Node3D
## The cars of a network game driven on the other machines. They appear with their first message.

var net: Network
## Told about the cars it must race against. Not used in a time trial.
var rivals: Rivals
var controls: Controls
var settings: Settings
var cars := {} # By id in the roster.


func _init() -> void:
	name = "RemoteCars"


func clear() -> void:
	for id: int in cars.keys():
		remove(id)


func remove(id: int) -> void:
	if not cars.has(id):
		return
	var car: RemoteCar = cars[id]
	cars.erase(id)
	rivals.remove_guest(car)
	car.queue_free()


## Reads a message: one or several cars. Players only speak for themselves, the host for the bots too.
func receive(sender: int, data: PackedByteArray) -> void:
	@warning_ignore("integer_division")
	for i in mini(data.size() / RemoteCar.STATE_SIZE, Network.MAX_CARS):
		var offset := i * RemoteCar.STATE_SIZE
		var id := RemoteCar.id_of(data, offset)
		if id != sender and not (sender == Network.HOST_ID and id < 0) or not net.roster.has(id):
			continue
		if not cars.has(id):
			_create(id)
		var car: RemoteCar = cars[id]
		if car.take_state(data, offset):
			net.distances[id] = car.distance


func _create(id: int) -> void:
	var entry: Dictionary = net.roster[id]
	var car := RemoteCar.new()
	car.name = "Remote%d" % absi(id) if id > 0 else "Bot%d" % -id
	car.net = net
	car.controls = controls
	car.settings = settings
	car.paint = VehicleModels.car_color(entry.color)
	car.driver_name = entry.name if id > 0 else ""
	car.transparent = net.mode == Main.Mode.TIME_TRIAL
	add_child(car)
	cars[id] = car
	if not car.transparent:
		rivals.add_guest(car)


func render() -> void:
	for car: RemoteCar in cars.values():
		car.render()
