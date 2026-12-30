class_name NetworkMenu
extends RefCounted
## Pages of the main menu about the network games: contents, options and what each line does.

const TITLES := { "network": "NETWORK GAME", "host": "HOST A GAME", "join": "JOIN A GAME", "connecting": "", "notice": "" }
const MINUTES: Array[int] = [1, 2, 3, 5, 10, 15, 20, 30, 60]
const COLOR_LINE := 1

var settings: Settings
var net: Network
## What went wrong, or who is being called: the title of its page.
var notice := ""
## Where "connect" leads.
var target := ""


func has(page: String) -> bool:
	return TITLES.has(page)


func title(page: String) -> String:
	return notice if TITLES[page] == "" else TITLES[page]


func items(page: String) -> Array[String]:
	match page:
		"network":
			return [
				"PLAYER NAME: %s" % settings.player_name,
				"< CAR COLOR: %s >" % VehicleModels.CAR_COLORS[settings.car_color][0],
				"HOST A GAME", "JOIN A GAME", "BACK",
			]
		"host":
			if settings.net_race:
				return ["< MODE: RACE >", "< BOTS: %d >" % settings.net_bots,
						"< BOT DIFFICULTY: %d / %d >" % [settings.net_difficulty, Rivals.LEVELS], "OPEN THE GAME", "BACK"]
			return ["< MODE: TIME TRIAL >", "< DURATION: %d MIN >" % settings.net_minutes, "OPEN THE GAME", "BACK"]
		"join":
			var out: Array[String] = []
			for game: Dictionary in net.games.values():
				var state := "%d/%d" % [game.players, Network.MAX_CARS] if game.open else "CLOSED"
				out.append("%s - %s - %s - %s" % [game.name, "RACE" if game.race else "TIME TRIAL", Circuits.TITLES[game.circuit], state])
			if out.is_empty():
				out.append("SEARCHING...")
			out.append_array(["ENTER IP ADDRESS", "BACK"])
			return out
		"connecting":
			return ["CANCEL"]
	return ["OK"]


## Colours to show beside the lines.
func samples(page: String) -> Dictionary:
	return { COLOR_LINE: VehicleModels.car_color(settings.car_color) } if page == "network" else {}


## Left or right on a line. Returns true when that changed something.
func change(page: String, index: int, by: int) -> bool:
	if page == "network" and index == COLOR_LINE:
		settings.car_color = posmod(settings.car_color + by, VehicleModels.CAR_COLORS.size())
		return true
	if page != "host" or index >= _host_options():
		return false
	if index == 0:
		settings.net_race = not settings.net_race
	elif index == 2:
		settings.net_difficulty = wrapi(settings.net_difficulty + by, 1, Rivals.LEVELS + 1)
	elif settings.net_race:
		settings.net_bots = posmod(settings.net_bots + by, Network.MAX_CARS - 1) # Room for two players.
	else:
		settings.net_minutes = MINUTES[posmod(maxi(MINUTES.find(settings.net_minutes), 0) + by, MINUTES.size())]
	return true


## Lines of the "host" page before OPEN THE GAME: bots have one more.
func _host_options() -> int:
	return 3 if settings.net_race else 2


## Page that a line opens, or one of the actions "name", "address", "open" and "connect", or "".
func accept(page: String, index: int) -> String:
	match page:
		"network":
			return ["name", "", "host", "join", "main"][index]
		"host":
			return ["open", "network"][index - _host_options()] if index >= _host_options() else ""
		"join":
			var games := net.games.values()
			var after := index - maxi(games.size(), 1)
			if after >= 0:
				return ["address", "network"][after]
			if games.is_empty():
				return ""
			target = games[index].address
			return "connect"
	return back(page)


func back(page: String) -> String:
	match page:
		"network":
			return "main"
		"connecting":
			return "join"
	return "network"
