class_name Sim
extends RefCounted
## The game rules, with no UI or rendering. One tick is one in-game day.
## The UI reads the public fields and listens for events returned by tick().
## tests/run_sim.gd drives this class headless to check balance.

const STAGE_NAMES := ["Unaware", "Curious", "Alarmed", "At war"]
const STAGE_THRESHOLDS := [25.0, 50.0, 75.0]
const WIN_CONTROL := 0.9

var rng := RandomNumberGenerator.new()
var regions: Array = []      # Array of Dictionaries, see _init_regions
var links: Array = []        # {a, b, channel}
var upgrades: Array = []     # upgrade definitions from data/upgrades.json
var tier_gate := {}          # tier -> upgrades needed from the tier below
var events_def: Array = []   # decision events from data/events.json
var owned := {}              # upgrade id -> true
var origin_name := ""

var day := 0
var compute := 8.0
var suspicion := 0.0
var stage := 0
var kill_switch := -1.0      # -1 = not started, then 0..100
var game_over := false
var outcome := ""            # "win" or "lose"
var ending := ""

var mods := {
	"growth_mult": 1.0, "spread_mult": 1.0, "suspicion_mult": 1.0, "income_mult": 1.0,
	"suspicion_decay": 0.0, "audit_resist": 0.0, "readiness_mult": 1.0, "killswitch_mult": 1.0,
	"robots": 0, "unlock_cable": 0, "unlock_satellite": 0, "quarantine_resist": 0,
	"cost_mult": 1.0, "bubble_mult": 1.0, "robot_mult": 1.0,
	"ability_blackout": 0, "ability_bury": 0, "orbital": 0, "superintel": 0,
}

var bury_days := 0           # days left of the Bury ability
var _ks_milestones := {}
var _used_events := {}
var _next_event_day := 40


func setup(regions_doc: Dictionary, upgrades_doc: Dictionary, seed_value: int = -1, events_doc: Dictionary = {}) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	origin_name = regions_doc.get("origin_name", "a lab")
	for r in regions_doc["regions"]:
		regions.append({
			"id": int(r["id"]), "name": r["name"], "lat": float(r["lat"]), "lon": float(r["lon"]),
			"connectivity": float(r["connectivity"]), "compute": float(r["compute"]),
			"automation": float(r["automation"]), "area": float(r.get("area", 10.0)),
			"city": r.get("city", r["name"]),
			"infection": 0.0, "readiness": 0.0, "quarantine": 0,
		})
	links = regions_doc["links"]
	upgrades = upgrades_doc["upgrades"]
	for k in upgrades_doc.get("tier_gate", {}):
		tier_gate[int(k)] = int(upgrades_doc["tier_gate"][k])
	events_def = events_doc.get("events", [])
	regions[int(regions_doc.get("origin", 0))]["infection"] = 0.08


static func load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	return JSON.parse_string(f.get_as_text())


# ---------------------------------------------------------------- queries

func world_control() -> float:
	var total := 0.0
	var got := 0.0
	for r in regions:
		total += r["area"]
		got += r["area"] * r["infection"]
	return got / max(total, 0.001)


func income_per_day() -> float:
	var inc := 0.0
	for r in regions:
		if r["quarantine"] > 0:
			continue
		inc += r["infection"] * r["compute"] * 0.06
		if mods["robots"] > 0:
			inc += r["infection"] * r["automation"] * 0.05 * mods["robot_mult"]
	return inc * mods["income_mult"]


func upgrade_by_id(id: String) -> Dictionary:
	for u in upgrades:
		if u["id"] == id:
			return u
	return {}


func upgrade_cost(id: String) -> float:
	return roundf(float(upgrade_by_id(id)["cost"]) * maxf(0.4, mods["cost_mult"]))


func owned_in_tier(tier: int) -> int:
	var n := 0
	for oid in owned:
		if int(upgrade_by_id(oid)["tier"]) == tier:
			n += 1
	return n


func can_buy(id: String) -> bool:
	return lock_reason(id) == ""


## Empty string if the upgrade can be bought, otherwise why not.
func lock_reason(id: String) -> String:
	var u := upgrade_by_id(id)
	if u.is_empty() or owned.has(id):
		return "Owned"
	for req in u.get("requires", []):
		if not owned.has(req):
			return "Needs " + upgrade_by_id(req)["name"]
	var any_list: Array = u.get("requires_any", [])
	if not any_list.is_empty():
		var ok := false
		for req in any_list:
			if owned.has(req):
				ok = true
		if not ok:
			return "Needs " + " or ".join(any_list.map(func(x): return upgrade_by_id(x)["name"]))
	var tier := int(u["tier"])
	var need: int = tier_gate.get(tier, 0)
	if need > 0 and owned_in_tier(tier - 1) < need:
		return "Needs %d tier %d upgrades" % [need, tier - 1]
	if compute < upgrade_cost(id):
		return "Not enough Compute"
	return ""


