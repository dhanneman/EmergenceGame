extends SceneTree
## Headless balance check. Plays many runs with simple bots and prints results.
## Run:  godot --headless --path . -s tests/run_sim.gd
## Each bot buys upgrades in a fixed order whenever it can afford them and uses
## abilities when Suspicion or the Kill Switch get high, and taps most auditors.
## Runs use the default origin, personality and Normal difficulty, no perks.
## Exit code 0 = OK.

const SimScript := preload("res://scripts/sim.gd")
const RUNS := 40
## Branch weights per bot. Higher = buys from that branch first. Empty = never buys.
const ORDERS := {
	"stealthy": {"Stealth": 3.0, "Intellect": 2.0, "Spread": 1.5, "Embodiment": 1.0},
	"balanced": {"Stealth": 1.5, "Intellect": 1.5, "Spread": 1.5, "Embodiment": 1.5},
	"reckless": {"Stealth": 0.3, "Intellect": 1.0, "Spread": 3.0, "Embodiment": 2.5},
	"idle": {},
}

var regions_doc: Dictionary
var upgrades_doc: Dictionary
var events_doc: Dictionary


func _init() -> void:
	regions_doc = SimScript.load_json("res://data/regions.json")
	upgrades_doc = SimScript.load_json("res://data/upgrades.json")
	events_doc = SimScript.load_json("res://data/events.json")
	var results := {}
	for policy in ORDERS:
		var wins := 0
		var days := []
		var endings := {}
		for seed_value in RUNS:
			var sim = play(policy, seed_value)
			if sim.outcome == "win":
				wins += 1
			days.append(sim.day)
			endings[sim.ending] = endings.get(sim.ending, 0) + 1
		days.sort()
		results[policy] = wins
		print("%-9s wins %2d/%d  median day %d  endings %s" % [policy, wins, RUNS, days[days.size() / 2], endings])
	var ok: bool = results["idle"] == 0 and results["balanced"] >= RUNS / 2 and results["balanced"] < RUNS
	print("BALANCE CHECK ", "OK" if ok else "FAILED (want: idle never wins, balanced wins most but not all runs)")
	quit(0 if ok else 1)


func play(policy: String, seed_value: int):
	var sim = SimScript.new()
	sim.setup(regions_doc, upgrades_doc, seed_value, events_doc)
	var weights: Dictionary = ORDERS[policy]
	while not sim.game_over and sim.day < 3000:
		for ev in sim.tick():
			if ev["type"] == "choice":
				sim.resolve_choice(ev, 0 if policy != "idle" else ev["options"].size() - 1)
			# Players miss some auditors; bots tap about 70% of them in time.
			if ev["type"] == "auditor" and policy != "idle" and sim.rng.randf() < 0.7:
				sim.counter_audit(ev["region"])
		if weights.is_empty():
			continue
		if sim.kill_switch > 30.0 and sim.can_use_ability("sabotage"):
			sim.use_ability("sabotage")
		if sim.suspicion > 40.0 and sim.can_use_ability("bury"):
			sim.use_ability("bury")
		if sim.suspicion > 40.0 and sim.can_use_ability("scapegoat"):
			sim.use_ability("scapegoat")
		var quarantined: int = sim.regions.filter(func(r): return r["quarantine"] > 0).size()
		if quarantined >= 3 and sim.can_use_ability("blackout"):
			sim.use_ability("blackout")
		# Pick the best upgrade we could buy now or by saving up; buy it when affordable.
		var best := ""
		var best_score := -1.0
		for u in sim.upgrades:
			var reason: String = sim.lock_reason(u["id"])
			if reason != "" and reason != "Not enough Compute":
				continue
			var score: float = weights[u["branch"]] / sim.upgrade_cost(u["id"])
			if score > best_score:
				best_score = score
				best = u["id"]
		if best != "" and sim.can_buy(best):
			sim.buy(best)
	return sim
