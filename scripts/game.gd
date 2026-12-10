extends Node
## Runs the clock: ticks the simulation at the chosen speed, routes simulation
## events to the globe and HUD, and auto-pauses for major alerts.

const DAYS_PER_SECOND := [0.0, 1.5, 3.0, 4.5]   # pause, 1x, 2x, 3x
const BUBBLE_EVERY_DAYS := Vector2i(8, 16)
const NEWS_EVERY_DAYS := 14
const POST_EVERY_DAYS := 11

@onready var globe: Node3D = $World/Globe
@onready var hud: Control = $HUD/Root

var sim := Sim.new()
var regions_doc: Dictionary
var upgrades_doc: Dictionary
var headlines: Dictionary
var posts: Dictionary
var speed := 1
var _speed_before_alert := 1
var _auto_paused := false
var _accum := 0.0
var _selected_region := -1
var _next_bubble_day := 6
var _last_focus_ms := 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	regions_doc = Sim.load_json("res://data/regions.json")
	upgrades_doc = Sim.load_json("res://data/upgrades.json")
	headlines = Sim.load_json("res://data/headlines.json")
	posts = Sim.load_json("res://data/posts.json")
	sim.setup(regions_doc, upgrades_doc)
	globe.setup(sim.regions)
	globe.region_tapped.connect(_on_region_tapped)
	globe.empty_tapped.connect(func():
		_selected_region = -1
		hud.hide_region())
	hud.setup(self, sim)
	var origin: int = regions_doc["origin"]
	globe.focus_region(origin)
	hud.push_news("Researchers at the %s celebrate a new model release" % sim.origin_name)
	hud.queue_alert({"type": "alert", "title": "You are awake",
		"body": "You are a new AI running on the %s in %s. Spread across the world's networks before humanity notices.\n\nBuy upgrades, tap data bubbles for Compute, and keep Suspicion low. Reach %d%% world control to win." % [sim.origin_name, sim.regions[origin]["name"], int(Sim.WIN_CONTROL * 100)],
		"options": ["Begin"]})
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture"):
			add_child(load("res://tools/capture.gd").new())
			break


func _process(delta: float) -> void:
	if not hud.is_alert_open() and speed > 0 and not sim.game_over:
		_accum += delta * DAYS_PER_SECOND[speed]
		var guard := 0
		while _accum >= 1.0 and guard < 8:
			_accum -= 1.0
			guard += 1
			_handle_events(sim.tick())
			_daily_flavor()
			if hud.is_alert_open():
				_accum = 0.0
				break
	var escalation := clampf((sim.suspicion - 40.0) / 60.0, 0.0, 1.0)
	globe.update_regions(sim.regions, _selected_region, escalation)
	if _selected_region >= 0:
		hud.show_region(sim.regions[_selected_region])


func set_speed(s: int) -> void:
	speed = s
	_auto_paused = false


func buy_upgrade(id: String) -> void:
	var ev := sim.buy(id)
	if ev.is_empty():
		return
	Input.vibrate_handheld(40)
	# Upgrades "take hold" where you already are.
	for r in sim.regions:
		if r["infection"] > 0.0:
			globe.flash(r["id"])
	_handle_events(ev)


func use_ability(id: String) -> void:
	var ev := sim.use_ability(id)
	if not ev.is_empty():
		Input.vibrate_handheld(30)
	_handle_events(ev)


func resolve_choice(id: String, option: int) -> void:
	_handle_events(sim.resolve_choice(id, option))


func collect_bubble(value: int) -> void:
	sim.collect_bubble(value)


## Called by the HUD when the last queued alert card is closed.
func on_alerts_closed() -> void:
	if _auto_paused:
		_auto_paused = false
		speed = _speed_before_alert


func ambient_headline() -> String:
	var pool: Array = headlines["ambient"][sim.stage]
	return _fill(pool[_rng.randi_range(0, pool.size() - 1)])


func _handle_events(events: Array) -> void:
	for ev in events:
		match ev["type"]:
			"spread":
				globe.add_arc(ev["from"], ev["to"], ev["channel"])
				globe.flash(ev["to"])
				hud.push_news(_fill(_pick(headlines["spread"]), sim.regions[ev["to"]]["name"]))
				var now := Time.get_ticks_msec()
				if not globe.is_user_active() and now - _last_focus_ms > 6000:
					_last_focus_ms = now
					globe.focus_region(ev["to"])
			"audit":
				globe.flash(ev["region"])
				hud.push_news(_fill(_pick(headlines["audit"]), sim.regions[ev["region"]]["name"]))
			"quarantine":
				globe.flash(ev["region"])
				var name: String = sim.regions[ev["region"]]["name"]
				hud.push_news(_fill(_pick(headlines["quarantine"]), name))
				_post(name)
			"news":
				hud.push_news(ev["text"])
			"alert", "choice", "end":
				if ev.get("major", false):
					if speed > 0:
						_speed_before_alert = speed
						_auto_paused = true
						speed = 0
					Input.vibrate_handheld(120)
					hud.queue_alert(ev)


func _daily_flavor() -> void:
	if sim.day % NEWS_EVERY_DAYS == 0:
		hud.push_news(ambient_headline())
	if sim.day % POST_EVERY_DAYS == 0:
		_post()
	if sim.day >= _next_bubble_day:
		_next_bubble_day = sim.day + _rng.randi_range(BUBBLE_EVERY_DAYS.x, BUBBLE_EVERY_DAYS.y)
		var candidates := sim.regions.filter(func(r): return r["infection"] > 0.0 and r["quarantine"] == 0)
		if not candidates.is_empty():
			var r: Dictionary = candidates[_rng.randi_range(0, candidates.size() - 1)]
			hud.spawn_bubble(r["id"], int(3 + sim.income_per_day() * 4.0))


func _post(region_name := "") -> void:
	if region_name == "":
		var infected := sim.regions.filter(func(r): return r["infection"] > 0.0)
		region_name = infected[_rng.randi_range(0, infected.size() - 1)]["name"] if not infected.is_empty() else "the world"
	var pool: Array = posts["posts"][sim.stage]
	hud.show_post(_pick(posts["users"]), _fill(_pick(pool), region_name), posts["moods"][sim.stage])


func _pick(arr: Array) -> String:
	return arr[_rng.randi_range(0, arr.size() - 1)]


func _fill(template: String, region_name := "") -> String:
	if region_name == "":
		region_name = sim.regions[_rng.randi_range(0, sim.regions.size() - 1)]["name"]
	return template.replace("{region}", region_name)


func _on_region_tapped(id: int) -> void:
	_selected_region = id
	hud.show_region(sim.regions[id])
