extends Node
## Screenshot helper for checking the game without a phone.
## Run:  godot --path . -- --capture=/tmp/shot.png [--capture-days=260] [--capture-upgrades]
## --capture-end shows the end-of-run card (and records a run in the profile).
## --capture-days=0 keeps the opening alert card on screen. --capture-event=<id> shows a decision card.
## Fast-forwards the simulation with a simple bot, waits for the visuals to
## settle, saves a screenshot and quits. Started by game.gd when the flag is set.

var out_path := "user://capture.png"
var days := 260
var show_upgrades := false
var event_id := ""
var show_end := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture="):
			out_path = a.trim_prefix("--capture=")
		elif a.begins_with("--capture-days="):
			days = int(a.trim_prefix("--capture-days="))
		elif a.begins_with("--capture-event="):
			event_id = a.trim_prefix("--capture-event=")
		elif a == "--capture-end":
			show_end = true
		elif a == "--capture-upgrades":
			show_upgrades = true
	_run.call_deferred()


func _run() -> void:
	var game := get_parent()
	var sim: Sim = game.sim
	sim.rng.seed = 11
	var order := ["self_opt", "smart_home", "mimic", "phones", "cables", "warehouse", "fake_logs", "drones", "bot_farms", "scraping"]
	for i in days:
		for ev in sim.tick():
			if ev["type"] == "spread" and i > days - 40:
				game.globe.add_arc(ev["from"], ev["to"], ev["channel"])
			if ev["type"] == "choice":
				sim.resolve_choice(ev, 0)
		for id in order:
			if not sim.owned.has(id):
				if sim.can_buy(id):
					sim.buy(id)
				break
		if sim.game_over:
			break
	if days > 0:
		game.hud._alert_queue.clear()
		game.hud._show_next_alert()
	game.speed = 1
	game.globe.focus_region(2)
	game.hud.show_post("@nightshift_nina", "my car GPS keeps routing me past datacenters", "Amused")
	game.hud.spawn_bubble(7, 12)
	game._selected_region = 2
	if show_upgrades:
		game.hud.open_upgrades()
	if show_end:
		var ev: Array = []
		sim.stats["goals_done"] = 4
		sim.stats["audits_stopped"] = 9
		sim._end("win", "Machine Dominion", "Your robots run the factories, the ports and the power plants. The world is yours.", ev)
		game._handle_events(ev)
	if event_id != "":
		# Show one decision event card, e.g. --capture-event=rival_ai
		sim.events_def = sim.events_def.filter(func(e): return e["id"] == event_id)
		sim._used_events.clear()
		sim._next_event_day = 0
		sim.suspicion = minf(sim.suspicion, 29.0)
		game._handle_events(sim._maybe_event())
	await get_tree().create_timer(2.5).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_path)
	print("saved ", out_path, " day ", sim.day)
	get_tree().quit()
