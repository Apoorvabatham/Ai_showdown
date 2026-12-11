class_name FightHud
extends CanvasLayer
## Fight HUD: health bars with a delayed damage trail, round-win pips, timer, combo
## counters, callouts, center announcements, super meters and the super flash, the match
## result menu, and the pause menu.
## Runs while the tree is paused (process_mode = Always) so menus work.

signal rematch_pressed
signal restart_pressed
signal character_select_pressed
signal main_menu_pressed

const HOW_TO_PLAY_SCRIPT := preload("res://scripts/ui/how_to_play.gd")
const TRAIL_DELAY := 0.45
const TRAIL_DRAIN_TIME := 0.35
const PIP_SIZE := Vector2(22, 22)
const PIP_OFF := Color(0.15, 0.15, 0.18)
const PIP_ON := Color(1.0, 0.8, 0.15)
const LEVEL_NAMES := ["High", "Mid", "Low", "Overhead"]
const METER_SIZE := Vector2(360, 18)
const METER_COLOR := Color(0.25, 0.6, 1.0)
const METER_FULL_COLOR := Color(1.0, 0.8, 0.2)
const SUPER_DIM := 0.45
## Super cut-ins (tools/render_cutins.gd): the face slides across a band of speed lines.
const CUTIN_DIR := "res://assets/ui/cutins/"
const CUTIN_HEIGHT := 300.0 # band height at the 1920×1080 design size
const CUTIN_FACE_SCALE := 1.45 # the face image is this much taller than the band (cropped)
const CUTIN_FACE_WIDTH := CUTIN_HEIGHT * CUTIN_FACE_SCALE * 1024.0 / 400.0 # the images are 1024×400
const CUTIN_EYE_LINE := 0.4 # the eyes' height in the images (from the top)
const CUTIN_TIME := 0.62 # seconds the band stays open (the super freeze is 0.75 s)
const CUTIN_SHADER := """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(1.0);
uniform float direction = 1.0; // +1 streaks run left to right, -1 right to left
void fragment() {
	float row = floor(UV.y * 48.0);
	float h = fract(sin(row * 91.7) * 43758.5);
	float x = fract(UV.x * (0.8 + h * 1.6) - direction * TIME * (1.6 + h * 2.4) + h * 7.0);
	float streak = smoothstep(0.62, 0.7, x) * smoothstep(1.0, 0.86, x) * step(0.35, h);
	float edge = 1.0 - pow(abs(UV.y - 0.5) * 2.0, 6.0);
	vec3 base = mix(vec3(0.02, 0.01, 0.05), tint.rgb * 0.35, edge * 0.8);
	COLOR = vec4(mix(base, tint.rgb, streak * 0.75), 0.94);
}
"""
## Numpad digits as arrows, for move notation.
## Callout colours, matching each event's effect colour in FightFx; others use NOTE_COLOR.
const NOTE_COLOR := Color(1.0, 0.62, 0.2)
const NOTE_COLORS := {
	"INTERRUPT!": Color(1.0, 0.36, 0.22),
	"TANKED IT!": Color(0.5, 1.0, 0.45),
	"COMEBACK!": Color(0.5, 1.0, 0.82),
	"ESCAPED!": Color(0.55, 0.8, 1.0),
}
const NOTE_POP := 1.35 # a callout starts this much larger and settles
const CENTER_DEFAULT_COLOR := Color(1.0, 0.9, 0.3)
const SUB_DEFAULT_COLOR := Color(1.0, 1.0, 1.0)
## Short funny round-end lines keyed by winner fighter id.
const KO_SUBTITLES := {
	&"ram": "Shipped.",
	&"donald": "Tremendous.",
	&"jensen": "Accelerated.",
	&"xi": "Harmonised.",
	&"zuckerbot": "Engagement up.",
	&"dario": "Responsibly scaled.",
	&"yann": "Not even intelligent.",
	&"geoff": "Told you so.",
	&"sundar": "Indexed.",
	&"tesla": "Two weeks early.",
	&"algorithm": "Optimised.",
}
const TIME_SUBTITLES := {
	&"ram": "Ran out the runway.",
	&"donald": "Stalled the count.",
	&"jensen": "Outlasted the clock.",
	&"xi": "Five-year plan complete.",
	&"zuckerbot": "Won on watch time.",
	&"dario": "Safety review passed.",
	&"yann": "Still not impressed.",
	&"geoff": "Clock's ticking.",
	&"sundar": "Cached the lead.",
	&"tesla": "Next quarter, definitely.",
	&"algorithm": "Converged on time.",
}

const ARROWS :={"1": "↙", "2": "↓", "3": "↘", "4": "←", "6": "→", "7": "↖", "8": "↑", "9": "↗"}

@onready var p1_health: ProgressBar = %P1Health
@onready var p2_health: ProgressBar = %P2Health
@onready var p1_trail: ProgressBar = %P1Trail
@onready var p2_trail: ProgressBar = %P2Trail
@onready var p1_name: Label = %P1Name
@onready var p2_name: Label = %P2Name
@onready var p1_pips: HBoxContainer = %P1Pips
@onready var p2_pips: HBoxContainer = %P2Pips
@onready var p1_combo: Label = %P1Combo
@onready var p2_combo: Label = %P2Combo
@onready var p1_note: Label = %P1Note
@onready var p2_note: Label = %P2Note
@onready var timer_label: Label = %TimerLabel
@onready var center_label: Label = %CenterLabel
@onready var sub_label: Label = %SubLabel
@onready var result_panel: Control = %ResultPanel
@onready var debug_label: Label = %DebugLabel
@onready var pause_menu: Control = %PauseMenu
@onready var move_list_panel: Control = %MoveListPanel
@onready var move_list_label: Label = %MoveListLabel