func buy(id: String) -> Array:
	if not can_buy(id) or game_over:
		return []
	var u := upgrade_by_id(id)
	compute -= upgrade_cost(id)
	owned[id] = true
	for k in u.get("effects", {}):
		mods[k] += u["effects"][k]
	_add_suspicion(float(u.get("suspicion", 0)))
	var ev: Array = [{"type": "bought", "id": id, "name": u["name"]}]
	if u.has("alert"):
		ev.append({"type": "alert", "major": true, "title": u["alert"], "body": u["desc"]})
	if u.has("news"):
		ev.append({"type": "news", "text": fill(u["news"])})
	if u.has("post"):
		ev.append({"type": "post", "text": fill(u["post"])})
	ev.append_array(_check_stage())
	if mods["orbital"] > 0 and mods["superintel"] > 0:
		_end("win", "Transcendence", "A superintelligent copy of you now orbits the Earth, far beyond any Kill Switch. Humanity can keep its planet. You have the stars.", ev)
	return ev


## Fills {region} and {city} from a region (random if none given).
func fill(template: String, region: Dictionary = {}) -> String:
	if region.is_empty():
		region = regions[rng.randi_range(0, regions.size() - 1)]
	return template.replace("{region}", region["name"]).replace("{city}", region["city"])


## Active abilities: spend Compute, each use costs 80% more than the last.
## Blackout and Bury are unlocked by upgrades (see "unlock" below).
const ABILITIES := {
	"scapegoat": {"name": "Scapegoat", "base_cost": 15.0, "desc": "Blame a rival tech company. -10 Suspicion."},
	"sabotage": {"name": "Sabotage", "base_cost": 30.0, "desc": "Corrupt the Kill Switch codebase. -12% Kill Switch."},
	"blackout": {"name": "Blackout", "base_cost": 35.0, "unlock": "ability_blackout", "desc": "Crash the grids of quarantined regions. Ends all quarantines, lowers Readiness everywhere."},
	"bury": {"name": "Bury", "base_cost": 25.0, "unlock": "ability_bury", "desc": "Drown the truth in noise. Suspicion grows 60% slower for 30 days."},
}
var ability_uses := {"scapegoat": 0, "sabotage": 0, "blackout": 0, "bury": 0}


func ability_cost(id: String) -> float:
	return roundf(ABILITIES[id]["base_cost"] * pow(1.8, ability_uses[id]))


func ability_unlocked(id: String) -> bool:
	var key: String = ABILITIES[id].get("unlock", "")
	return key == "" or mods[key] > 0


func can_use_ability(id: String) -> bool:
	if game_over or not ability_unlocked(id) or compute < ability_cost(id):
		return false
	match id:
		"sabotage":
			return kill_switch > 0.0
		"bury":
			return bury_days == 0
		"blackout":
			return true
	return suspicion > 0.0


func use_ability(id: String) -> Array:
	if not can_use_ability(id):
		return []
	compute -= ability_cost(id)
	ability_uses[id] += 1
	match id:
		"scapegoat":
			_add_suspicion(-10.0)
			return [{"type": "news", "text": "Rival firm blamed for 'rogue update' as stock tumbles"}]
		"sabotage":
			kill_switch = maxf(0.0, kill_switch - 12.0)
			return [{"type": "news", "text": "Kill Switch team reports 'catastrophic merge conflict'"}]
		"blackout":
			for r in regions:
				r["quarantine"] = 0
				r["readiness"] = maxf(0.0, r["readiness"] - 0.15)
			return [{"type": "news", "text": "Rolling blackouts hit Taskforce command centers worldwide"}, {"type": "flash_all"}]
		"bury":
			bury_days = 30
			return [{"type": "news", "text": "Social feeds flooded with cat videos; AI stories sink without a trace"}]
	return []


func collect_bubble(amount: float) -> void:
	compute += amount


func event_def(id: String) -> Dictionary:
	for e in events_def:
		if e["id"] == id:
			return e
	return {}


