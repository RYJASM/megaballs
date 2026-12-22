class_name UiKit
extends RefCounted
## Visual language: broadcast graphics. Solid graphite slabs, condensed numerals, one amber accent.
## Sizes assume a 1920x1080 canvas and stay legible after stream compression.

const INK := Color("0d0e10")
const PANEL := Color("15171b")
const PANEL_2 := Color("20242a")
const LINE := Color("343a43")
const TEXT := Color("f4f0e7")
const MUTED := Color("a9aeb6")
const AMBER := Color("ffb224")
const RED := Color("ff5a45")
const GREEN := Color("46d987")
const PLATFORM: Array[Color] = [Color("9146ff"), Color("53fc18"), Color("ff2d2d"), Color("7d8590")]
const PLATFORM_TAG: Array[String] = ["TW", "KI", "YT", "TEST"]

static var _fonts := {}
static var _theme: Theme

static func font(n := "Barlow-Medium") -> Font:
	if not _fonts.has(n):
		_fonts[n] = load("res://assets/fonts/%s.ttf" % n)
	return _fonts[n]

static func heavy() -> Font: return font("BarlowCondensed-ExtraBold")
static func bold() -> Font: return font("BarlowCondensed-Bold")
static func semi() -> Font: return font("BarlowCondensed-SemiBold")

static func box(bg: Color, pad := Vector2(18, 10), radius := 3, border := Color.TRANSPARENT, width := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad.x; s.content_margin_right = pad.x
	s.content_margin_top = pad.y; s.content_margin_bottom = pad.y
	s.border_color = border
	s.set_border_width_all(width)
	s.anti_aliasing_size = 0.7
	return s

static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 22
	t.set_color("font_color", "Label", TEXT)
	for c: String in ["Button", "OptionButton"]:
		t.set_font("font", c, font("Barlow-SemiBold"))
		t.set_font_size("font_size", c, 22)
		t.set_stylebox("normal", c, box(PANEL_2, Vector2(18, 11)))
		t.set_stylebox("hover", c, box(Color("2c323a"), Vector2(18, 11)))
		t.set_stylebox("pressed", c, box(Color("3a424d"), Vector2(18, 11)))
		t.set_stylebox("disabled", c, box(Color("181a1e"), Vector2(18, 11)))
		t.set_stylebox("focus", c, box(Color.TRANSPARENT, Vector2(18, 11), 3, AMBER, 2))
		for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			t.set_color(k, c, TEXT)
		t.set_color("font_disabled_color", c, Color("666c75"))
	for c: String in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", c, box(INK, Vector2(14, 10), 3, LINE, 1))
		t.set_stylebox("focus", c, box(Color.TRANSPARENT, Vector2(14, 10), 3, AMBER, 2))
		t.set_stylebox("read_only", c, box(Color("121316"), Vector2(14, 10), 3, LINE, 1))
		t.set_color("font_color", c, TEXT)
		t.set_color("font_placeholder_color", c, Color("7a808a"))
		t.set_color("caret_color", c, AMBER)
	t.set_stylebox("panel", "PopupMenu", box(PANEL_2, Vector2(8, 8), 3, LINE, 1))
	t.set_stylebox("hover", "PopupMenu", box(Color("3a424d"), Vector2(8, 4)))
	t.set_constant("v_separation", "PopupMenu", 10)
	t.set_font_size("font_size", "PopupMenu", 22)
	t.set_color("font_color", "PopupMenu", TEXT)
	for c: String in ["CheckButton", "CheckBox"]:
		t.set_font_size("font_size", c, 21)
		for k: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			t.set_stylebox(k, c, box(Color.TRANSPARENT, Vector2(2, 6)))
		t.set_stylebox("focus", c, box(Color.TRANSPARENT, Vector2(2, 6), 3, AMBER, 2))
		for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			t.set_color(k, c, TEXT)
	for k: String in ["checked", "checked_disabled"]:
		t.set_icon(k, "CheckButton", _switch(true))
	for k: String in ["unchecked", "unchecked_disabled"]:
		t.set_icon(k, "CheckButton", _switch(false))
	t.set_stylebox("slider", "HSlider", box(LINE, Vector2(0, 3), 2))
	t.set_stylebox("grabber_area", "HSlider", box(AMBER, Vector2(0, 3), 2))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(AMBER, Vector2(0, 3), 2))
	t.set_stylebox("scroll", "VScrollBar", box(Color.TRANSPARENT, Vector2(5, 0)))
	t.set_stylebox("grabber", "VScrollBar", box(LINE, Vector2(5, 0), 5))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(MUTED, Vector2(5, 0), 5))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(MUTED, Vector2(5, 0), 5))
	t.set_stylebox("panel", "TooltipPanel", box(PANEL_2, Vector2(12, 8), 3, LINE, 1))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", 19)
	_theme = t
	return t

static func label(text: String, size := 22, color := TEXT, f: Font = null) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if f != null:
		l.add_theme_font_override("font", f)
	return l