var _move_list_grid: GridContainer
var _trail_tweens := {}
var _note_tweens := {} # note label -> its tween
var _announce_tween: Tween
var _announce_flash: ColorRect
var _fighters: Array[Fighter] = []
var _last_wins: Array[int] = [0, 0]
var _last_winner: Fighter
var _letterbox: Array[ColorRect] = []
var _top_shade: TextureRect
var _bottom_shade: TextureRect
var _cinematic_tween: Tween
var _meter_root: Control
var _meters: Array[ProgressBar] = []
var _meter_labels: Array[Label] = []
var _super_dim: ColorRect
var _super_label: Label
var _super_tween: Tween
var _cutin_band: Control # clips the face to the band
var _cutin_lines: ColorRect
var _cutin_face: TextureRect
var _cutin_edges: Array[ColorRect] = []
var _cutin_tween: Tween
var _cutins := {} # player index -> [Texture2D or null, colour], from prepare_cutin()
var _score_label: Label
var _bonus_label: Label
var _bonus_tween: Tween
var _quote_label: Label # intro lines and win quotes, under the announcement
var _quote_tween: Tween
var _cinematic := false


func _ready() -> void:
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		bar.anchor_top = 0.0 if top else 1.0
		bar.anchor_bottom = 0.0 if top else 1.0
		bar.size_flags_horizontal = Control.SIZE_FILL
		add_child(bar)
		move_child(bar, 0)
		_letterbox.append(bar)
	_set_letterbox(0.0)
	_style_top()
	_build_super_flash()
	_build_announce_flash()
	_build_meters()
	_build_score()
	_build_quote()
	%RematchButton.pressed.connect(func() -> void: rematch_pressed.emit())
	%ResultSelectButton.pressed.connect(func() -> void: character_select_pressed.emit())
	%ResultMenuButton.pressed.connect(func() -> void: main_menu_pressed.emit())
	%ResumeButton.pressed.connect(hide_pause)
	%RestartButton.pressed.connect(func() -> void:
		hide_pause()
		restart_pressed.emit())
	%MoveListButton.toggled.connect(func(on: bool) -> void: move_list_panel.visible = on)
	%HowToPlayButton.pressed.connect(show_how_to_play)
	%PauseSelectButton.pressed.connect(func() -> void: character_select_pressed.emit())
	%PauseMenuButton.pressed.connect(func() -> void: main_menu_pressed.emit())


## Builds a vertical dark edge gradient behind the top or bottom HUD bars.
func _make_shade(node_name: String, offsets: PackedFloat32Array, colors: PackedColorArray, bottom_edge: bool) -> TextureRect:
	var shade := TextureRect.new()
	shade.name = node_name
	var grad := Gradient.new()
	grad.offsets = offsets
	grad.colors = colors
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	tex.width = 4
	tex.height = 64
	shade.texture = tex
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.anchor_right = 1.0
	if bottom_edge:
		shade.anchor_top = 1.0
		shade.anchor_bottom = 1.0
		shade.offset_top = -140.0
	else:
		shade.offset_bottom = 230.0
	add_child(shade)
	return shade


## Arcade look for the top bar: a dark band behind it (names stay readable over bright
## stages), flat slanted health bars, a glass timer and the display font on the names.
func _style_top() -> void:
	var dark := Color(0.01, 0.0, 0.04, 0.78)
	var mid := Color(0.01, 0.0, 0.04, 0.45)
	var clear := Color(0.01, 0.0, 0.04, 0.0)
	_top_shade = _make_shade("TopShade", PackedFloat32Array([0.0, 0.55, 1.0]), PackedColorArray([dark, mid, clear]), false)
	move_child(_top_shade, 0)
	_bottom_shade = _make_shade("BottomShade", PackedFloat32Array([0.0, 0.45, 1.0]), PackedColorArray([clear, mid, dark]), true)
	move_child(_bottom_shade, 1)
	# Slanted, flat bars (P1's lean right, P2's left) with a thin light frame.
	for pair in [[p1_health, p1_trail, 1.0], [p2_health, p2_trail, -1.0]]:
		var health: ProgressBar = pair[0]
		var trail: ProgressBar = pair[1]
		var lean: float = pair[2] * 0.35
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(1.0, 0.82, 0.2)
		fill.skew = Vector2(lean, 0)
		health.add_theme_stylebox_override("fill", fill)
		var trail_fill := StyleBoxFlat.new()
		trail_fill.bg_color = Color(0.95, 0.2, 0.22)
		trail_fill.skew = Vector2(lean, 0)
		trail.add_theme_stylebox_override("fill", trail_fill)
		var back := StyleBoxFlat.new()
		back.bg_color = Color(0.03, 0.035, 0.05, 0.85)
		back.set_border_width_all(2)
		back.border_color = Color(1, 1, 1, 0.55)
		back.skew = Vector2(lean, 0)
		trail.add_theme_stylebox_override("background", back)
	var timer_box := StyleBoxFlat.new()
	timer_box.bg_color = Color(0.03, 0.035, 0.05, 0.85)
	timer_box.set_border_width_all(2)
	timer_box.border_color = Color(1, 1, 1, 0.55)
	timer_box.set_corner_radius_all(3)
	timer_box.content_margin_left = 10
	timer_box.content_margin_right = 10
	var timer_panel := timer_label.get_parent() as PanelContainer
	if timer_panel:
		timer_panel.add_theme_stylebox_override("panel", timer_box)
	UiStyle.use_display_font([p1_name, p2_name, timer_label, p1_combo, p2_combo, center_label, sub_label, p1_note, p2_note])
	UiStyle.use_glass(get_node_or_null("PauseMenu/Center/Row/Panel"), 36.0)
	UiStyle.use_glass(move_list_panel, 32.0)
	%MoveListButton.text = "Controls"
	_build_move_list()


