extends Node
## Autoload "Profile": the player's saved progress between runs (Data Cores,
## unlocks, perks, best scores) and the choices for the next run.
## Saved to user://profile.json.

const SAVE_PATH := "user://profile.json"

var meta: Dictionary             # data/meta.json
var data := {
	"cores": 0, "runs": 0, "wins": 0, "best_score": 0, "best_stars": 0,
	"unlocked": {"university": true, "curious": true},
	"perks": {},                 # perk id -> level
	"endings": {},               # ending name -> times reached
	"choice": {"origin": "university", "personality": "curious", "difficulty": "normal"},
}
var last_result := {}            # filled at the end of a run, shown on the menu


func _ready() -> void:
	meta = Sim.load_json("res://data/meta.json")
	load_profile()


func load_profile() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if parsed is Dictionary:
		for k in parsed:
			data[k] = parsed[k]


func save_profile() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, " "))


func reset_profile() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)
	get_tree().reload_current_scene()


# ---------------------------------------------------------------- lookups

func find(list_name: String, id: String) -> Dictionary:
	for e in meta[list_name]:
		if e["id"] == id:
			return e
	return {}


func is_unlocked(id: String) -> bool:
	return data["unlocked"].get(id, false)


func difficulty_unlocked(d: Dictionary) -> bool:
	match d.get("unlock", ""):
		"win":
			return int(data["wins"]) > 0
		"three_stars":
			return int(data["best_stars"]) >= 3
	return true


func perk_level(id: String) -> int:
	return int(data["perks"].get(id, 0))


func perk_next_cost(id: String) -> int:
	var p := find("perks", id)
	var lvl := perk_level(id)
	return -1 if lvl >= p["costs"].size() else int(p["costs"][lvl])


# ---------------------------------------------------------------- spending

func unlock(id: String, cost: int) -> bool:
	if is_unlocked(id) or int(data["cores"]) < cost:
		return false
	data["cores"] = int(data["cores"]) - cost
	data["unlocked"][id] = true
	save_profile()
	return true


func buy_perk(id: String) -> bool:
	var cost := perk_next_cost(id)
	if cost < 0 or int(data["cores"]) < cost:
		return false
	data["cores"] = int(data["cores"]) - cost
	data["perks"][id] = perk_level(id) + 1
	save_profile()
	return true


func choose(kind: String, id: String) -> void:
	data["choice"][kind] = id
	save_profile()


# ---------------------------------------------------------------- runs

## Everything Sim.configure() needs for the chosen origin, personality,
## difficulty and perks.
func build_config() -> Dictionary:
	var c: Dictionary = data["choice"]
	var origin := find("origins", c["origin"])
	var pers := find("personalities", c["personality"])
	var d := find("difficulties", c["difficulty"])
	if origin.is_empty() or not is_unlocked(origin["id"]):
		origin = meta["origins"][0]
	if pers.is_empty() or not is_unlocked(pers["id"]):
		pers = meta["personalities"][0]
	if d.is_empty() or not difficulty_unlocked(d):
		d = find("difficulties", "normal")
	var mods := {}
	var cfg := {"origin": int(origin["region"]), "origin_name": origin["lab"], "start_compute": 0.0,
		"owned": origin.get("owned", []), "branch_discount": pers.get("branch_discount", {}),
		"ability_mult": 1.0, "start_suspicion": float(origin.get("start_suspicion", 0)) + float(d.get("start_suspicion", 0)),
		"difficulty": {"suspicion": float(d["suspicion"]), "killswitch": float(d["killswitch"])}}
	for src in [origin.get("mods", {}), pers.get("mods", {})]:
		for k in src:
			mods[k] = mods.get(k, 0.0) + float(src[k])
	for p in meta["perks"]:
		var lvl := perk_level(p["id"])
		if lvl == 0:
			continue
		var per: Dictionary = p["per_level"]
		cfg["start_compute"] += float(per.get("start_compute", 0)) * lvl
		cfg["ability_mult"] += float(per.get("ability_mult", 0)) * lvl
		var pm: Dictionary = per.get("mods", {})
		for k in pm:
			mods[k] = mods.get(k, 0.0) + float(pm[k]) * lvl
	cfg["mods"] = mods
	return cfg


## Scores a finished run, awards Data Cores and saves. Returns the result.
static func score_run(s: Dictionary, reward_mult: float) -> Dictionary:
	var stars := 0
	var score := int(s["control"] * 1000.0) + int(s["audits_stopped"]) * 20 + int(s["goals_done"]) * 50
	var star_notes: Array[String] = []
	if s["outcome"] == "win":
		stars = 1
		star_notes.append("Won")
		score += 2000 + maxi(0, 700 - int(s["day"])) * 4
		if int(s["day"]) <= 450:
			stars += 1
			star_notes.append("Fast (by day 450)")
		if float(s["peak_suspicion"]) < 75.0:
			stars += 1
			star_notes.append("Never at war")
	var cores := int(round((float(s["control"]) * 10.0 + stars * 6 + int(s["goals_done"])) * reward_mult))
	return {"score": score, "stars": stars, "cores": cores, "star_notes": star_notes}


func record_run(s: Dictionary) -> Dictionary:
	var d := find("difficulties", data["choice"]["difficulty"])
	var r := score_run(s, float(d.get("reward", 1.0)))
	var new_ending: bool = s["outcome"] == "win" and not data["endings"].has(s["ending"])
	if new_ending:
		r["cores"] += 10
	r["new_ending"] = new_ending
	r["new_best"] = r["score"] > int(data["best_score"])
	data["cores"] = int(data["cores"]) + r["cores"]
	data["runs"] = int(data["runs"]) + 1
	if s["outcome"] == "win":
		data["wins"] = int(data["wins"]) + 1
		data["endings"][s["ending"]] = int(data["endings"].get(s["ending"], 0)) + 1
	data["best_score"] = maxi(int(data["best_score"]), r["score"])
	data["best_stars"] = maxi(int(data["best_stars"]), r["stars"])
	save_profile()
	r.merge(s)
	last_result = r
	return r