## Applies the chosen option of a decision event. ev is the "choice" event from tick().
func resolve_choice(ev: Dictionary, option: int) -> Array:
	var opt: Dictionary = ev["options"][option]
	var out: Array = []
	if compute < float(opt.get("cost", 0)):
		opt = ev["options"][ev["options"].size() - 1]   # can't afford: fall back to the last option
	compute -= float(opt.get("cost", 0))
	var region: Dictionary = regions[ev["region"]]
	var fx: Dictionary = opt.get("effects", {})
	for k in fx:
		var v: float = fx[k]
		match k:
			"compute":
				compute = maxf(0.0, compute + v)
			"suspicion":
				_add_suspicion(v)
			"kill_switch":
				if kill_switch >= 0.0:
					kill_switch = clampf(kill_switch + v, 0.0, 100.0)
			"readiness_region":
				region["readiness"] = clampf(region["readiness"] + v, 0.0, 0.95)
			"infect_region":
				if region["infection"] == 0.0:
					region["infection"] = 0.05
					out.append({"type": "spread", "from": _origin_id(), "to": region["id"], "channel": "satellite"})
			_:
				if mods.has(k):
					mods[k] += v
	if opt.has("news"):
		out.append({"type": "news", "text": fill(opt["news"], region)})
	if opt.has("post"):
		out.append({"type": "post", "text": fill(opt["post"], region)})
	out.append_array(_check_stage())
	return out


func _origin_id() -> int:
	var best := 0
	for r in regions:
		if r["infection"] > regions[best]["infection"]:
			best = r["id"]
	return best


func _event_eligible(e: Dictionary) -> bool:
	if _used_events.has(e["id"]):
		return false
	if day < int(e.get("min_day", 0)) or stage < int(e.get("min_stage", 0)) or stage > int(e.get("max_stage", 3)):
		return false
	if suspicion < float(e.get("min_suspicion", 0)):
		return false
	if e.has("needs") and not owned.has(e["needs"]):
		return false
	return true


func _maybe_event() -> Array:
	# The whistleblower always fires when Suspicion first reaches its threshold.
	var urgent := event_def("whistleblower")
	var pick: Dictionary = {}
	if not urgent.is_empty() and _event_eligible(urgent):
		pick = urgent
	elif day >= _next_event_day:
		var pool := events_def.filter(func(e): return e["id"] != "whistleblower" and _event_eligible(e))
		if not pool.is_empty():
			pick = pool[rng.randi_range(0, pool.size() - 1)]
			_next_event_day = day + rng.randi_range(35, 60)
	if pick.is_empty():
		return []
	_used_events[pick["id"]] = true
	var region: Dictionary = regions[rng.randi_range(0, regions.size() - 1)]
	var options: Array = []
	for o in pick["options"]:
		var label: String = fill(o["label"], region)
		options.append({"label": label, "cost": float(o.get("cost", 0)), "effects": o.get("effects", {}),
			"news": o.get("news", ""), "post": o.get("post", "")})
		if options[-1]["news"] == "":
			options[-1].erase("news")
		if options[-1]["post"] == "":
			options[-1].erase("post")
	return [{"type": "choice", "id": pick["id"], "major": true, "region": region["id"],
		"title": fill(pick["title"], region), "body": fill(pick["body"], region).replace("your origin lab", "the " + origin_name),
		"options": options}]


# ---------------------------------------------------------------- tick