## The friendly controls card, from the pause menu ("How to play"). The first-launch
## card is opened by FightManager before the first fight; both share HowToPlay.
func show_how_to_play():
	var existing := get_node_or_null("HowToPlay")
	if existing:
		return existing
	var screen = HOW_TO_PLAY_SCRIPT.new()
	screen.name = "HowToPlay"
	add_child(screen)
	return screen


## `p2_tag` labels P2: "CPU", "P2" (versus, which also tags P1) or "Dummy".
func setup(p1: Fighter, p2: Fighter, rounds_to_win: int, p2_tag: String = "CPU") -> void:
	_fighters = [p1, p2]
	_last_wins = [0, 0]
	_last_winner = null
	p1_name.text = "%s (P1)" % p1.data.display_name if p2_tag == "P2" else p1.data.display_name
	p2_name.text = "%s (%s)" % [p2.data.display_name, p2_tag]
	_bind_health(p1, p1_health, p1_trail)
	_bind_health(p2, p2_health, p2_trail)
	_bind_meter(p1, 0)
	_bind_meter(p2, 1)
	# A combo is shown on the attacker's side, so P2's hits taken appear under P1.
	p2.combo_changed.connect(_on_combo_changed.bind(p1_combo))
	p1.combo_changed.connect(_on_combo_changed.bind(p2_combo))
	for pips in [p1_pips, p2_pips]:
		for i in rounds_to_win:
			pips.add_child(_make_pip())
	_fill_move_list(p1.data)
	for label in [p1_combo, p2_combo, p1_note, p2_note, center_label, sub_label]:
		label.text = ""


# --- Announcements & timer -------------------------------------------------------

## Big center text with an optional second line. `pop` scales it in; round calls,
## FIGHT!, K.O.! and TIME! get a punchier scale pop, flash and per-winner subtitle.
func announce(text: String, sub: String = "", pop: bool = false) -> void:
	_stinger_for(text, sub)
	var formatted := _format_announcement(text, sub)
	var title: String = formatted[0]
	var subtitle: String = formatted[1]
	var kind: StringName = formatted[2]
	center_label.text = title
	sub_label.text = subtitle
	sub_label.visible = subtitle != "" # an empty line would push the title up
	if _cinematic:
		center_label.add_theme_font_size_override("font_size", 56 if subtitle != "" else 70)
		sub_label.add_theme_font_size_override("font_size", 30)
	if _announce_tween:
		_announce_tween.kill()
	if _announce_flash:
		_announce_flash.visible = false
	center_label.scale = Vector2.ONE
	center_label.modulate = Color.WHITE
	sub_label.scale = Vector2.ONE
	sub_label.modulate = Color.WHITE
	_apply_announce_colors(kind, title, sub)
	var should_pop := pop or kind != &"other"
	if should_pop and title != "":
		center_label.pivot_offset = _label_center(center_label)
		sub_label.pivot_offset = _label_center(sub_label)
		_animate_announcement(kind, subtitle != "")


func _format_announcement(text: String, sub: String) -> Array:
	if text == "FINAL ROUND" or text.begins_with("ROUND "):
		return [text, sub, &"round"]
	if text == "FIGHT!":
		return [text, sub, &"fight"]
	if text == "K.O." or text == "K.O.!":
		var winner_id := _round_winner_id()
		var quip: String = KO_SUBTITLES.get(winner_id, "")
		if sub == "PERFECT":
			return ["K.O.!", "PERFECT!  " + quip if quip != "" else "PERFECT!", &"ko"]
		if sub == "":
			return ["K.O.!", quip, &"ko"]
		return ["K.O.!", sub, &"ko"]
	if text == "DOUBLE K.O." or text == "DOUBLE K.O.!":
		return ["DOUBLE K.O.!", "DRAW — BOTH DOWN" if sub == "DRAW" or sub == "" else sub, &"ko"]
	if text == "TIME" or text == "TIME!":
		var winner_id := _round_winner_id()
		var quip: String = TIME_SUBTITLES.get(winner_id, "")
		if sub == "DRAW":
			return ["TIME!", "DRAW — DEADLOCK", &"time"]
		if sub == "PERFECT":
			return ["TIME!", "PERFECT!  " + quip if quip != "" else "PERFECT!", &"time"]
		if sub == "":
			return ["TIME!", quip, &"time"]
		return ["TIME!", sub, &"time"]
	return [text, sub, &"other"]


func _round_winner_id() -> StringName:
	if _last_winner and _last_winner.data:
		return _last_winner.data.id
	if _fighters.size() >= 2:
		if _fighters[0].health <= 0 and _fighters[1].health > 0:
			return _fighters[1].data.id
		if _fighters[1].health <= 0 and _fighters[0].health > 0:
			return _fighters[0].data.id
	return &""


func _apply_announce_colors(kind: StringName, title: String, raw_sub: String) -> void:
	var title_color := CENTER_DEFAULT_COLOR
	var sub_color := SUB_DEFAULT_COLOR
	match kind:
		&"round":
			title_color = Color(1.0, 0.65, 0.22) if title == "FINAL ROUND" else CENTER_DEFAULT_COLOR
		&"fight":
			title_color = Color(1.0, 0.94, 0.35)
		&"ko":
			title_color = Color(1.0, 0.36, 0.2)
			sub_color = Color(0.45, 0.96, 1.0) if raw_sub == "PERFECT" else Color(1.0, 0.95, 0.7)
		&"time":
			title_color = Color(0.45, 0.92, 1.0)
			sub_color = Color(0.45, 0.96, 1.0) if raw_sub == "PERFECT" else Color(0.92, 0.96, 1.0)
	center_label.add_theme_color_override("font_color", title_color)
	sub_label.add_theme_color_override("font_color", sub_color)


