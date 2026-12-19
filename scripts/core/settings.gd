extends RefCounted
## The player's settings (CONFIGURAÇÕES, scripts/settings_panel.gd, from the main menu and the
## pause): the volumes, the mouse's sensitivity, the screen shake, full screen and the keys. Kept in
## user://settings.cfg beside the language (scripts/lang.gd). Tests never load it, so they always
## play the defaults. The admin panel's volumes and shake (scripts/admin.gd) go on top of these.
const PATH := "user://settings.cfg"
const MUSIC_BUS := "Music"
const DEFAULTS := {
	"master":100.0,"music":100.0,"sfx":100.0,
	"sensitivity":1.0,    # 1.0: the system's own cursor; any other value moves the game's aim itself
	"shake":100.0,
	"fullscreen":false,
}
## The keys that can be changed, with the fixed second key each keeps (arrows, Q).
const ACTIONS := ["up","down","left","right","sprint","switch","reload"]
const KEYS := {"up":KEY_W,"down":KEY_S,"left":KEY_A,"right":KEY_D,"sprint":KEY_SHIFT,"switch":KEY_F,"reload":KEY_R}
const SECOND := {"up":KEY_UP,"down":KEY_DOWN,"left":KEY_LEFT,"right":KEY_RIGHT}
## Keys the game keeps for itself: they cannot be given to an action.
const RESERVED := [KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER,KEY_G,KEY_F1,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_Q]
static var values := DEFAULTS.duplicate()
static var keys := KEYS.duplicate()

static func num(key: String) -> float:
	return float(values.get(key,DEFAULTS[key]))

static func on(key: String) -> bool:
	return bool(values.get(key,DEFAULTS[key]))

static func set_value(key: String,value) -> void:
	values[key] = value
	apply()
	save()

static func key(action: String) -> int:
	return int(keys.get(action,KEYS[action]))

## True while the action's key (or its fixed second key) is held.
static func held(action: String) -> bool:
	if Input.is_physical_key_pressed(key(action)): return true
	return SECOND.has(action) and Input.is_physical_key_pressed(SECOND[action])

## Gives an action a new key; a key another action had is swapped over to it. False for a reserved key.
static func bind(action: String,code: int) -> bool:
	if code in RESERVED or code == KEY_NONE: return false
	for other in ACTIONS:
		if other != action and key(other) == code: keys[other] = key(action)
	keys[action] = code
	save()
	return true

static func key_name(action: String) -> String:
	var code := key(action)
	return "SHIFT" if code == KEY_SHIFT else OS.get_keycode_string(code).to_upper()

static func reset() -> void:
	values = DEFAULTS.duplicate()
	keys = KEYS.duplicate()
	apply()
	save()

## Real launches only: what was set the last time.
static func load_saved() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) == OK:
		for name in DEFAULTS:
			var value = config.get_value("settings",name,DEFAULTS[name])
			if typeof(value) in [TYPE_INT,TYPE_FLOAT] and typeof(DEFAULTS[name]) == TYPE_FLOAT: value = float(value)
			if typeof(value) == typeof(DEFAULTS[name]): values[name] = value
		for action in ACTIONS:
			var code = config.get_value("keys",action,KEYS[action])
			if typeof(code) == TYPE_INT and not code in RESERVED: keys[action] = code
	apply()

static func save() -> void:
	var config := ConfigFile.new()
	config.load(PATH)   # keeps the language (scripts/lang.gd) in the same file
	for name in values: config.set_value("settings",name,values[name])
	for action in ACTIONS: config.set_value("keys",action,key(action))
	config.save(PATH)

## The volumes go to the buses (the admin panel's on top, scripts/admin.gd), full screen to the window.
static func apply() -> void:
	var Admin = load("res://scripts/core/admin.gd")
	Admin.apply()
	AudioServer.set_bus_volume_db(music_bus(),Admin.music_db())
	if DisplayServer.get_name() != "headless":
		var full := on("fullscreen")
		var mode := DisplayServer.window_get_mode()
		if full and mode != DisplayServer.WINDOW_MODE_FULLSCREEN: DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		elif not full and mode == DisplayServer.WINDOW_MODE_FULLSCREEN: DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

## A volume as a fraction, for the admin panel's levels to multiply.
static func volume(name: String) -> float:
	return num(name)/100.0

## The music's bus, made on first use (the night's music and the menu theme play on it).
static func music_bus() -> int:
	var index := AudioServer.get_bus_index(MUSIC_BUS)
	if index < 0:
		AudioServer.add_bus()
		index = AudioServer.bus_count-1
		AudioServer.set_bus_name(index,MUSIC_BUS)
		AudioServer.set_bus_send(index,"Master")
	return index
