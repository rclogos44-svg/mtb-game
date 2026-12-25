extends CanvasLayer
## On-screen controls for phones and tablets. The left thumb has one joystick
## that does the riding: left/right steer (and spin in the air), down leans
## back (wheelie, backflip), up pedals on the ground and throws a frontflip in
## the air. The right thumb has buttons. Everything goes through the same input
## actions as the keyboard, so the bike doesn't know the difference, and
## several fingers work at once.
##
## Layout (landscape):
##   top right  : CAM  RESET
##   left thumb : the joystick (appears wherever the thumb lands)
##   right thumb: PEDAL (big), BRAKE, HOP, PUMP

const MARGIN := 46.0
const STICK_RADIUS := 110.0    ## px the knob can travel from the centre
const STICK_DEAD := 0.18       ## middle of the stick that does nothing

var buttons := {}          # name -> TouchScreenButton
var stick: Stick
var _finger := -1          # touch index holding the stick
var _base := Vector2.ZERO
var _home := Vector2.ZERO  # where the stick rests when nobody's touching it
var _vec := Vector2.ZERO   # -1..1 each way, +y = down


## The joystick's look: a soft ring with a knob, brighter while held.
class Stick extends Node2D:
	var knob := Vector2.ZERO
	var held := false
	func _draw() -> void:
		var r := 110.0
		draw_circle(Vector2.ZERO, r + 18.0, Color("0a202480"))
		draw_circle(Vector2.ZERO, r + 18.0, Color(1, 1, 1, 0.10 if not held else 0.18))
		draw_arc(Vector2.ZERO, r + 18.0, 0.0, TAU, 64, Color(1, 1, 1, 0.45 if not held else 0.7), 4.0, true)
		for a in [0.0, PI * 0.5, PI, PI * 1.5]:
			var d := Vector2.from_angle(a)
			var tip := d * (r + 4.0)
			var side := d.orthogonal() * 12.0
			draw_colored_polygon(PackedVector2Array([tip, tip - d * 16.0 + side, tip - d * 16.0 - side]), Color(1, 1, 1, 0.5))
		draw_circle(knob, 52.0, Color("ffb357dc") if held else Color("0a2024aa"))
		draw_arc(knob, 52.0, 0.0, TAU, 48, Color(1, 1, 1, 0.8), 3.0, true)


func _ready() -> void:
	layer = 5
	stick = Stick.new()
	add_child(stick)
	_add("pedal", "pedal", 128.0, "circle", "PEDAL", true)
	_add("brake", "brake", 98.0, "circle", "BRAKE", true)
	_add("hop", "hop", 98.0, "circle", "HOP", true)
	_add("pump", "pump", 86.0, "circle", "PUMP", true)
	_add("stunt", "stunt", 81.0, "circle", "TRICK", false)
	_add("cycle", "cycle_move", 0, "pill", "NEXT", false)
	_add("line", "switch_line", 0, "pill", "LINE", false)
	for b in [["cam", "camera", "CAM"], ["reset", "reset", "RESET"]]:
		_add(b[0], b[1], 0.0, "pill", b[2], false)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var sz := get_viewport().get_visible_rect().size
	var w := sz.x
	var h := sz.y
	_home = Vector2(MARGIN + 190.0, h - MARGIN - 190.0)
	if _finger < 0:
		stick.position = _home
	_place("pedal", Vector2(w - MARGIN - 145.0, h - MARGIN - 150.0))
	_place("brake", Vector2(w - MARGIN - 400.0, h - MARGIN - 105.0))
	_place("hop", Vector2(w - MARGIN - 175.0, h - MARGIN - 420.0))
	_place("pump", Vector2(w - MARGIN - 410.0, h - MARGIN - 330.0))
	_place("stunt",Vector2(w-MARGIN-410,h-MARGIN-575))
	_place("cycle",Vector2(w-MARGIN-170,h-MARGIN-585))
	_place("line",Vector2(475,72))
	# map buttons in a row along the top, clear of the speed panel (top left, to x ~410)
	var x := w - MARGIN - 53.0
	var gap := clampf((x - 480.0) / 7.0, 110.0, 170.0)
	for n in ["reset", "cam"]:
		_place(n, Vector2(x, MARGIN + 31.0))
		x -= gap


## The stick's position, -1..1 each way (+y = pulled down).
func stick_vector() -> Vector2:
	return _vec


