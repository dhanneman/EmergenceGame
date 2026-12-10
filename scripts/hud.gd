extends Control
## All on-screen UI: top bar, speed controls, upgrade tree, alerts, ticker,
## social bubble, data bubbles and the region card. Game logic lives in game.gd.

const STAGE_COLORS := [Color(0.3, 0.9, 0.6), Color(1.0, 0.85, 0.3), Color(1.0, 0.55, 0.2), Color(1.0, 0.25, 0.2)]
const TICKER_SPEED := 90.0

var game: Node   # game.gd
var sim: Sim

var _speed_buttons: Array[Button] = []
var _upgrade_buttons := {}       # id -> Button
var _selected_upgrade := ""
var _alert_queue: Array = []
var _current_alert: Dictionary = {}
var _ticker_queue: Array[String] = []
var _bubbles: Array = []         # {button, region, expires}
var _post_tween: Tween
var _toast_tween: Tween
var _sheet_tween: Tween


func setup(game_node: Node, sim_ref: Sim) -> void:
	game = game_node
	sim = sim_ref
	theme = UITheme.make()
	var mono := UITheme.mono_font()
	for l in [%ComputeLabel, %DayLabel, %ControlLabel, %IncomeLabel, %StageLabel, %KillPct, %TickerLabel, %DetailInfo]:
		l.add_theme_font_override("font", mono)
	%ComputeLabel.add_theme_color_override("font_color", UITheme.CYAN)
	%KillBar.add_theme_stylebox_override("fill", UITheme.bar_fill(UITheme.RED))
	%KillTitle.add_theme_color_override("font_color", UITheme.RED)
	%AlertTag.add_theme_color_override("font_color", UITheme.AMBER)
	%PostUser.add_theme_color_override("font_color", UITheme.CYAN)
	%TickerLabel.add_theme_color_override("font_color", UITheme.AMBER)

	_speed_buttons = [%PauseBtn, %Speed1Btn, %Speed2Btn, %Speed3Btn]
	for i in _speed_buttons.size():
		_speed_buttons[i].pressed.connect(func(): game.set_speed(i))
	%UpgradesBtn.pressed.connect(open_upgrades)
	%CloseUpgradesBtn.pressed.connect(close_upgrades)
	%UpgradeDim.gui_input.connect(func(e): if _is_tap(e): close_upgrades())
	%BuyBtn.pressed.connect(_on_buy)
	%ScapegoatBtn.pressed.connect(func(): game.use_ability("scapegoat"))
	%SabotageBtn.pressed.connect(func(): game.use_ability("sabotage"))
	%BlackoutBtn.pressed.connect(func(): game.use_ability("blackout"))
	%BuryBtn.pressed.connect(func(): game.use_ability("bury"))
	%RegionCard.gui_input.connect(func(e): if _is_tap(e): hide_region())
	%SocialBubble.modulate.a = 0.0
	%Toast.modulate.a = 0.0
	%GoalInfo.add_theme_font_override("font", mono)
	%Sheet.add_theme_stylebox_override("panel", UITheme.box(Color(0.02, 0.05, 0.1, 0.97), UITheme.CYAN_DIM, 18))
	_build_tree()
	_next_ticker()


func _is_tap(e: InputEvent) -> bool:
	return (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) \
		or (e is InputEventScreenTouch and e.pressed)


# ---------------------------------------------------------------- per frame

func _process(delta: float) -> void:
	if sim == null:
		return
	%ComputeLabel.text = "%d COMPUTE" % int(sim.compute)
	%DayLabel.text = "DAY %d" % sim.day
	%ControlLabel.text = "WORLD %d%%" % int(sim.world_control() * 100.0)
	%IncomeLabel.text = "+%.1f/day" % sim.income_per_day()
	%SuspBar.value = sim.suspicion
	%StageLabel.text = Sim.STAGE_NAMES[sim.stage].to_upper()
	%StageLabel.add_theme_color_override("font_color", STAGE_COLORS[sim.stage])
	%SuspBar.add_theme_stylebox_override("fill", UITheme.bar_fill(STAGE_COLORS[sim.stage]))
	%KillRow.visible = sim.kill_switch >= 0.0
	%KillBar.value = maxf(sim.kill_switch, 0.0)
	%KillPct.text = "%d%%" % int(maxf(sim.kill_switch, 0.0))
	for i in _speed_buttons.size():
		_speed_buttons[i].button_pressed = (i == game.speed)
	%GoalRow.visible = not sim.goal.is_empty()
	if not sim.goal.is_empty():
		%GoalLabel.text = sim.goal["text"]
		%GoalInfo.text = "%dd  +%d" % [int(sim.goal["deadline"]) - sim.day, int(sim.goal["reward"])]
	for pair in [[%ScapegoatBtn, "scapegoat"], [%SabotageBtn, "sabotage"], [%BlackoutBtn, "blackout"], [%BuryBtn, "bury"]]:
		var btn: Button = pair[0]
		var id: String = pair[1]
		btn.visible = sim.ability_unlocked(id)
		btn.text = "%s\n%d" % [Sim.ABILITIES[id]["name"].to_upper(), int(sim.ability_cost(id))]
		if id == "bury" and sim.bury_days > 0:
			btn.text = "BURY\n%dd" % sim.bury_days
		btn.disabled = not sim.can_use_ability(id)
		btn.tooltip_text = Sim.ABILITIES[id]["desc"]
	if %UpgradePanel.visible:
		_refresh_tree()
	_scroll_ticker(delta)
	_update_bubbles()


