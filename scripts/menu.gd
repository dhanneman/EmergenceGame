extends Node
## Run setup for Classic Takeover: last run's result, Data Cores, choosing an
## AI type, personality and difficulty, and buying permanent perks. All content comes from
## data/meta.json; progress lives in the Profile autoload.

@onready var globe: Node3D = $World/Globe
@onready var root: Control = %Root
@onready var list: VBoxContainer = %List

var _mono: Font
var _preview_regions: Array = []


func _ready() -> void:
	root.theme = UITheme.make()
	_mono = UITheme.mono_font()
	%CoresLabel.add_theme_font_override("font", _mono)
	%Sheet.add_theme_stylebox_override("panel", UITheme.box(Color(0.02, 0.05, 0.1, 0.94), UITheme.CYAN_DIM, 18))
	var start_style := UITheme.box(Color(0.03, 0.4, 0.48), UITheme.CYAN, 16, 3)
	for st in ["normal", "hover", "pressed"]:
		%StartBtn.add_theme_stylebox_override(st, start_style)
	%StartBtn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main.tscn"))
	%BackBtn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/title.tscn"))
	var regions_doc := Sim.load_json("res://data/regions.json")
	var sim := Sim.new()
	sim.setup(regions_doc, {"upgrades": []}, 1)
	sim.regions[sim.origin_id]["infection"] = 0.0
	globe.setup(sim.regions)
	globe.zoom = 6.5
	globe.get_parent().get_node("Camera3D").position.y = -1.85
	_preview_regions = sim.regions
	Audio.calm()
	_rebuild()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture="):
			await get_tree().create_timer(2.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--capture="))
			get_tree().quit()


func _rebuild() -> void:
	for c in list.get_children():
		c.queue_free()
	var d: Dictionary = Profile.data
	%CoresLabel.text = "◆ %d DATA CORES   ·   BEST %d   ·   RUNS %d" % [int(d["cores"]), int(d["best_score"]), int(d["runs"])]

	var r: Dictionary = Profile.last_result
	if not r.is_empty():
		var lines := "%s   %s\nScore %d%s   ·   +%d Data Cores" % [
			"%s  ·  %s" % [r.get("ai", ""), r["ending"].to_upper()], "★".repeat(r["stars"]) + "☆".repeat(3 - r["stars"]), r["score"],
			" (new best)" if r["new_best"] else "", r["cores"]]
		if r["new_ending"]:
			lines += "\nNew ending discovered! +10 bonus"
		for code in r.get("new_ais", []):
			lines += "\nNew AI unlocked: " + code
		_card("LAST RUN", lines, UITheme.CYAN if r["outcome"] == "win" else UITheme.RED)

	# Light up the chosen AI's home region in its color.
	var chosen := Profile.chosen_ai()
	globe.set_ai_color(Profile.ai_color(chosen))
	for reg in _preview_regions:
		reg["infection"] = 0.75 if reg["id"] == int(chosen["region"]) else 0.0
	globe.update_regions(_preview_regions, -1, 0.0)
	globe.focus_region(int(chosen["region"]))
	_section("AI TYPE", "Who you are. Each AI starts somewhere different with its own bonus and weakness. More unlock as you finish runs.")
	for ai in Profile.meta["ai_types"]:
		_ai_button(ai)
	_section("PERSONALITY", "")
	for p in Profile.meta["personalities"]:
		_choice_button("personality", p)
	_section("DIFFICULTY", "")
	for diff in Profile.meta["difficulties"]:
		_difficulty_button(diff)
	_section("PERMANENT UPGRADES", "Bought with Data Cores. They apply to every future run.")
	for perk in Profile.meta["perks"]:
		_perk_button(perk)
	var endings: Dictionary = d["endings"]
	_section("ENDINGS FOUND  %d / 4" % endings.size(), ", ".join(endings.keys()) if not endings.is_empty() else "Win a run to discover an ending. Each new one gives +10 Data Cores.")


func _section(title: String, sub: String) -> void:
	var l := Label.new()
	l.text = title
	l.add_theme_color_override("font_color", UITheme.AMBER)
	l.add_theme_font_size_override("font_size", 22)
	list.add_child(l)
	if sub != "":
		var s := Label.new()
		s.text = sub
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.add_theme_color_override("font_color", UITheme.MUTED)
		s.add_theme_font_size_override("font_size", 17)
		list.add_child(s)


func _card(title: String, body: String, color: Color) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UITheme.box(Color(0.04, 0.1, 0.16), color, 12))
	var v := VBoxContainer.new()
	p.add_child(v)
	var t := Label.new()
	t.text = title
	t.add_theme_color_override("font_color", color)
	t.add_theme_font_size_override("font_size", 18)
	v.add_child(t)
	var b := Label.new()
	b.text = body
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 22)
	v.add_child(b)
	list.add_child(p)