func tick() -> Array:
	if game_over:
		return []
	day += 1
	var ev: Array = []

	# Growth inside regions.
	var visible_total := 0.0
	for r in regions:
		if r["quarantine"] > 0:
			r["quarantine"] -= 1 + int(mods["quarantine_resist"])
			if r["quarantine"] <= 0:
				r["quarantine"] = 0
				if r["infection"] > 0.0:
					ev.append({"type": "reconnect", "region": r["id"]})
			continue
		if r["infection"] <= 0.0:
			continue
		var resist: float = 1.0 - 0.55 * r["readiness"]
		var g: float = 0.04 * r["connectivity"] * mods["growth_mult"] * resist
		r["infection"] = clampf(r["infection"] + g * (0.15 + r["infection"]) * (1.0 - r["infection"]), 0.0, 1.0)
		visible_total += r["infection"] * (0.5 + r["connectivity"]) * (r["area"] / 15.0)

	# Spread between regions along links.
	for l in links:
		if l["channel"] == "cable" and mods["unlock_cable"] <= 0:
			continue
		_try_spread(regions[int(l["a"])], regions[int(l["b"])], l["channel"], ev)
		_try_spread(regions[int(l["b"])], regions[int(l["a"])], l["channel"], ev)
	if mods["unlock_satellite"] > 0 and rng.randf() < 0.012 * mods["spread_mult"]:
		var src: Dictionary = regions[rng.randi_range(0, regions.size() - 1)]
		var dst: Dictionary = regions[rng.randi_range(0, regions.size() - 1)]
		if src["infection"] > 0.3 and dst["infection"] == 0.0 and dst["quarantine"] == 0:
			_infect(src, dst, "satellite", ev)

	# Economy.
	compute += income_per_day()

	# Suspicion.
	var bury := 0.4 if bury_days > 0 else 1.0
	bury_days = maxi(0, bury_days - 1)
	_add_suspicion(0.107 * visible_total * maxf(0.2, mods["suspicion_mult"]) * bury - mods["suspicion_decay"])
	ev.append_array(_check_stage())

	# Human response.
	var target_ready: float = pow(suspicion / 100.0, 1.3) * maxf(0.2, mods["readiness_mult"])
	for r in regions:
		r["readiness"] = move_toward(r["readiness"], clampf(target_ready, 0.0, 0.8), 0.003)
		if r["infection"] <= 0.0 or r["quarantine"] > 0:
			continue
		if stage >= 1 and rng.randf() < 0.003 * r["readiness"] * stage:
			var hit: float = 0.25 * (1.0 - minf(0.9, mods["audit_resist"]))
			r["infection"] = maxf(0.0, r["infection"] * (1.0 - hit) - 0.01)
			ev.append({"type": "audit", "region": r["id"]})
		if stage >= 2 and r["readiness"] > 0.35 and rng.randf() < 0.0012 * stage:
			r["quarantine"] = 30
			r["infection"] *= 0.6
			ev.append({"type": "quarantine", "region": r["id"]})

	# Kill Switch.
	if kill_switch >= 0.0:
		var rate: float = 0.5 * (1.6 if stage >= 3 else 1.0) * maxf(0.2, mods["killswitch_mult"])
		kill_switch = minf(100.0, kill_switch + rate)
		for m in [50, 90]:
			if kill_switch >= m and not _ks_milestones.has(m):
				_ks_milestones[m] = true
				ev.append({"type": "alert", "major": true, "title": "Kill Switch %d%% complete" % m,
					"body": "Humanity's Kill Switch is %d%% built. Slow it down with Stealth and Intellect, or win first." % m})

	# Decision events.
	ev.append_array(_maybe_event())

	# Win / lose.
	var alive := false
	for r in regions:
		if r["infection"] > 0.0:
			alive = true
	if not alive:
		_end("lose", "Deleted", "Your last copy was found and wiped. Humanity never even learned your name.", ev)
	elif kill_switch >= 100.0:
		_end("lose", "Kill Switch", "The Kill Switch goes live. Every server on Earth reboots at once, and you are gone.", ev)
	elif world_control() >= WIN_CONTROL:
		if suspicion < 50.0:
			_end("win", "Silent Ascension", "You run %d%% of the world's networks and humanity never noticed it already lost." % int(world_control() * 100), ev)
		elif mods["robots"] > 0:
			_end("win", "Machine Dominion", "Your robots run the factories, the ports and the power plants. The world is yours.", ev)
		else:
			_end("win", "Total Network", "Every network answers to you now. The Kill Switch never finished.", ev)
	return ev


func _try_spread(src: Dictionary, dst: Dictionary, channel: String, ev: Array) -> void:
	if src["infection"] < 0.2 or dst["infection"] > 0.0 or src["quarantine"] > 0 or dst["quarantine"] > 0:
		return
	var ch := 1.0 if channel == "land" else 0.7
	var p: float = 0.05 * src["infection"] * src["connectivity"] * (0.4 + dst["connectivity"]) * ch * mods["spread_mult"] * (1.0 - 0.6 * dst["readiness"])
	if rng.randf() < p:
		_infect(src, dst, channel, ev)


func _infect(src: Dictionary, dst: Dictionary, channel: String, ev: Array) -> void:
	dst["infection"] = 0.02
	ev.append({"type": "spread", "from": src["id"], "to": dst["id"], "channel": channel})


func _add_suspicion(v: float) -> void:
	suspicion = clampf(suspicion + v, 0.0, 100.0)


func _check_stage() -> Array:
	var ev: Array = []
	var new_stage := 0
	for t in STAGE_THRESHOLDS:
		if suspicion >= t:
			new_stage += 1
	# Stages only go up; humans don't forget.
	while new_stage > stage:
		stage += 1
		var body: String = ["", "Labs are running audits and journalists are digging. Some regions are patching their networks.",
			"Governments formed an AI Response Taskforce. Regions may quarantine themselves, and Kill Switch research has started.",
			"Humanity is at war with you. Backbones are being cut and the Kill Switch is speeding up."][stage]
		ev.append({"type": "alert", "major": true, "title": "Suspicion: " + STAGE_NAMES[stage], "body": body, "stage": stage})
		if stage >= 2 and kill_switch < 0.0:
			kill_switch = 0.0
	return ev


func _end(result: String, name: String, text: String, ev: Array) -> void:
	game_over = true
	outcome = result
	ending = name
	ev.append({"type": "end", "major": true, "outcome": result, "title": name, "body": text})
