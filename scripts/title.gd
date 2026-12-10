extends Node
## Title screen: game modes (from "modes" in data/meta.json), settings and a
## progress summary. New modes appear here when they are enabled in the data.

@onready var globe: Node3D = $World/Globe


func _ready() -> void:
	%Root.theme = UITheme.make()
	%Stats.add_theme_font_override("font", UITheme.mono_font())
	%SettingsPanel.add_theme_stylebox_override("panel", UITheme.box(Color(0.02, 0.05, 0.1, 0.95), UITheme.CYAN_DIM, 18))
	var regions_doc := Sim.load_json("res://data/regions.json")
	var sim := Sim.new()
	sim.setup(regions_doc, {"upgrades": []}, 1)
	sim.regions[sim.origin_id]["infection"] = 0.0
	globe.setup(sim.regions)
	globe.zoom = 4.4
	globe.pitch = 0.5
	globe.get_parent().get_node("Camera3D").position.y = -0.2
	globe.update_regions(sim.regions, -1, 0.0)
	Audio.calm()
	_build_modes()
	_capture_if_asked()


func _build_modes() -> void:
	for c in %Modes.get_children():
		c.queue_free()
	var d: Dictionary = Profile.data
	%Stats.text = "◆ %d DATA CORES   ·   %d RUNS   ·   %d WINS" % [int(d["cores"]), int(d["runs"]), int(d["wins"])]
	for m in Profile.meta["modes"]:
		var b := _big_button(m["name"].to_upper(), m["desc"] if m["enabled"] else "COMING SOON  ·  " + m["desc"].trim_suffix(" Coming soon."), m["enabled"])
		if m["enabled"]:
			var scene: String = m["scene"]
			b.pressed.connect(func(): get_tree().change_scene_to_file(scene))
		%Modes.add_child(b)
	var s := _big_button("SETTINGS", "Sound, music and vibration", true)
	s.custom_minimum_size.y = 86
	s.pressed.connect(_open_settings)
	%Modes.add_child(s)


func _big_button(title: String, sub: String, enabled: bool) -> Button:
	var b := Button.new()
	b.text = "%s\n%s" % [title, sub]
	b.custom_minimum_size = Vector2(0, 112)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.add_theme_font_size_override("font_size", 21)
	b.disabled = not enabled
	var bg := Color(0.03, 0.3, 0.38, 0.95) if enabled else Color(0.03, 0.06, 0.1, 0.9)
	var st := UITheme.box(bg, UITheme.CYAN if enabled else Color(0.2, 0.25, 0.3), 16, 2)
	for k in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(k, st)
	return b


func _open_settings() -> void:
	%Modes.visible = false
	%SettingsPanel.visible = true
	for c in %SettingsList.get_children():
		c.queue_free()
	var head := Label.new()
	head.text = "SETTINGS"
	head.add_theme_color_override("font_color", UITheme.AMBER)
	head.add_theme_font_size_override("font_size", 28)
	%SettingsList.add_child(head)
	for pair in [["sound", "Sound effects"], ["music", "Music"], ["haptics", "Vibration"]]:
		var key: String = pair[0]
		var on := Audio.setting(key)
		var b := _big_button("%s:  %s" % [pair[1], "ON" if on else "OFF"], "Tap to turn %s" % ("off" if on else "on"), true)
		b.custom_minimum_size.y = 90
		b.pressed.connect(func():
			Audio.set_setting(key, not on)
			_open_settings())
		%SettingsList.add_child(b)
	var reset := _big_button("RESET PROGRESS", "Tap twice to erase Data Cores, unlocks and perks", true)
	reset.custom_minimum_size.y = 90
	var armed := [false]
	reset.pressed.connect(func():
		if armed[0]:
			Profile.reset_profile()
		else:
			armed[0] = true
			reset.text = "RESET PROGRESS\nTap again to confirm")
	%SettingsList.add_child(reset)
	var back := _big_button("BACK", "", true)
	back.custom_minimum_size.y = 76
	back.pressed.connect(func():
		%SettingsPanel.visible = false
		%Modes.visible = true)
	%SettingsList.add_child(back)


func _capture_if_asked() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--capture="):
			await get_tree().create_timer(2.0).timeout
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--capture="))
			get_tree().quit()
