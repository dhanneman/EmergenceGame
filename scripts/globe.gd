extends Node3D
## The spinning globe: rotation and zoom input, tapping regions, spread arcs,
## and the per-region data texture that the globe shader reads.

signal region_tapped(region_id: int)
signal empty_tapped

const MAX_REGIONS := 32
const AUTO_SPIN := 0.05          # radians per second when idle
const ARC_TIME := 1.4

@export var camera: Camera3D
@onready var earth: MeshInstance3D = $Earth
@onready var arcs_mesh: MeshInstance3D = $Arcs

var regions: Array = []
var yaw := 0.0
var pitch := 0.35
var zoom := 3.4
var _spin_vel := Vector2.ZERO
var _last_input_time := -100.0
var _touches := {}
var _press_pos := Vector2.ZERO
var _dragged := false
var _focus_tween: Tween
var _flash := PackedFloat32Array()
var _data_img: Image
var _data_tex: ImageTexture
var _region_img: Image
var _arcs: Array = []            # {from: Vector3, to: Vector3, t: float, color: Color}
var _links_drawn: Array = []     # [Vector3, Vector3] links to draw faintly
var _mat: ShaderMaterial
var ai_color := Color(0.1, 0.95, 1.0)


func setup(region_list: Array) -> void:
	regions = region_list
	_flash.resize(MAX_REGIONS)
	_data_img = Image.create(MAX_REGIONS, 1, false, Image.FORMAT_RGBA8)
	_data_tex = ImageTexture.create_from_image(_data_img)
	_mat = earth.get_surface_override_material(0)
	_mat.set_shader_parameter("region_data", _data_tex)
	_region_img = (_mat.get_shader_parameter("region_map") as Texture2D).get_image()
	if _region_img.is_compressed():
		_region_img.decompress()
	arcs_mesh.mesh = ImmediateMesh.new()
	_apply_rotation()


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _touches.size() == 0 and (_focus_tween == null or not _focus_tween.is_running()):
		if now - _last_input_time > 3.0:
			yaw += AUTO_SPIN * delta
		else:
			yaw += _spin_vel.x * delta
			pitch = clampf(pitch + _spin_vel.y * delta, -1.2, 1.2)
			_spin_vel = _spin_vel.lerp(Vector2.ZERO, clampf(delta * 3.0, 0.0, 1.0))
	_apply_rotation()
	if camera:
		camera.position.z = lerpf(camera.position.z, zoom, clampf(delta * 8.0, 0.0, 1.0))
	for i in MAX_REGIONS:
		_flash[i] = maxf(0.0, _flash[i] - delta * 1.5)
	_draw_arcs(delta)


func _apply_rotation() -> void:
	basis = Basis(Vector3.RIGHT, pitch) * Basis(Vector3.UP, yaw)


## Writes the simulation state into the data texture for the shader.
func update_regions(sim_regions: Array, selected: int, escalation: float) -> void:
	for r in sim_regions:
		var i: int = r["id"]
		_data_img.set_pixel(i, 0, Color(r["infection"], 1.0 if r["quarantine"] > 0 else 0.0, r["readiness"], _flash[i]))
	_data_tex.update(_data_img)
	_mat.set_shader_parameter("selected_region", selected)
	_mat.set_shader_parameter("escalation", escalation)


## Tints your territory and spread trails (each AI type has its own color).
func set_ai_color(c: Color) -> void:
	ai_color = c
	_mat.set_shader_parameter("ai_color", c)


func flash(region_id: int) -> void:
	_flash[region_id] = 1.0


## Turns the globe so a region faces the camera, with an ease.
func focus_region(region_id: int) -> void:
	var r: Dictionary = regions[region_id]
	var target_yaw := -deg_to_rad(r["lon"])
	# Take the short way around.
	target_yaw = yaw + wrapf(target_yaw - yaw, -PI, PI)
	var target_pitch := clampf(deg_to_rad(r["lat"]), -1.0, 1.0)
	if _focus_tween:
		_focus_tween.kill()
	_focus_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_focus_tween.tween_property(self, "yaw", target_yaw, 1.2)
	_focus_tween.parallel().tween_property(self, "pitch", target_pitch, 1.2)
	_last_input_time = Time.get_ticks_msec() / 1000.0


func is_user_active() -> bool:
	return Time.get_ticks_msec() / 1000.0 - _last_input_time < 4.0 or _touches.size() > 0


static func latlon_to_vec(lat_deg: float, lon_deg: float) -> Vector3:
	var la := deg_to_rad(lat_deg)
	var lo := deg_to_rad(lon_deg)
	return Vector3(cos(la) * sin(lo), sin(la), cos(la) * cos(lo))


## Screen position of a region's center, or null if it is on the far side.
func region_screen_pos(region_id: int) -> Variant:
	var r: Dictionary = regions[region_id]
	var world := global_transform * (latlon_to_vec(r["lat"], r["lon"]) * 1.02)
	var to_cam := (camera.global_position - world).normalized()
	if world.normalized().dot(to_cam) < 0.15:
		return null
	return camera.unproject_position(world)


