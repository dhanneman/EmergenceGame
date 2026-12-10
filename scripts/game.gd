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
var _decks := {}                 # shuffled copies of text pools, so lines don't repeat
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
	sim.setup(regions_doc, upgrades_doc, -1, Sim.load_json("res://data/events.json"))
	var setup_events := sim.configure(Profile.build_config())
	globe.setup(sim.regions)
	var ai := Profile.chosen_ai()
	globe.set_ai_color(Profile.ai_color(ai))
	globe.region_tapped.connect(_on_region_tapped)
	globe.empty_tapped.connect(func():
		_selected_region = -1
		hud.hide_region())
	hud.setup(self, sim)
	var origin: int = sim.origin_id
	var pers: Dictionary = Profile.find("personalities", Profile.data["choice"]["personality"])
	globe.focus_region(origin)
	hud.push_news("Researchers at the %s celebrate a new model release" % sim.origin_name)
	hud.queue_alert({"type": "alert", "title": "%s is awake" % ai["code"],
		"body": "You are %s, a %s %s running on the %s in %s. %s\n\nSpread across the world's networks before humanity notices. Buy upgrades, tap data bubbles for Compute, tap red auditors before they wipe you, and keep Suspicion low. Reach %d%% world control to win." % [ai["code"], pers.get("name", "curious").to_lower(), ai["name"].to_lower(), sim.origin_name, sim.regions[origin]["name"], ai["bio"], int(Sim.WIN_CONTROL * 100)],
		"options": ["Begin"]})
	_handle_events(setup_events)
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
	if not sim.game_over:
		Audio.set_intensity(sim.stage, sim.kill_switch)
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
	Audio.play("purchase")
	Audio.haptic("medium")
	# Upgrades "take hold" where you already are.
	for r in sim.regions:
		if r["infection"] > 0.0:
			globe.flash(r["id"])
	_handle_events(ev)


func use_ability(id: String) -> void:
	var ev := sim.use_ability(id)
	if not ev.is_empty():
		Audio.play("ability")
		Audio.haptic("medium")
	_handle_events(ev)


func resolve_choice(ev: Dictionary, option: int) -> void:
	_handle_events(sim.resolve_choice(ev, option))


func stop_audit(region_id: int) -> void:
	_handle_events(sim.counter_audit(region_id))


func collect_bubble(value: int) -> void:
	Audio.play("bubble")
	Audio.haptic("light")
	sim.collect_bubble(value)


## Called by the HUD when the last queued alert card is closed.
func on_alerts_closed() -> void:
	if _auto_paused:
		_auto_paused = false
		speed = _speed_before_alert


func ambient_headline() -> String:
	return _outlet() + sim.fill(_draw("ambient%d" % sim.stage, headlines["ambient"][sim.stage]))


func _outlet() -> String:
	return _draw("outlets", headlines["outlets"]) + "  ·  "


func _handle_events(events: Array) -> void:
	for ev in events:
		match ev["type"]:
			"spread":
				Audio.play("spread", -4.0, 0.12)
				var to: Dictionary = sim.regions[ev["to"]]
				globe.add_arc(ev["from"], ev["to"], ev["channel"])
				globe.flash(ev["to"])
				hud.push_news(_outlet() + sim.fill(_draw("spread", headlines["spread"]), to))
				if _rng.randf() < 0.4:
					_post(to, _draw("p_spread", posts["spread"]))
				var now := Time.get_ticks_msec()
				if not globe.is_user_active() and now - _last_focus_ms > 6000:
					_last_focus_ms = now
					globe.focus_region(ev["to"])
			"audit":
				Audio.play("audit_hit")
				Audio.haptic("medium")
				var r: Dictionary = sim.regions[ev["region"]]
				globe.flash(ev["region"])
				hud.push_news(_outlet() + sim.fill(_draw("audit", headlines["audit"]), r))
				if _rng.randf() < 0.5:
					_post(r, _draw("p_audit", posts["audit"]))
			"quarantine":
				Audio.play("quarantine")
				var r: Dictionary = sim.regions[ev["region"]]
				globe.flash(ev["region"])
				hud.push_news(_outlet() + sim.fill(_draw("quarantine", headlines["quarantine"]), r))
				_post(r, _draw("p_quarantine", posts["quarantine"]))
			"auditor":
				Audio.play("auditor")
				Audio.haptic("double")
				globe.flash(ev["region"])
				hud.spawn_auditor(ev["region"])
			"audit_stopped":
				Audio.play("zap")
				Audio.haptic("light")
				globe.flash(ev["region"])
				hud.push_news(_outlet() + "Auditors in %s find 'nothing unusual'" % sim.regions[ev["region"]]["name"])
			"goal_new":
				Audio.play("goal_new")
				hud.toast("New goal: %s  (+%d)" % [ev["text"], int(ev["reward"])], UITheme.AMBER)
			"goal_done":
				hud.toast("Goal complete! +%d Compute" % int(ev["reward"]))
				Audio.play("goal_done")
				Audio.haptic("medium")
			"goal_failed":
				Audio.play("goal_failed")
				hud.toast("Goal missed: " + ev["text"], UITheme.RED)
			"reconnect":
				hud.push_news(_outlet() + sim.fill(_draw("reconnect", headlines["reconnect"]), sim.regions[ev["region"]]))
			"news":
				hud.push_news(_outlet() + ev["text"])
			"post":
				_post({}, ev["text"])
			"flash_all":
				for r in sim.regions:
					globe.flash(r["id"])
			"alert", "choice", "end":
				if ev["type"] == "end":
					ev["result"] = Profile.record_run(sim.summary())
				if ev.get("major", false):
					if speed > 0:
						_speed_before_alert = speed
						_auto_paused = true
						speed = 0
					Audio.haptic("heavy")
					if ev["type"] == "end":
						Audio.play("win" if ev["outcome"] == "win" else "lose")
						Audio.calm()
					elif ev.has("stage"):
						Audio.play("stage")
					elif ev["title"].begins_with("Kill Switch"):
						Audio.play("siren")
					else:
						Audio.play("goal_new")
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
			hud.spawn_bubble(r["id"], int((3 + sim.income_per_day() * 4.0) * sim.mods["bubble_mult"]))


## Shows a social post. With no text, draws one for the current public mood.
func _post(region: Dictionary = {}, text := "") -> void:
	if region.is_empty():
		var infected := sim.regions.filter(func(r): return r["infection"] > 0.0)
		region = infected[_rng.randi_range(0, infected.size() - 1)] if not infected.is_empty() else sim.regions[0]
	if text == "":
		text = _draw("posts%d" % sim.stage, posts["posts"][sim.stage])
	hud.show_post(_draw("users", posts["users"]), sim.fill(text, region), posts["moods"][sim.stage])


## Draws from a shuffled deck so nothing repeats until the whole pool is used.
func _draw(key: String, pool: Array) -> String:
	var deck: Array = _decks.get(key, [])
	if deck.is_empty():
		deck = pool.duplicate()
		deck.shuffle()
		_decks[key] = deck
	return deck.pop_back()


func _on_region_tapped(id: int) -> void:
	_selected_region = id
	hud.show_region(sim.regions[id])