func _input(e: InputEvent) -> void:
	var sz := get_viewport().get_visible_rect().size
	if e is InputEventScreenTouch:
		if e.pressed and _finger < 0 and e.position.x < sz.x * 0.45 and e.position.y > MARGIN + 100.0:
			# the stick appears under the thumb (kept fully on screen)
			_finger = e.index
			_base = e.position.clamp(Vector2(STICK_RADIUS + 30.0, STICK_RADIUS + 30.0), sz - Vector2(STICK_RADIUS + 30.0, STICK_RADIUS + 30.0))
			stick.position = _base
			_move(e.position)
		elif not e.pressed and e.index == _finger:
			_finger = -1
			stick.position = _home
			_move(_base)
	elif e is InputEventScreenDrag and e.index == _finger:
		_move(e.position)


func _move(pos: Vector2) -> void:
	var d := (pos - _base) / STICK_RADIUS
	if d.length() > 1.0:
		d = d.normalized()
	stick.knob = d * STICK_RADIUS
	stick.held = _finger >= 0
	stick.queue_redraw()
	# a dead middle, then the rest of the throw rescaled to 0..1
	var m := d.length()
	_vec = Vector2.ZERO if m < STICK_DEAD else d * ((m - STICK_DEAD) / (1.0 - STICK_DEAD) / m)
	_hold("steer_left", -_vec.x)
	_hold("steer_right", _vec.x)
	_hold("tilt_back", _vec.y)
	_hold("stick_up", -_vec.y)


func _hold(action: String, amount: float) -> void:
	if amount > 0.02:
		Input.action_press(action, clampf(amount, 0.0, 1.0))
	else:
		Input.action_release(action)


func _place(n: String, center: Vector2) -> void:
	var b: TouchScreenButton = buttons[n]
	b.position = center - b.texture_normal.get_size() * 0.5


func _add(n: String, action: String, radius: float, kind: String, text: String, passby: bool) -> void:
	var b := TouchScreenButton.new()
	var size := Vector2(radius * 2.0, radius * 2.0) if kind != "pill" else Vector2(106, 62)
	b.texture_normal = _texture(size, kind, false)
	b.texture_pressed = _texture(size, kind, true)
	b.action = action
	b.passby_press = passby                 # a thumb can slide from one button to the next
	var shape: Shape2D
	if kind == "pill":
		var r := RectangleShape2D.new()
		r.size = size
		shape = r
	else:
		var c := CircleShape2D.new()
		c.radius = radius * 1.08             # a little more generous than it looks
		shape = c
	b.shape = shape
	b.shape_centered = true
	if text != "":
		var l := Label.new()
		l.text = text
		l.add_theme_font_size_override("font_size", 30 if kind != "pill" else 19)
		l.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size = size
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
	add_child(b)
	buttons[n] = b


## Translucent button art drawn at runtime: a soft disc (or pill) with a ring,
## and an arrow for the steering buttons. Brighter while pressed.
static func _texture(size: Vector2, kind: String, pressed: bool) -> ImageTexture:
	var w := int(size.x)
	var h := int(size.y)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var fill := Color("be6924d0") if pressed else Color("0a202492")
	var ring := Color("ffcc86") if pressed else Color("f8edd994")
	var dark := Color(0.08, 0.07, 0.06, 0.22)
	var c := Vector2(w, h) * 0.5
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := 0.0            # signed distance to the edge (negative inside)
			if kind == "pill":
				var rr := h * 0.5
				var q := Vector2(maxf(absf(p.x - c.x) - (w * 0.5 - rr), 0.0), absf(p.y - c.y))
				d = q.length() - rr
			else:
				d = p.distance_to(c) - w * 0.5
			if d > 0.0:
				continue
			var col := dark.blend(fill)
			if d > -2.5:
				col = ring
			# antialias the outer edge
			col.a *= clampf(-d, 0.0, 1.0)
			if kind.begins_with("arrow"):
				var vert := kind == "arrow_up" or kind == "arrow_down"
				var s := -1.0 if (kind == "arrow_left" or kind == "arrow_up") else 1.0
				var along := (p.y - c.y) if vert else (p.x - c.x)
				var across := (p.x - c.x) if vert else (p.y - c.y)
				var lx := along * s / (w * 0.5)       # -1..1, + toward the arrow tip
				var ly := absf(across) / (h * 0.5)
				if lx < 0.42 and lx > -0.30 and ly < (0.42 - lx) * 0.75:
					col = Color(1, 1, 1, 0.95 if pressed else 0.8)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)

func release_controls() -> void:
	_finger = -1
	_move(_base)
	stick.position = _home
	for b in buttons.values(): Input.action_release(b.action)