func _animate_announcement(kind: StringName, has_sub: bool) -> void:
	_announce_tween = create_tween()
	if _cinematic or kind == &"other":
		var start_scale := 1.45 if _cinematic else 1.6
		center_label.scale = Vector2(start_scale, start_scale)
		center_label.modulate = Color(1.6, 1.6, 1.6, 1.0)
		_announce_tween.tween_property(center_label, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_announce_tween.parallel().tween_property(center_label, "modulate", Color.WHITE, 0.16)
		if has_sub:
			sub_label.scale = Vector2(1.18, 1.18)
			sub_label.modulate.a = 0.0
			_announce_tween.parallel().tween_property(sub_label, "scale", Vector2.ONE, 0.15).set_delay(0.05).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			_announce_tween.parallel().tween_property(sub_label, "modulate:a", 1.0, 0.12).set_delay(0.05)
		return
	var punch := 1.8 if kind == &"round" else 2.15
	var flash_tint := Color(1.0, 0.92, 0.6, 0.18)
	if kind == &"fight":
		flash_tint = Color(1.0, 0.95, 0.72, 0.28)
	elif kind == &"ko":
		flash_tint = Color(1.0, 0.38, 0.22, 0.30)
	elif kind == &"time":
		flash_tint = Color(0.55, 0.88, 1.0, 0.24)
	center_label.scale = Vector2(punch, punch)
	center_label.modulate = Color(2.3, 2.1, 1.7, 1.0)
	if _announce_flash:
		_announce_flash.color = flash_tint
		_announce_flash.visible = true
	_announce_tween.tween_property(center_label, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_announce_tween.parallel().tween_property(center_label, "modulate", Color.WHITE, 0.17)
	if _announce_flash:
		_announce_tween.parallel().tween_property(_announce_flash, "color:a", 0.0, 0.19)
	if has_sub:
		sub_label.scale = Vector2(0.82, 0.82)
		sub_label.modulate.a = 0.0
		_announce_tween.parallel().tween_property(sub_label, "scale", Vector2.ONE, 0.14).set_delay(0.06).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_announce_tween.parallel().tween_property(sub_label, "modulate:a", 1.0, 0.10).set_delay(0.06)
	_announce_tween.tween_callback(func() -> void:
		if _announce_flash:
			_announce_flash.visible = false)
	var hold := 0.50 if kind == &"fight" else 0.92
	_announce_tween.tween_interval(hold)
	_announce_tween.tween_property(center_label, "modulate:a", 0.0, 0.22)
	if kind == &"fight" or kind == &"round":
		_announce_tween.parallel().tween_property(center_label, "scale", Vector2(1.14, 1.14), 0.22)
	if has_sub:
		_announce_tween.parallel().tween_property(sub_label, "modulate:a", 0.0, 0.22)


func _label_center(label: Label) -> Vector2:
	var min_sz := label.get_combined_minimum_size()
	return Vector2(maxf(label.size.x, min_sz.x), maxf(label.size.y, min_sz.y)) * 0.5


func _build_announce_flash() -> void:
	_announce_flash = ColorRect.new()
	_announce_flash.name = "AnnounceFlash"
	_announce_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_announce_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_announce_flash.color = Color(1.0, 0.95, 0.8, 0.0)
	_announce_flash.visible = false
	add_child(_announce_flash)
	move_child(_announce_flash, $Margin.get_index())
	center_label.resized.connect(func() -> void: center_label.pivot_offset = _label_center(center_label))
	sub_label.resized.connect(func() -> void: sub_label.pivot_offset = _label_center(sub_label))


## Plays the synthesized announcer stinger that matches a center call-out ("ROUND N",
## "FIGHT!", "K.O.", "TIME", "PERFECT"). Looked up at run time (this script also compiles
## where autoload names aren't known). Queues "perfect" after the round-end stinger so they
## never overlap.
func _stinger_for(text: String, sub: String) -> void:
	if text == "":
		return
	var audio := get_tree().root.get_node_or_null("Audio")
	if audio == null:
		return
	var primary: Array = []
	var base := text.trim_suffix("!")
	if base.begins_with("ROUND ") or base == "FINAL ROUND":
		primary = [&"round_start", -2.0]
	elif text == "FIGHT!":
		primary = [&"fight_go", -1.0]
	elif base == "TIME":
		primary = [&"time_up", -3.0]
	elif base == "K.O." or base == "DOUBLE K.O.":
		primary = [&"ko_boom", -1.0]
	if sub == "PERFECT" and not primary.is_empty():
		audio.stinger_sequence([primary, [&"perfect", -4.0]])
	elif sub == "PERFECT":
		audio.stinger(&"perfect", -4.0)
	elif not primary.is_empty():
		audio.stinger(primary[0], primary[1])


func set_timer_text(text: String) -> void:
	timer_label.text = text
	timer_label.modulate = Color.WHITE


func set_timer(seconds: int) -> void:
	timer_label.text = "%02d" % maxi(seconds, 0)
	timer_label.modulate = Color(1, 0.3, 0.25) if seconds <= 10 else Color.WHITE


func set_round_wins(wins: Array[int]) -> void:
	var p1_gained := wins.size() >= 2 and wins[0] > _last_wins[0]
	var p2_gained := wins.size() >= 2 and wins[1] > _last_wins[1]
	if p1_gained != p2_gained and _fighters.size() >= 2:
		_last_winner = _fighters[0] if p1_gained else _fighters[1]
	elif wins.size() >= 2 and wins[0] == 0 and wins[1] == 0:
		_last_winner = null
	_last_wins = wins.duplicate()
	for side in 2:
		var pips: HBoxContainer = p1_pips if side == 0 else p2_pips
		for i in pips.get_child_count():
			# P2's pips fill from the right edge inward.
			var index := i if side == 0 else pips.get_child_count() - 1 - i
			var lit := index < wins[side]
			((pips.get_child(i) as Panel).get_theme_stylebox("panel") as StyleBoxFlat).bg_color = PIP_ON if lit else PIP_OFF


## Short callout ("INTERRUPT!", "ESCAPED!") under a player's side: pops in, holds, fades out.
func note(player_index: int, text: String) -> void:
	var label := p1_note if player_index == 0 else p2_note
	if _note_tweens.has(label):
		(_note_tweens[label] as Tween).kill() # an older note's fade would dim this one
	label.text = text
	label.add_theme_color_override("font_color", NOTE_COLORS.get(text, NOTE_COLOR))
	label.modulate.a = 1.0
	label.pivot_offset = Vector2(0.0 if player_index == 0 else label.size.x, label.size.y * 0.5)
	label.scale = Vector2.ONE * NOTE_POP
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.7)
	tween.tween_property(label, "modulate:a", 0.0, 0.4)
	_note_tweens[label] = tween


func set_debug_text(text: String) -> void:
	debug_label.text = text


# --- Arcade -----------------------------------------------------------------------

func set_score(value: int) -> void:
	_score_label.visible = true
	_score_label.text = "SCORE  %07d" % value


## Bonus breakdown in the lower middle of the screen, fading out after a moment.
func show_bonus(lines: Array) -> void:
	_bonus_label.text = "\n".join(lines)
	if _bonus_tween:
		_bonus_tween.kill()
	_bonus_label.modulate.a = 1.0
	_bonus_tween = create_tween()
	_bonus_tween.tween_interval(2.6)
	_bonus_tween.tween_property(_bonus_label, "modulate:a", 0.0, 0.5)


## Relabels the result menu (Arcade): an empty label hides that button.
func configure_result(primary: String, middle: String, last: String) -> void:
	for pair in [[%RematchButton, primary], [%ResultSelectButton, middle], [%ResultMenuButton, last]]:
		var button: Button = pair[0]
		button.visible = pair[1] != ""
		if pair[1] != "":
			button.text = pair[1]


func _build_score() -> void:
	_score_label = Label.new()
	_score_label.add_theme_font_size_override("font_size", 28)
	_score_label.add_theme_constant_override("outline_size", 8)
	_score_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_score_label.add_theme_color_override("font_color", METER_FULL_COLOR)
	_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_score_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_score_label.offset_top = 128
	_score_label.visible = false
	_score_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_score_label)
	_bonus_label = Label.new()
	_bonus_label.add_theme_font_size_override("font_size", 40)
	_bonus_label.add_theme_constant_override("outline_size", 10)
	_bonus_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_bonus_label.add_theme_color_override("font_color", METER_FULL_COLOR)
	_bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bonus_label.anchor_left = 0.0
	_bonus_label.anchor_right = 1.0
	_bonus_label.anchor_top = 0.62
	_bonus_label.anchor_bottom = 0.62
	_bonus_label.modulate.a = 0.0
	_bonus_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bonus_label)