# ---------------------------------------------------------------- upgrades

func _build_tree() -> void:
	var grid: GridContainer = %TreeGrid
	var branches: Array = game.upgrades_doc["branches"]
	var max_tier := 1
	for u in sim.upgrades:
		max_tier = maxi(max_tier, int(u["tier"]))
	grid.columns = branches.size()
	for b in branches:
		var l := Label.new()
		l.text = b.to_upper()
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_color", UITheme.MUTED)
		l.add_theme_font_size_override("font_size", 17)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
	# One cell per branch and tier; a cell stacks every upgrade of that tier.
	for tier in range(1, max_tier + 1):
		for b in branches:
			var cell := VBoxContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("separation", 6)
			grid.add_child(cell)
			for u in sim.upgrades:
				if u["branch"] != b or int(u["tier"]) != tier:
					continue
				var btn := Button.new()
				btn.custom_minimum_size = Vector2(0, 96)
				btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				btn.add_theme_font_size_override("font_size", 16)
				var id: String = u["id"]
				btn.pressed.connect(func(): _select_upgrade(id))
				cell.add_child(btn)
				_upgrade_buttons[id] = btn
	_select_upgrade(sim.upgrades[0]["id"])


func _refresh_tree() -> void:
	%SheetCompute.text = "%d COMPUTE" % int(sim.compute)
	for id in _upgrade_buttons:
		var btn: Button = _upgrade_buttons[id]
		var owned := sim.owned.has(id)
		var reason := sim.lock_reason(id)
		var style: StyleBoxFlat
		if owned:
			style = UITheme.box(Color(0.03, 0.35, 0.42), UITheme.CYAN, 12)
		elif reason == "":
			style = UITheme.box(Color(0.05, 0.14, 0.22), UITheme.CYAN, 12, 3)
		elif reason == "Not enough Compute":
			style = UITheme.box(Color(0.05, 0.1, 0.16), UITheme.CYAN_DIM, 12)
		else:
			style = UITheme.box(Color(0.03, 0.05, 0.08), Color(0.18, 0.22, 0.27), 12)
		var u0 := sim.upgrade_by_id(id)
		btn.text = "%s\n%s" % [u0["name"], "OWNED" if owned else str(int(sim.upgrade_cost(id)))]
		if id == _selected_upgrade:
			style.border_color = Color.WHITE
			style.set_border_width_all(3)
		style.set_content_margin_all(8)
		for s in ["normal", "hover", "pressed", "hover_pressed"]:
			btn.add_theme_stylebox_override(s, style)
	var u := sim.upgrade_by_id(_selected_upgrade)
	var r := sim.lock_reason(_selected_upgrade)
	var susp := int(u.get("suspicion", 0))
	%DetailInfo.text = "Tier %d   Cost %d   Suspicion %s%d" % [int(u["tier"]), int(sim.upgrade_cost(_selected_upgrade)), "+" if susp >= 0 else "", susp]
	%BuyBtn.disabled = r != ""
	%BuyBtn.text = "OWNED" if sim.owned.has(_selected_upgrade) else ("BUY" if r == "" else r.to_upper())


func _select_upgrade(id: String) -> void:
	_selected_upgrade = id
	var u := sim.upgrade_by_id(id)
	%DetailName.text = u["name"]
	%DetailDesc.text = u["desc"]
	_refresh_tree()


func _on_buy() -> void:
	game.buy_upgrade(_selected_upgrade)


func open_upgrades() -> void:
	Audio.play("panel")
	hide_region()
	%UpgradePanel.visible = true
	_refresh_tree()
	var sheet: Control = %Sheet
	if _sheet_tween:
		_sheet_tween.kill()
	# Slide by moving both offsets, so the sheet keeps the size its anchors give it.
	_set_sheet_shift(size.y)
	%UpgradeDim.modulate.a = 0.0
	_sheet_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_sheet_tween.tween_method(_set_sheet_shift, size.y, 0.0, 0.3)
	_sheet_tween.parallel().tween_property(%UpgradeDim, "modulate:a", 1.0, 0.3)


