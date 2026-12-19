extends RefCounted
## The admin panel's switches (F1 in a night, scripts/admin_panel.gd): each beat of the game feel
## on or off and how strong, the volumes and the game's speed, to try the game with and without them
## before deciding what stays. Real launches keep them in user://admin.cfg; tests never load it, so
## they always play the defaults, which are the game as designed (the constants in scripts/main.gd).
const PATH := "user://admin.cfg"
const Settings = preload("res://scripts/core/settings.gd")
const SFX_BUS := "Sfx"
const DEFAULTS := {
	# Kill beat
	"kill_slowmo":true,"slowmo_every":false,"multi_window":.3,"slowmo_scale":.3,"slowmo_time":.4,"kill_zoom":true,"hit_stop":true,"kill_marks":true,
	# Last enemy down: the longer hold and the music dropping out
	"last_kill_drop":true,
	# Slow motion muffles the night's music
	"slowmo_muffle":true,
	# Death beat
	"death_slowmo":true,"death_time":2.0,"death_scale":.2,
	# Camera
	"shake":1.0,
	# Flow
	"walk_ins":true,"game_speed":1.0,
	# Volumes, in percent
	"master":100.0,"music":100.0,"sfx":100.0,
}
static var values := DEFAULTS.duplicate()

static func on(key: String) -> bool:
	return bool(values.get(key,DEFAULTS[key]))

static func num(key: String) -> float:
	return float(values.get(key,DEFAULTS[key]))

static func set_value(key: String,value) -> void:
	values[key] = value
	apply()

static func reset() -> void:
	values = DEFAULTS.duplicate()
	apply()

static func is_default(key: String) -> bool:
	return values.get(key) == DEFAULTS[key]

## Real launches only: what was set the last time.
static func load_saved() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		for key in DEFAULTS:
			var value = config.get_value("admin",key,DEFAULTS[key])
			if typeof(value) in [TYPE_INT,TYPE_FLOAT] and typeof(DEFAULTS[key]) == TYPE_FLOAT: value = float(value)
			if typeof(value) == typeof(DEFAULTS[key]): values[key] = value
	apply()

static func save() -> void:
	var config := ConfigFile.new()
	for key in values: config.set_value("admin",key,values[key])
	config.save(PATH)

## The volumes and the speed go straight to the engine; the rest is read where it is used.
static func apply() -> void:
	AudioServer.set_bus_volume_db(0,_db("master"))
	var sfx := sfx_bus()
	AudioServer.set_bus_volume_db(sfx,_db("sfx"))
	Engine.time_scale = num("game_speed")

## The night's music bus has its own level for the last kill's drop: this goes on top of it.
static func music_db() -> float:
	return _db("music")

static func _db(key: String) -> float:
	# The player's own volume (CONFIGURAÇÕES, scripts/settings.gd) under the admin panel's.
	return linear_to_db(maxf(num(key)/100.0*Settings.volume(key),.0001))

## The screen shake: the admin panel's strength times the player's.
static func shake() -> float:
	return num("shake")*Settings.num("shake")/100.0

## The sound effects' own bus, made on first use.
static func sfx_bus() -> int:
	var index := AudioServer.get_bus_index(SFX_BUS)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count-1
		AudioServer.set_bus_name(index,SFX_BUS)
		AudioServer.set_bus_send(index,"Master")
	return index