## Text placed straight over the 3D picture needs a soft shadow to survive bright scenes.
static func over_scene(l: Label) -> Label:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_constant_override("shadow_outline_size", 10)
	return l

static func button(text: String, on_press: Callable, primary := false, size := 22) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(func() -> void:
		Sfx.play("click", -6.0)
		on_press.call())
	b.add_theme_font_size_override("font_size", size)
	if primary:
		var pad := Vector2(size * 1.3, size * 0.42)
		b.add_theme_font_override("font", heavy())
		b.add_theme_stylebox_override("normal", box(AMBER, pad))
		b.add_theme_stylebox_override("hover", box(Color("ffc552"), pad))
		b.add_theme_stylebox_override("pressed", box(Color("e59a10"), pad))
		b.add_theme_stylebox_override("disabled", box(Color("4b4436"), pad))
		b.add_theme_stylebox_override("focus", box(Color.TRANSPARENT, pad, 3, TEXT, 3))
		for k: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(k, INK)
		b.add_theme_color_override("font_disabled_color", Color("8d8676"))
	return b

static func panel(pad := Vector2(24, 20), alpha := 0.94) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(Color(PANEL, alpha), pad, 4))
	return p

static func hbox(gap := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	return h

static func vbox(gap := 12) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", gap)
	return v

static func spacer(expand := true, min_size := Vector2.ZERO) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size = min_size
	if expand:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c

static func badge(platform: int, size := 18) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(PLATFORM[platform], Vector2(size * 0.42, size * 0.08), 2))
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(label(PLATFORM_TAG[platform], size, INK if platform == 1 else Color.WHITE, bold()))
	return p

static func field(title: String, control: Control, hint := "") -> VBoxContainer:
	var v := vbox(6)
	v.add_child(label(title, 19, MUTED, font("Barlow-SemiBold")))
	v.add_child(control)
	if hint != "":
		var h := label(hint, 18, MUTED)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(h)
	return v

## Drop-down bound to a settings key. `items` is [[value, label], ...].
static func options(key: String, items: Array, on_change := Callable()) -> OptionButton:
	var o := OptionButton.new()
	for i in items.size():
		o.add_item(items[i][1])
		if items[i][0] == Settings.value(key):
			o.select(i)
	o.item_selected.connect(func(i: int) -> void:
		Sfx.play("click", -8.0)
		Settings.put(key, items[i][0])
		if on_change.is_valid():
			on_change.call())
	return o

static func entry(key: String, placeholder := "", secret := false) -> LineEdit:
	var e := LineEdit.new()
	e.text = str(Settings.value(key))
	e.placeholder_text = placeholder
	e.secret = secret
	e.context_menu_enabled = not secret
	e.text_changed.connect(func(t: String) -> void: Settings.put(key, t))
	return e

## On/off switch drawn in code: amber with the knob right, or an outlined track with the knob left.
static func _switch(on: bool) -> ImageTexture:
	const W := 54
	const H := 28
	var im := Image.create_empty(W, H, false, Image.FORMAT_RGBA8)
	var knob := Vector2(W - H * 0.5 if on else H * 0.5, H * 0.5)
	for y in H:
		for x in W:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(Vector2(clampf(p.x, H * 0.5, W - H * 0.5), H * 0.5)) - H * 0.5 + 1.0
			var c := AMBER if on else Color(0.30, 0.33, 0.39)
			if not on:
				c = c.lerp(Color(INK, 1.0), clampf(-d - 2.0, 0.0, 1.0))
			c.a = clampf(0.5 - d, 0.0, 1.0)
			var kd := p.distance_to(knob) - (H * 0.5 - 6.0)
			c = c.lerp(INK if on else Color(0.62, 0.65, 0.70), clampf(0.5 - kd, 0.0, 1.0)) if kd < 0.5 else c
			im.set_pixel(x, y, c)
	return ImageTexture.create_from_image(im)

static func toggle(key: String, text: String, on_change := Callable()) -> CheckButton:
	var c := CheckButton.new()
	c.text = text
	c.button_pressed = Settings.value(key)
	c.toggled.connect(func(v: bool) -> void:
		Settings.put(key, v)
		if on_change.is_valid():
			on_change.call())
	return c

static func number(key: String, lo: int, hi: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = str(Settings.value(key))
	e.custom_minimum_size.x = 84
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	var commit := func() -> void:
		var v := clampi(e.text.to_int(), lo, hi)
		e.text = str(v)
		Settings.put(key, v)
	e.text_submitted.connect(func(_t: String) -> void: commit.call())
	e.focus_exited.connect(commit)
	e.text_changed.connect(func(t: String) -> void:
		if t.is_valid_int(): Settings.put(key, clampi(t.to_int(), lo, hi)))
	return e

static func clock(seconds: float) -> String:
	var s := maxi(int(ceil(seconds)), 0)
	return "%d:%02d" % [s / 60, s % 60]

static func clock_ms(seconds: float) -> String:
	return "%d:%05.2f" % [int(seconds) / 60, fmod(seconds, 60.0)]
