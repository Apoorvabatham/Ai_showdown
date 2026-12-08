extends Control
## Credits (main menu): a scrollable list with the title, the 3D Fighter credit, the parody
## disclaimer and the third-party asset credits read from assets/CREDITS.md at runtime.
## Esc / B (or Enter / A) returns to the main menu.

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const CREDITS_FILE := "res://assets/CREDITS.md"

const TITLE := "AI Showdown"
const BASED_ON := "Based on 3D Fighter by Clint Christopher Canada (MIT / CC BY 4.0)"
const DISCLAIMER := "Parody. Not affiliated with or endorsed by any real person or company."
const LICENSE_NOTE := "Code: MIT  ·  Original assets: CC BY 4.0  ·  Third-party assets: CC0, except Aelia (CC-BY)"
const SCROLL_STEP := 80.0
const AUTO_SPEED := 36.0 ## pixels per second of the slow auto-scroll
const AUTO_RESUME := 4.0 ## seconds of no input before the auto-scroll resumes
const COLUMN_WIDTH := 1040.0 ## comfortable line width
const MADE_BY := [
	["Apoorva Batham", "creator"],
	["Claude", "orchestration and code"],
	["Gemini", "AI agent: stages, story, voices"],
	["OpenCode", "AI agent: characters"],
	["Kilo", "AI agent"],
	["Cline", "AI agent"],
]
const VOICES_NOTE := "Fighter voices made with Gemini"
const ENGINE_NOTE := "Made with Godot Engine"

var _scroll: ScrollContainer
var _pos := 0.0
var _idle := 0.0


func _ready() -> void:
	Audio.music(&"menu")
	var background := ColorRect.new()
	background.color = Color(0.03, 0.03, 0.05)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	UiStyle.add_backdrop(self, background)
	_build()