# --- Super meter & super flash -----------------------------------------------------

## Dims the screen and calls out the super's name on the attacker's side.
## Remembers player `index`'s cut-in for their supers (loaded at the start of the fight so
## a super never waits on a file).
func prepare_cutin(index: int, character: CharacterData, alt: bool) -> void:
	var path := CUTIN_DIR + String(character.id) + ("_alt" if alt else "") + ".png"
	_cutins[index] = [load(path) if ResourceLoader.exists(path) else null, character.placeholder_color]


func super_flash(player_index: int, move_name: String) -> void:
	_play_cutin(player_index)
	_super_label.text = move_name.to_upper()
	_super_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if player_index == 0 else HORIZONTAL_ALIGNMENT_RIGHT
	if _super_tween:
		_super_tween.kill()
	_super_label.pivot_offset = Vector2(0.0 if player_index == 0 else _super_label.size.x, _super_label.size.y / 2.0)
	_super_label.scale = Vector2(1.5, 1.5)
	_super_tween = create_tween().set_parallel()
	_super_tween.tween_property(_super_dim, "color:a", SUPER_DIM, 0.08)
	_super_tween.tween_property(_super_label, "modulate:a", 1.0, 0.08)
	_super_tween.tween_property(_super_label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_super_tween.tween_property(_super_dim, "color:a", 0.0, 0.25).set_delay(0.6)
	_super_tween.tween_property(_super_label, "modulate:a", 0.0, 0.4).set_delay(1.1)


## The band snaps open across the middle of the screen, the face slides in from the
## player's side and drifts, then the band closes so the camera's close-up plays out.
func _play_cutin(player_index: int) -> void:
	var cutin: Array = _cutins.get(player_index, [null, Color.WHITE])
	if cutin[0] == null:
		return
	var p1 := player_index == 0
	var color: Color = (cutin[1] as Color).lerp(Color.WHITE, 0.2)
	_cutin_face.texture = cutin[0]
	_cutin_face.flip_h = not p1 # the images look right; P2's look left
	(_cutin_lines.material as ShaderMaterial).set_shader_parameter("tint", color)
	(_cutin_lines.material as ShaderMaterial).set_shader_parameter("direction", 1.0 if p1 else -1.0)
	for edge in _cutin_edges:
		edge.color = color
	var width := _cutin_band.size.x
	var rest := 40.0 if p1 else width - 40.0 - CUTIN_FACE_WIDTH
	var start := -CUTIN_FACE_WIDTH if p1 else width
	var drift := 60.0 if p1 else -60.0
	if _cutin_tween:
		_cutin_tween.kill()
	_cutin_band.visible = true
	_cutin_band.scale = Vector2(1.0, 0.0)
	_cutin_face.position.x = start
	_cutin_face.modulate.a = 1.0
	_cutin_tween = create_tween().set_parallel()
	_cutin_tween.tween_property(_cutin_band, "scale:y", 1.0, 0.07).set_ease(Tween.EASE_OUT)
	_cutin_tween.tween_property(_cutin_face, "position:x", rest, 0.13).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_cutin_tween.tween_property(_cutin_face, "position:x", rest + drift, CUTIN_TIME - 0.13).set_delay(0.13)
	_cutin_tween.tween_property(_cutin_band, "scale:y", 0.0, 0.09).set_delay(CUTIN_TIME).set_ease(Tween.EASE_IN)
	_cutin_tween.chain().tween_callback(func() -> void: _cutin_band.visible = false)


func _build_super_flash() -> void:
	_super_dim = ColorRect.new()
	_super_dim.color = Color(0.02, 0.0, 0.06, 0.0)
	_super_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_super_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_super_dim)
	move_child(_super_dim, 0)
	_super_label = Label.new()
	_super_label.add_theme_font_size_override("font_size", 64)
	_super_label.add_theme_color_override("font_color", METER_FULL_COLOR)
	_super_label.add_theme_constant_override("outline_size", 14)
	_super_label.add_theme_color_override("font_outline_color", Color(0.25, 0.05, 0.0))
	_super_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_super_label.anchor_left = 0.0
	_super_label.anchor_right = 1.0
	_super_label.anchor_top = 0.26
	_super_label.anchor_bottom = 0.26
	_super_label.offset_left = 80
	_super_label.offset_right = -80
	_super_label.modulate.a = 0.0
	add_child(_super_label)

	_cutin_band = Control.new()
	_cutin_band.clip_contents = true
	_cutin_band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cutin_band.anchor_left = 0.0
	_cutin_band.anchor_right = 1.0
	_cutin_band.anchor_top = 0.47
	_cutin_band.anchor_bottom = 0.47
	_cutin_band.offset_top = -CUTIN_HEIGHT / 2.0
	_cutin_band.offset_bottom = CUTIN_HEIGHT / 2.0
	_cutin_band.visible = false
	add_child(_cutin_band)
	move_child(_cutin_band, _super_label.get_index()) # under the move name
	_cutin_band.resized.connect(func() -> void: _cutin_band.pivot_offset = _cutin_band.size / 2.0)
	_cutin_lines = ColorRect.new()
	_cutin_lines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cutin_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = CUTIN_SHADER
	var material := ShaderMaterial.new()
	material.shader = shader
	_cutin_lines.material = material
	_cutin_band.add_child(_cutin_lines)
	_cutin_face = TextureRect.new()
	_cutin_face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cutin_face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_cutin_face.size = Vector2(CUTIN_FACE_WIDTH, CUTIN_HEIGHT * CUTIN_FACE_SCALE)
	_cutin_face.position.y = CUTIN_HEIGHT * 0.5 - CUTIN_HEIGHT * CUTIN_FACE_SCALE * CUTIN_EYE_LINE # eyes on the band's middle
	_cutin_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cutin_band.add_child(_cutin_face)
	for top in [true, false]:
		var edge := ColorRect.new()
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.anchor_right = 1.0
		edge.anchor_top = 0.0 if top else 1.0
		edge.anchor_bottom = edge.anchor_top
		edge.offset_top = 0.0 if top else -4.0
		edge.offset_bottom = 4.0 if top else 0.0
		_cutin_band.add_child(edge)
		_cutin_edges.append(edge)