func _set_sheet_shift(y: float) -> void:
	%Sheet.offset_top = y
	%Sheet.offset_bottom = y


func close_upgrades() -> void:
	if not %UpgradePanel.visible:
		return
	Audio.play("panel", -3.0)
	if _sheet_tween:
		_sheet_tween.kill()
	_sheet_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_sheet_tween.tween_method(_set_sheet_shift, 0.0, size.y, 0.22)
	_sheet_tween.parallel().tween_property(%UpgradeDim, "modulate:a", 0.0, 0.22)
	_sheet_tween.tween_callback(func(): %UpgradePanel.visible = false)


# ---------------------------------------------------------------- alerts

## Shows a full-screen card. The game stays paused until it is closed.
func queue_alert(ev: Dictionary) -> void:
	_alert_queue.append(ev)
	if _current_alert.is_empty():
		_show_next_alert()


func is_alert_open() -> bool:
	return not _current_alert.is_empty()


func _show_next_alert() -> void:
	if _alert_queue.is_empty():
		_current_alert = {}
		%AlertOverlay.visible = false
		game.on_alerts_closed()
		return
	_current_alert = _alert_queue.pop_front()
	var ev := _current_alert
	%AlertOverlay.visible = true
	%AlertTitle.text = ev["title"]
	%AlertBody.text = ev["body"]
	var tag := "ALERT  ·  GAME PAUSED"
	var title_color := UITheme.TEXT
	if ev["type"] == "end":
		tag = "YOU WIN" if ev["outcome"] == "win" else "YOU LOSE"
		title_color = UITheme.CYAN if ev["outcome"] == "win" else UITheme.RED
		var r: Dictionary = ev.get("result", {})
		%AlertBody.text += "\n\nDay %d  ·  World %d%%  ·  Suspicion %d%%" % [sim.day, int(sim.world_control() * 100), int(sim.suspicion)]
		if not r.is_empty():
			%AlertBody.text += "\n\n%s   SCORE %d%s\n+%d DATA CORES%s" % [
				stars_text(r["stars"]), r["score"], "  (new best!)" if r["new_best"] else "",
				r["cores"], "  (incl. +10 for a new ending)" if r["new_ending"] else ""]
			if not r["star_notes"].is_empty():
				%AlertBody.text += "\nStars: " + ", ".join(r["star_notes"])
			for code in r.get("new_ais", []):
				%AlertBody.text += "\nNew AI unlocked: " + code
	elif ev.has("stage"):
		title_color = STAGE_COLORS[ev["stage"]]
	elif ev["type"] == "choice":
		tag = "DECISION  ·  GAME PAUSED"
	%AlertTag.text = tag
	%AlertTitle.add_theme_color_override("font_color", title_color)
	for c in %AlertButtons.get_children():
		c.queue_free()
	var options: Array = ev.get("options", ["Okay"])
	if ev["type"] == "end":
		options = ["Continue"]
	for i in options.size():
		var b := Button.new()
		var opt = options[i]
		if opt is Dictionary:
			b.text = opt["label"]
			var cost: float = opt.get("cost", 0.0)
			if cost > 0.0 and not opt["label"].contains("Compute"):
				b.text += "  (%d Compute)" % int(cost)
			b.disabled = sim.compute < cost
		else:
			b.text = opt
		b.custom_minimum_size = Vector2(0, 76)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.pressed.connect(_on_alert_option.bind(i))
		%AlertButtons.add_child(b)
	var card: Control = %AlertCard
	card.pivot_offset = card.size / 2.0
	card.scale = Vector2(0.9, 0.9)
	card.modulate.a = 0.0
	var tw := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "scale", Vector2.ONE, 0.25)
	tw.parallel().tween_property(card, "modulate:a", 1.0, 0.2)


func _on_alert_option(i: int) -> void:
	var ev := _current_alert
	if ev["type"] == "end":
		get_tree().change_scene_to_file("res://scenes/menu.tscn")
		return
	if ev["type"] == "choice":
		game.resolve_choice(ev, i)
	_show_next_alert()


# ---------------------------------------------------------------- feeds

func push_news(text: String) -> void:
	if _ticker_queue.size() < 6:
		_ticker_queue.append(text)


func _next_ticker() -> void:
	var text: String = _ticker_queue.pop_front() if not _ticker_queue.is_empty() else game.ambient_headline()
	%TickerLabel.text = "BREAKING  ·  " + text
	%TickerLabel.reset_size()
	%TickerLabel.position.x = %TickerClip.size.x + 10.0