func _build() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 60)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 120)
	add_child(margin)
	_scroll = ScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(_scroll)
	var center := CenterContainer.new() # a centred, readable column
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(center)
	var list := VBoxContainer.new()
	list.name = "Credits"
	list.custom_minimum_size.x = COLUMN_WIDTH
	list.add_theme_constant_override("separation", 12)
	center.add_child(list)

	var title := _label(TITLE, 84, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	title.name = "Title"
	UiStyle.use_display_font([title])
	list.add_child(title)
	list.add_child(_gap(8))
	list.add_child(_heading("MADE BY"))
	for entry: Array in MADE_BY:
		var row := _label("%s   ·   %s" % [entry[0], entry[1]], 28, Color(0.9, 0.92, 0.97), HORIZONTAL_ALIGNMENT_CENTER)
		list.add_child(row)
	list.add_child(_label(VOICES_NOTE, 24, UiStyle.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(_gap(18))
	list.add_child(_heading("BASED ON"))
	list.add_child(_label(BASED_ON, 26, UiStyle.ACCENT, HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(_label(ENGINE_NOTE, 26, Color(0.9, 0.92, 0.97), HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(_gap(18))
	list.add_child(_heading("PARODY"))
	list.add_child(_label(DISCLAIMER, 22, Color(0.78, 0.8, 0.86), HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(_gap(18))
	list.add_child(_heading("ASSET CREDITS"))
	list.add_child(_label("What  —  Source  —  License", 20, Color(0.6, 0.64, 0.72), HORIZONTAL_ALIGNMENT_CENTER))
	for line in asset_credit_lines():
		list.add_child(_label(line, 20, Color(0.82, 0.84, 0.9)))
		list.add_child(_gap(4))
	list.add_child(_gap(18))
	list.add_child(_label(LICENSE_NOTE, 20, Color(0.6, 0.64, 0.72), HORIZONTAL_ALIGNMENT_CENTER))
	for section: Dictionary in CreditsRoll.GAG_SECTIONS:
		list.add_child(_gap(18))
		list.add_child(_heading(String(section["heading"]).to_upper()))
		for line: String in section["lines"]:
			list.add_child(_label(line, 22, Color(0.78, 0.8, 0.86), HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(_gap(80))

	var hint := _label("↑ ↓ / wheel  scroll     Esc / B  back", 20, Color(0.6, 0.6, 0.66))
	hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint.offset_bottom = -44
	add_child(hint)

	# Keep focus_mode = FOCUS_NONE (and never grab_focus): a focused Button eats ui_up/ui_down.
	var back := Button.new()
	back.name = "BackButton"
	back.text = "Back"
	back.custom_minimum_size = Vector2(180, 48)
	back.add_theme_font_size_override("font_size", 24)
	back.focus_mode = Control.FOCUS_NONE
	back.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	back.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	back.grow_vertical = Control.GROW_DIRECTION_BEGIN
	back.offset_right = -40
	back.offset_bottom = -30
	back.pressed.connect(_back)
	add_child(back)


func _back() -> void:
	Audio.sfx(&"ui_back", -4.0)
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


## Reads assets/CREDITS.md and turns each Markdown table row into one plain line:
## "what — source — licence". `text` is for tests; by default the file is read at runtime.
static func asset_credit_lines(text := "") -> PackedStringArray:
	if text == "":
		text = FileAccess.get_file_as_string(CREDITS_FILE)
	var lines := PackedStringArray()
	for raw in text.split("\n"):
		var row := raw.strip_edges()
		if not row.begins_with("|"):
			continue
		var cells := row.split("|")
		cells.remove_at(0) # the empty cell before the first pipe
		if cells.size() > 0 and cells[cells.size() - 1].strip_edges() == "":
			cells.remove_at(cells.size() - 1)
		if cells.size() < 5:
			continue
		var what := cells[0].strip_edges()
		var author := cells[2].strip_edges()
		var url := cells[3].strip_edges()
		var licence := cells[4].strip_edges()
		if what == "" or what == "Asset" or what.replace("-", "").replace(":", "").strip_edges() == "":
			continue # empty, the header or the separator row
		var source := author
		if url != "" and url != "—" and url != "-":
			source = (author + " " + url).strip_edges() if author != "" else url
		if source == "":
			source = "—"
		lines.append("%s — %s — %s" % [what, source, licence])
	return lines


func _process(delta: float) -> void:
	if _scroll == null:
		return
	# Anything that moved the scroll bar (wheel, drag, keys) counts as the player taking over.
	if absf(float(_scroll.scroll_vertical) - _pos) > 1.5:
		_pos = float(_scroll.scroll_vertical)
		_idle = 0.0
	_idle += delta
	if _idle >= AUTO_RESUME:
		var bar := _scroll.get_v_scroll_bar()
		_pos = minf(_pos + AUTO_SPEED * delta, maxf(bar.max_value - _scroll.size.y, 0.0))
		_scroll.scroll_vertical = int(_pos)


func _nudge(amount: float) -> void:
	_scroll.scroll_vertical = maxi(int(_scroll.scroll_vertical + amount), 0)
	_pos = float(_scroll.scroll_vertical)
	_idle = 0.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_back()
	elif event.is_action_pressed("ui_down"):
		_nudge(SCROLL_STEP)
	elif event.is_action_pressed("ui_up"):
		_nudge(-SCROLL_STEP)
	elif event.is_action_pressed("ui_page_down"):
		_nudge(_scroll.size.y * 0.8)
	elif event.is_action_pressed("ui_page_up"):
		_nudge(-_scroll.size.y * 0.8)
	elif event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_Y and absf(event.axis_value) > 0.5:
		_nudge(signf(event.axis_value) * SCROLL_STEP * 0.5)


func _label(text: String, font_size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.horizontal_alignment = align
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _gap(height: int) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size.y = height
	return gap


func _heading(text: String) -> Label:
	var heading := _label(text, 36, UiStyle.ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
	UiStyle.use_display_font([heading])
	return heading