## Meters sit in the bottom corners; P2's fills from the right.
func _build_meters() -> void:
	_meter_root = Control.new()
	_meter_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_meter_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_meter_root)
	for side in 2:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		_meter_root.add_child(box)
		var right := side == 1
		box.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT if right else Control.PRESET_BOTTOM_LEFT)
		box.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
		box.grow_vertical = Control.GROW_DIRECTION_BEGIN
		box.offset_left = -40.0 - METER_SIZE.x if right else 40.0
		box.offset_right = -40.0 if right else 40.0 + METER_SIZE.x
		box.offset_top = -34.0 - METER_SIZE.y - 30.0
		box.offset_bottom = -34.0
		var label := Label.new()
		label.text = "SUPER"
		label.add_theme_font_size_override("font_size", 24)
		label.add_theme_constant_override("outline_size", 7)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
		box.add_child(label)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = METER_SIZE
		bar.show_percentage = false
		bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN if right else ProgressBar.FILL_BEGIN_TO_END
		var background := StyleBoxFlat.new()
		background.bg_color = Color(0.06, 0.06, 0.09, 0.85)
		background.set_border_width_all(2)
		background.border_color = Color(1, 1, 1, 0.45)
		var fill := StyleBoxFlat.new()
		fill.bg_color = METER_COLOR
		bar.add_theme_stylebox_override("background", background)
		bar.add_theme_stylebox_override("fill", fill)
		box.add_child(bar)
		_meters.append(bar)
		_meter_labels.append(label)


func _bind_meter(fighter: Fighter, side: int) -> void:
	var bar := _meters[side]
	bar.max_value = Fighter.MAX_METER
	# Fighters with a power-up stance (Mira) also show their focus level as pips.
	var has_focus := fighter.data.moves.any(func(move: MoveData) -> bool: return move.focus_gain > 0)
	var update := func(current: int, maximum: int) -> void:
		bar.max_value = maximum
		bar.value = current
		var full := current >= maximum
		(bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = METER_FULL_COLOR if full else METER_COLOR
		var text := "SUPER  ★ READY" if full else "SUPER"
		if has_focus:
			text += "    FOCUS " + "◆".repeat(fighter.focus) + "◇".repeat(Fighter.MAX_FOCUS - fighter.focus)
		_meter_labels[side].text = text
		_meter_labels[side].modulate = METER_FULL_COLOR if full else Color.WHITE
	update.call(fighter.meter, Fighter.MAX_METER)
	fighter.meter_changed.connect(update)
	if has_focus:
		fighter.focus_changed.connect(func(_level: int) -> void: update.call(fighter.meter, Fighter.MAX_METER))


func _process(_delta: float) -> void:
	# Full meters pulse.
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.008)
	for bar in _meters:
		bar.self_modulate = Color(pulse + 0.25, pulse + 0.25, pulse + 0.25) if bar.value >= bar.max_value else Color.WHITE