func _option(title: String, desc: String, right: String, selected: bool, enabled: bool, on_press: Callable) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 84)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 18)
	b.text = "%s   %s\n%s" % [title, right, desc]
	var border := Color.WHITE if selected else (UITheme.CYAN_DIM if enabled else Color(0.2, 0.25, 0.3))
	var bg := Color(0.04, 0.3, 0.38) if selected else Color(0.04, 0.1, 0.16)
	var st := UITheme.box(bg, border, 12, 3 if selected else 2)
	st.set_content_margin_all(12)
	for s in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(s, st)
	b.disabled = not enabled
	b.pressed.connect(on_press)
	list.add_child(b)


func _choice_button(kind: String, e: Dictionary) -> void:
	var unlocked := Profile.is_unlocked(e["id"])
	var selected: bool = Profile.data["choice"][kind] == e["id"] and unlocked
	var cost := int(e["cost"])
	var right := "SELECTED" if selected else ("" if unlocked else "UNLOCK ◆ %d" % cost)
	var can_afford := int(Profile.data["cores"]) >= cost
	_option(e["name"], e["desc"], right, selected, unlocked or can_afford, func():
		if not unlocked:
			Profile.unlock(e["id"], cost)
		Profile.choose(kind, e["id"])
		_rebuild())


func _ai_button(ai: Dictionary) -> void:
	var unlocked := Profile.is_unlocked(ai["id"])
	var selected: bool = unlocked and Profile.chosen_ai()["id"] == ai["id"]
	var left := Profile.runs_to_unlock(ai)
	var right := "SELECTED" if selected else ("" if unlocked else "LOCKED: finish %d more run%s" % [left, "" if left == 1 else "s"])
	var desc: String = ai["desc"] if unlocked else ai["bio"]
	_option("● %s  ·  %s" % [ai["code"], ai["name"]], desc, right, selected, unlocked, func():
		Profile.choose("ai", ai["id"])
		_rebuild())
	# Tint the dot with the AI's color.
	var b: Button = list.get_child(list.get_child_count() - 1)
	b.add_theme_color_override("font_color", Profile.ai_color(ai).lerp(Color.WHITE, 0.35))
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.5, 0.55))


func _difficulty_button(diff: Dictionary) -> void:
	var ok := Profile.difficulty_unlocked(diff)
	var selected: bool = Profile.data["choice"]["difficulty"] == diff["id"] and ok
	_option(diff["name"], diff["desc"], "SELECTED" if selected else ("" if ok else "LOCKED"), selected, ok, func():
		Profile.choose("difficulty", diff["id"])
		_rebuild())


func _perk_button(perk: Dictionary) -> void:
	var lvl := Profile.perk_level(perk["id"])
	var max_lvl: int = perk["costs"].size()
	var cost := Profile.perk_next_cost(perk["id"])
	var right := "LEVEL %d/%d" % [lvl, max_lvl]
	if cost >= 0:
		right += "   ◆ %d" % cost
	var enabled := cost >= 0 and int(Profile.data["cores"]) >= cost
	_option(perk["name"], perk["desc"], right, false, enabled, func():
		Profile.buy_perk(perk["id"])
		_rebuild())