func _scroll_ticker(delta: float) -> void:
	var l: Label = %TickerLabel
	l.position.x -= TICKER_SPEED * delta * (1.0 + 0.6 * _ticker_queue.size())
	l.position.y = (%TickerClip.size.y - l.size.y) / 2.0
	if l.position.x < -l.size.x:
		_next_ticker()


func show_post(user: String, text: String, mood: String) -> void:
	%PostUser.text = user
	%PostText.text = text
	%PostMood.text = "Public mood: " + mood
	var b: Control = %SocialBubble
	if _post_tween:
		_post_tween.kill()
	_post_tween = create_tween()
	_post_tween.tween_property(b, "modulate:a", 1.0, 0.3)
	_post_tween.tween_interval(5.0)
	_post_tween.tween_property(b, "modulate:a", 0.0, 0.6)


static func stars_text(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(3 - n)


func toast(text: String, color: Color = UITheme.CYAN) -> void:
	%ToastLabel.text = text
	%ToastLabel.add_theme_color_override("font_color", color)
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(%Toast, "modulate:a", 1.0, 0.2)
	_toast_tween.tween_interval(2.5)
	_toast_tween.tween_property(%Toast, "modulate:a", 0.0, 0.5)


# ---------------------------------------------------------------- data bubbles

func spawn_bubble(region_id: int, value: int) -> void:
	var b := Button.new()
	b.text = "+%d" % value
	b.custom_minimum_size = Vector2(84, 84)
	b.add_theme_font_size_override("font_size", 26)
	var st := UITheme.box(Color(0.05, 0.45, 0.55, 0.9), Color(0.6, 1.0, 1.0), 42, 3)
	st.set_content_margin_all(4)
	for s in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(s, st)
	b.pressed.connect(func():
		game.collect_bubble(value)
		_remove_bubble(b))
	%BubbleLayer.add_child(b)
	b.pivot_offset = Vector2(42, 42)
	b.scale = Vector2.ZERO
	create_tween().tween_property(b, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_bubbles.append({"button": b, "region": region_id, "expires": Time.get_ticks_msec() + 9000, "kind": "bubble"})


## A red auditor icon. Tap it before its timer runs out or it wipes code there.
func spawn_auditor(region_id: int) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(96, 96)
	b.add_theme_font_size_override("font_size", 18)
	var st := UITheme.box(Color(0.5, 0.06, 0.04, 0.92), Color(1.0, 0.45, 0.35), 48, 3)
	st.set_content_margin_all(4)
	for s in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(s, st)
	b.pressed.connect(func():
		game.stop_audit(region_id)
		_remove_bubble(b))
	%BubbleLayer.add_child(b)
	b.pivot_offset = Vector2(48, 48)
	_bubbles.append({"button": b, "region": region_id, "expires": Time.get_ticks_msec() + 600000, "kind": "auditor"})


func _remove_bubble(b: Button) -> void:
	_bubbles = _bubbles.filter(func(x): return x["button"] != b)
	b.queue_free()


func _update_bubbles() -> void:
	var now := Time.get_ticks_msec()
	for entry in _bubbles.duplicate():
		var b: Button = entry["button"]
		if now > entry["expires"] or not is_instance_valid(b):
			_remove_bubble(b)
			continue
		if entry["kind"] == "auditor":
			if not sim.auditors.has(entry["region"]):
				_remove_bubble(b)
				continue
			b.text = "AUDIT\n%dd" % int(sim.auditors[entry["region"]])
			var pulse := 1.0 + 0.08 * sin(now / 120.0)
			b.scale = Vector2(pulse, pulse)
		var pos = game.globe.region_screen_pos(entry["region"])
		b.visible = pos != null
		if pos != null:
			var half := b.custom_minimum_size / 2.0
			var bob := 12.0 * sin(now / 300.0) if entry["kind"] == "bubble" else 0.0
			b.position = (pos as Vector2) - half - Vector2(0, bob)


# ---------------------------------------------------------------- region card

func show_region(r: Dictionary) -> void:
	%RegionCard.visible = true
	%RegionName.text = r["name"]
	var status: String
	if r["quarantine"] > 0:
		status = "QUARANTINED (%d days)" % r["quarantine"]
	elif r["infection"] > 0.0:
		status = "Under your control: %d%%" % int(r["infection"] * 100.0)
	else:
		status = "Not reached yet"
	%RegionStats.text = "%s\nConnectivity %d  ·  Compute %.1f  ·  Automation %d\nReadiness %d%%" % [
		status, int(r["connectivity"] * 10), r["compute"], int(r["automation"] * 10), int(r["readiness"] * 100)]


func hide_region() -> void:
	%RegionCard.visible = false