# --- Victory cinematic ------------------------------------------------------------

## Letterbox bars in, fight HUD out; title sits in the top bar and quote in the bottom bar
## so neither fighter is covered. `instant` skips the transition (the pre-fight intro).
func start_cinematic(instant := false) -> void:
	_cinematic = true
	_animate_cinematic(1.0)
	if instant:
		_cinematic_tween.custom_step(1.0)
	var center_box := center_label.get_parent() as VBoxContainer
	center_box.reparent(self, false)
	move_child(center_box, pause_menu.get_index())
	center_box.set_anchors_preset(Control.PRESET_TOP_WIDE)
	center_box.anchor_bottom = 0.11
	center_box.offset_left = 40.0
	center_box.offset_right = -40.0
	center_box.offset_top = 0.0
	center_box.offset_bottom = 0.0
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 2)
	center_label.add_theme_font_size_override("font_size", 56 if sub_label.visible else 70)
	sub_label.add_theme_font_size_override("font_size", 30)
	_quote_label.reparent(self, false)
	move_child(_quote_label, pause_menu.get_index())
	_quote_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_quote_label.anchor_top = 0.89
	_quote_label.anchor_bottom = 1.0
	_quote_label.anchor_left = 0.04
	_quote_label.anchor_right = 0.96
	_quote_label.offset_left = 0.0
	_quote_label.offset_right = 0.0
	_quote_label.offset_top = 0.0
	_quote_label.offset_bottom = 0.0
	_quote_label.custom_minimum_size = Vector2.ZERO
	_quote_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_quote_label.add_theme_font_size_override("font_size", 32)
	# Result menu sits in the bottom-right corner above the bottom letterbox bar.
	$Margin.add_theme_constant_override("margin_bottom", int(get_viewport().get_visible_rect().size.y * 0.13))
	result_panel.reparent($Margin, false)
	result_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	result_panel.size_flags_vertical = Control.SIZE_SHRINK_END


func end_cinematic() -> void:
	_cinematic = false
	if _cinematic_tween:
		_cinematic_tween.kill()
	show_quote("")
	_set_letterbox(0.0)
	%Top.modulate.a = 1.0
	_top_shade.modulate.a = 1.0
	_bottom_shade.modulate.a = 1.0
	debug_label.modulate.a = 1.0
	_meter_root.modulate.a = 1.0
	_score_label.modulate.a = 1.0
	var center_box := center_label.get_parent() as VBoxContainer
	if center_box.get_parent() != $Margin:
		center_box.reparent($Margin, false)
		$Margin.move_child(center_box, 1)
	center_box.size_flags_horizontal = Control.SIZE_FILL
	center_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	center_box.add_theme_constant_override("separation", 10)
	$Margin.add_theme_constant_override("margin_bottom", 30)
	center_label.add_theme_font_size_override("font_size", 140)
	sub_label.add_theme_font_size_override("font_size", 56)
	if _quote_label.get_parent() != center_box:
		_quote_label.reparent(center_box, false)
		center_box.move_child(_quote_label, sub_label.get_index() + 1)
	_quote_label.custom_minimum_size = Vector2(900, 0)
	_quote_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_quote_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_quote_label.add_theme_font_size_override("font_size", 40)
	if result_panel.get_parent() != center_box:
		result_panel.reparent(center_box, false)
		result_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		result_panel.size_flags_vertical = Control.SIZE_FILL


