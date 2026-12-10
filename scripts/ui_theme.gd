class_name UITheme
extends RefCounted
## Builds the "command console" UI theme in code, so colors live in one place.

const BG := Color(0.03, 0.07, 0.13, 0.88)
const CYAN := Color(0.1, 0.95, 1.0)
const CYAN_DIM := Color(0.1, 0.5, 0.6)
const RED := Color(1.0, 0.3, 0.22)
const AMBER := Color(1.0, 0.72, 0.25)
const TEXT := Color(0.85, 0.95, 1.0)
const MUTED := Color(0.55, 0.68, 0.78)


static func mono_font() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Menlo", "SF Mono", "Roboto Mono", "DejaVu Sans Mono", "Courier New", "monospace"])
	return f


static func box(bg: Color, border: Color, radius := 14, border_w := 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(14)
	return s


static func make() -> Theme:
	var t := Theme.new()
	t.default_font_size = 24
	t.set_color("font_color", "Label", TEXT)

	t.set_stylebox("panel", "PanelContainer", box(BG, Color(CYAN_DIM, 0.7)))
	t.set_stylebox("panel", "Panel", box(BG, Color(CYAN_DIM, 0.7)))

	var normal := box(Color(0.05, 0.14, 0.22, 0.95), CYAN_DIM, 12)
	normal.set_content_margin_all(10)
	var hover := normal.duplicate()
	hover.border_color = CYAN
	var pressed := box(Color(0.05, 0.4, 0.5, 0.95), CYAN, 12)
	pressed.set_content_margin_all(10)
	var disabled := box(Color(0.04, 0.07, 0.1, 0.9), Color(0.2, 0.25, 0.3), 12)
	disabled.set_content_margin_all(10)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.48, 0.55))

	var bar_bg := box(Color(0.02, 0.05, 0.09, 1.0), Color(0.15, 0.25, 0.32), 8, 1)
	bar_bg.set_content_margin_all(0)
	var bar_fill := box(CYAN, CYAN, 8, 0)
	bar_fill.set_content_margin_all(0)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", bar_fill)
	return t


static func bar_fill(color: Color) -> StyleBoxFlat:
	var s := box(color, color, 8, 0)
	s.set_content_margin_all(0)
	return s
