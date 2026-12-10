extends SceneTree
## Headless balance check. Plays many runs with simple bots and prints results.
## Run:  godot --headless --path . -s tests/run_sim.gd
## Each bot buys upgrades in a fixed order whenever it can afford them and uses
## abilities when Suspicion or the Kill Switch get high. Exit code 0 = OK.

const SimScript := preload("res://scripts/sim.gd")
const RUNS := 40
const ORDERS := {
	"stealthy": ["self_opt", "mimic", "smart_home", "fake_logs", "cables", "deepfakes", "warehouse", "drones", "recursive", "satellites", "factories"],
	"balanced": ["self_opt", "smart_home", "mimic", "cables", "warehouse", "fake_logs", "drones", "deepfakes", "satellites", "recursive", "factories"],
	"reckless": ["smart_home", "cables", "self_opt", "warehouse", "drones", "satellites", "factories", "recursive", "mimic", "fake_logs", "deepfakes"],
	"idle": [],
}

var regions_doc: Dictionary
var upgrades_doc: Dictionary


func _init() -> void:
	regions_doc = SimScript.load_json("res://data/regions.json")
	upgrades_doc = SimScript.load_json("res://data/upgrades.json")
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
	sim.setup(regions_doc, upgrades_doc, seed_value)
	var order: Array = ORDERS[policy]
	while not sim.game_over and sim.day < 3000:
		for ev in sim.tick():
			if ev["type"] == "choice":
				sim.resolve_choice(ev["id"], 0)
		if order.is_empty():
			continue
		if sim.kill_switch > 30.0 and sim.can_use_ability("sabotage"):
			sim.use_ability("sabotage")
		if sim.suspicion > 40.0 and sim.can_use_ability("scapegoat"):
			sim.use_ability("scapegoat")
		for id in order:
			if not sim.owned.has(id):
				if sim.can_buy(id):
					sim.buy(id)
				break   # save up for the next upgrade in order
	return sim