func _animate_cinematic(amount: float) -> void:
	if _cinematic_tween:
		_cinematic_tween.kill()
	_cinematic_tween = create_tween().set_parallel()
	_cinematic_tween.tween_method(_set_letterbox, 0.0, amount, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_cinematic_tween.tween_property(%Top, "modulate:a", 0.0, 0.35)
	_cinematic_tween.tween_property(_top_shade, "modulate:a", 0.0, 0.35)
	_cinematic_tween.tween_property(_bottom_shade, "modulate:a", 0.0, 0.35)
	_cinematic_tween.tween_property(debug_label, "modulate:a", 0.0, 0.35)
	_cinematic_tween.tween_property(_meter_root, "modulate:a", 0.0, 0.35)
	_cinematic_tween.tween_property(_score_label, "modulate:a", 0.0, 0.35)


## 0..1: bars cover 11% of the screen height each at 1.
func _set_letterbox(amount: float) -> void:
	var height := get_viewport().get_visible_rect().size.y * 0.11 * amount
	_letterbox[0].offset_top = 0.0
	_letterbox[0].offset_bottom = height
	_letterbox[1].offset_top = -height
	_letterbox[1].offset_bottom = 0.0
	for bar in _letterbox:
		bar.visible = amount > 0.0


# --- Quotes ----------------------------------------------------------------------

func _build_quote() -> void:
	_quote_label = Label.new()
	_quote_label.name = "QuoteLabel"
	_quote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_quote_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_quote_label.custom_minimum_size = Vector2(900, 0)
	_quote_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_quote_label.add_theme_font_size_override("font_size", 40)
	_quote_label.add_theme_color_override("font_color", Color(0.95, 0.95, 1.0))
	_quote_label.add_theme_constant_override("outline_size", 10)
	_quote_label.add_theme_color_override("font_outline_color", Color.BLACK)
	sub_label.add_sibling(_quote_label)


## A line in quotation marks under the announcement (pre-fight intro, match win), faded
## in; "" clears it.
func show_quote(text: String) -> void:
	if _quote_tween:
		_quote_tween.kill()
	_quote_label.text = "“%s”" % text if text != "" else ""
	_quote_label.visible = text != ""
	if text != "":
		_quote_label.modulate.a = 0.0
		_quote_tween = create_tween()
		_quote_tween.tween_property(_quote_label, "modulate:a", 1.0, 0.25)


func quote_text() -> String:
	return _quote_label.text


# --- Menus -----------------------------------------------------------------------

func show_result() -> void:
	result_panel.visible = true
	for button: Button in [%RematchButton, %ResultSelectButton, %ResultMenuButton]:
		if button.visible:
			button.grab_focus()
			break


func hide_result() -> void:
	result_panel.visible = false


func show_pause() -> void:
	pause_menu.visible = true
	%MoveListButton.button_pressed = false
	%ResumeButton.grab_focus()


func hide_pause() -> void:
	pause_menu.visible = false
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if pause_menu.visible and (event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")):
		if move_list_panel.visible:
			%MoveListButton.button_pressed = false
			move_list_panel.visible = false
		else:
			hide_pause()
		get_viewport().set_input_as_handled()


# --- Internals -------------------------------------------------------------------

func _bind_health(fighter: Fighter, bar: ProgressBar, trail: ProgressBar) -> void:
	for b in [bar, trail]:
		b.max_value = fighter.data.max_health
		b.value = fighter.health
	fighter.health_changed.connect(func(current: int, maximum: int) -> void:
		bar.max_value = maximum
		trail.max_value = maximum
		bar.value = current
		var fill_ratio := float(current) / float(maxi(maximum, 1))
		bar.modulate = Color(1.0, 0.45, 0.45) if fill_ratio < 0.25 else Color.WHITE
		if _trail_tweens.has(trail):
			(_trail_tweens[trail] as Tween).kill()
		if current >= trail.value:
			trail.value = current # healed / new round: no trail
			return
		# The red trail lingers, then drains down to the new health.
		var tween := create_tween()
		tween.tween_interval(TRAIL_DELAY)
		tween.tween_property(trail, "value", float(current), TRAIL_DRAIN_TIME)
		_trail_tweens[trail] = tween)


func _on_combo_changed(hits: int, label: Label) -> void:
	if hits >= 2:
		label.text = "%d HITS" % hits
		label.pivot_offset = label.size / 2.0
		label.scale = Vector2(1.28, 1.28)
		label.modulate = Color(1.0, 0.45, 0.18) if hits >= 5 else Color(1.0, 0.88, 0.3)
		if label.has_meta(&"combo_tween"):
			var prev = label.get_meta(&"combo_tween")
			if is_instance_valid(prev) and prev.is_running():
				prev.kill()
		var tw := label.create_tween()
		label.set_meta(&"combo_tween", tw)
		tw.tween_property(label, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		label.text = ""


func _make_pip() -> Panel:
	var pip := Panel.new()
	pip.custom_minimum_size = PIP_SIZE
	pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = PIP_OFF
	style.set_corner_radius_all(int(PIP_SIZE.x / 2))
	style.set_border_width_all(2)
	style.border_color = Color.BLACK
	pip.add_theme_stylebox_override("panel", style)
	return pip


## The controls screen: the theme font instead of a monospace one, with the columns as a
## GridContainer so they line up without space padding.
func _build_move_list() -> void:
	var panel := move_list_label.get_parent() as PanelContainer
	if panel == null or _move_list_grid != null:
		return
	var box := VBoxContainer.new()
	box.name = "MoveListBox"
	box.add_theme_constant_override("separation", 10)
	panel.remove_child(move_list_label)
	panel.add_child(box)
	box.add_child(move_list_label)
	_move_list_grid = GridContainer.new()
	_move_list_grid.name = "MoveListGrid"
	_move_list_grid.columns = 3
	_move_list_grid.add_theme_constant_override("h_separation", 28)
	_move_list_grid.add_theme_constant_override("v_separation", 6)
	box.add_child(_move_list_grid)
	var footer := Label.new()
	footer.add_theme_font_size_override("font_size", 20)
	footer.add_theme_color_override("font_color", UiStyle.ACCENT)
	footer.text = "Fill the SUPER bar by fighting, then press Super."
	box.add_child(footer)


func _fill_move_list(character: CharacterData) -> void:
	if _move_list_grid == null:
		return
	move_list_label.text = "%s - CONTROLS" % character.display_name.to_upper()
	for child in _move_list_grid.get_children():
		_move_list_grid.remove_child(child)
		child.queue_free()
	# Plain buttons only (the parody needs no fighting-game notation).
	for row: Array in EasySpecials.simple_rows(character, _p1_key_names()):
		for column in 3:
			var cell := Label.new()
			cell.text = str(row[column])
			cell.add_theme_font_size_override("font_size", 22)
			if column == 0:
				cell.add_theme_color_override("font_color", UiStyle.ACCENT)
			_move_list_grid.add_child(cell)


## P1's bound key names by action ("lp" -> "U"). Looked up at run time: this script also
## compiles where autoload names aren't known.
static func _p1_key_names() -> Dictionary:
	var setup: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("InputSetup")
	var out := {}
	if setup:
		for action: String in setup.bindings.p1:
			out[action] = setup.key_name(setup.bindings.p1[action].key)
	return out


## "236P" -> "↓↘→ P" (numpad motion as arrows, facing right).
static func notation(input: String) -> String:
	if input.begins_with("j.") and input.length() > 3 and input[2].is_valid_int():
		return "j." + notation(input.substr(2)) # air moves with a direction: "j.↓ K"
	var arrows := ""
	var i := 0
	while i < input.length() and input[i].is_valid_int():
		arrows += ARROWS.get(input[i], input[i])
		i += 1
	return arrows + " " + input.substr(i) if arrows != "" else input