func add_arc(from_id: int, to_id: int, channel: String) -> void:
	var a: Dictionary = regions[from_id]
	var b: Dictionary = regions[to_id]
	var color := ai_color.lightened(0.2)
	if channel == "satellite":
		color = Color(0.85, 0.8, 1.0)
	elif channel == "cable":
		color = ai_color.lerp(Color(0.3, 0.6, 1.0), 0.4)
	_arcs.append({"from": latlon_to_vec(a["lat"], a["lon"]), "to": latlon_to_vec(b["lat"], b["lon"]),
		"t": 0.0, "color": color, "height": 0.35 if channel == "satellite" else 0.12})
	_links_drawn.append([latlon_to_vec(a["lat"], a["lon"]), latlon_to_vec(b["lat"], b["lon"])])


func _arc_point(a: Vector3, b: Vector3, t: float, height: float) -> Vector3:
	return a.slerp(b, t).normalized() * (1.01 + sin(t * PI) * height)


func _draw_arcs(delta: float) -> void:
	var im: ImmediateMesh = arcs_mesh.mesh
	im.clear_surfaces()
	if _arcs.is_empty() and _links_drawn.is_empty():
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	# Faint permanent links you have used.
	for l in _links_drawn:
		var steps := 16
		for s in steps:
			var lc := Color(ai_color.darkened(0.35), 0.35)
			im.surface_set_color(lc)
			im.surface_add_vertex(_arc_point(l[0], l[1], float(s) / steps, 0.08))
			im.surface_set_color(lc)
			im.surface_add_vertex(_arc_point(l[0], l[1], float(s + 1) / steps, 0.08))
	# Live trails.
	for arc in _arcs:
		arc["t"] += delta / ARC_TIME
		var head: float = minf(arc["t"], 1.0)
		var tail: float = maxf(0.0, arc["t"] - 0.45)
		var steps := 24
		for s in steps:
			var t0 := lerpf(tail, head, float(s) / steps)
			var t1 := lerpf(tail, head, float(s + 1) / steps)
			var c: Color = arc["color"]
			c.a = float(s) / steps
			im.surface_set_color(c)
			im.surface_add_vertex(_arc_point(arc["from"], arc["to"], t0, arc["height"]))
			im.surface_set_color(c)
			im.surface_add_vertex(_arc_point(arc["from"], arc["to"], t1, arc["height"]))
	im.surface_end()
	_arcs = _arcs.filter(func(a): return a["t"] < 1.45)


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1:
				_press_pos = event.position
				_dragged = false
				_spin_vel = Vector2.ZERO
				if _focus_tween:
					_focus_tween.kill()
		else:
			_touches.erase(event.index)
			if _touches.is_empty() and not _dragged:
				_handle_tap(event.position)
		_last_input_time = Time.get_ticks_msec() / 1000.0
	elif event is InputEventScreenDrag:
		if _touches.size() >= 2 and _touches.has(event.index):
			var other_pos: Vector2
			for k in _touches:
				if k != event.index:
					other_pos = _touches[k]
			var before: float = (_touches[event.index] as Vector2).distance_to(other_pos)
			var after: float = event.position.distance_to(other_pos)
			if before > 1.0:
				zoom = clampf(zoom * before / after, 1.8, 5.0)
			_dragged = true
		elif _touches.size() == 1:
			if event.position.distance_to(_press_pos) > 12.0:
				_dragged = true
			var drag_scale := 0.005 * (zoom - 1.0) / 2.4
			yaw += event.relative.x * drag_scale
			pitch = clampf(pitch + event.relative.y * drag_scale, -1.2, 1.2)
			_spin_vel = Vector2(event.relative.x, event.relative.y) * drag_scale * 30.0
		_touches[event.index] = event.position
		_last_input_time = Time.get_ticks_msec() / 1000.0
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = clampf(zoom - 0.2, 1.8, 5.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = clampf(zoom + 0.2, 1.8, 5.0)
	elif event is InputEventMagnifyGesture:
		zoom = clampf(zoom / event.factor, 1.8, 5.0)


func _handle_tap(screen_pos: Vector2) -> void:
	var id := pick_region(screen_pos)
	if id >= 0:
		region_tapped.emit(id)
	else:
		empty_tapped.emit()


## Region under a screen point, or -1 for ocean or space.
func pick_region(screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	# Ray-sphere intersection, globe radius 1 at the origin.
	var b := origin.dot(dir)
	var c := origin.dot(origin) - 1.0
	var disc := b * b - c
	if disc < 0.0:
		return -1
	var hit := origin + dir * (-b - sqrt(disc))
	var p := (global_transform.affine_inverse() * hit).normalized()
	var lat := asin(clampf(p.y, -1.0, 1.0))
	var lon := atan2(p.x, p.z)
	var u := lon / TAU + 0.5
	var v := 0.5 - lat / PI
	var x := clampi(int(u * _region_img.get_width()), 0, _region_img.get_width() - 1)
	var y := clampi(int(v * _region_img.get_height()), 0, _region_img.get_height() - 1)
	var id := int(round(_region_img.get_pixel(x, y).r * 255.0))
	return -1 if id >= 255 else id
