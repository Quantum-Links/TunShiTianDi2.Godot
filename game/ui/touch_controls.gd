extends CanvasLayer
## 圆盘、十字键共用方向输入和 A/B。方向交给行军逐帧采样，按钮直接走二代的指令入口。
## In the slide style there is no pad. A finger sliding anywhere outside A/B sets the direction.
signal key_pressed(code: Key, echo: bool)
signal restore_requested
signal setting_tapped(point: Vector2)

const TouchStyle = preload("res://game/ui/field_options.gd").TouchStyle
const Geometry = preload("res://game/ui/touch_layout.gd")
const LayoutEditor = preload("res://game/ui/touch_layout_editor.gd")
enum Layout { FIELD, MENU, BATTLE, ATTRACT }
const KEYS := [KEY_UP, KEY_RIGHT, KEY_DOWN, KEY_LEFT, KEY_ENTER, KEY_X]
const A := 4
const B := 5
const NONE := -1
const BACK := -3
const DESIGN := Geometry.DESIGN
const PAD_RADIUS := Geometry.PAD_RADIUS
const DEAD_ZONE := PAD_RADIUS * 0.18
const KEY_RADIUS := Geometry.KEY_RADIUS
const KEY_REACH := Geometry.KEY_REACH
const PAD_REACH := Geometry.PAD_REACH
# 图案略小于触摸范围，方便在外圈按下和滑动。
const VISUAL_SCALE := Geometry.VISUAL_SCALE
const IDLE_COLOR := Color(1, 1, 1, 0.62)
const HELD_COLOR := Color(1.12, 0.94, 0.70, 0.97)
const INSPECT_OPACITY := 0.34
const MENU_OPACITY := 0.52
const HEADINGS: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
## Travel that sets the first heading, about 2 mm on a phone.
const SLIDE := 30.0
## Turning takes twice as far, so that a thumb rolling while it holds does not turn the party.
const TURN := 60.0
## Travel per second that is forgotten while holding. Slow drift would otherwise add up to a turn.
const DRIFT := 60.0

var swapped := false
var layout := Layout.FIELD
var _setting_finger := NONE
var _setting_start := Vector2.ZERO
var _repeat := 0.0
@onready var _pad: TouchOrnament = $DirectionPad
@onready var _arrow: Control = $SlideArrow
@onready var _keys: Array[Control] = [
	$DirectionPad/Up,
	$DirectionPad/Right,
	$DirectionPad/Down,
	$DirectionPad/Left,
	$Confirm,
	$Cancel,
]
var _fingers: Dictionary[int, int] = {}
var _down := 0
var _pulse := 0
var geometry := Geometry.new()
var editor: LayoutEditor
var _custom := {}
var _style: int = TouchStyle.DISC
var _unit: float:
	get:
		return geometry.unit
var _pad_unit: float:
	get:
		return geometry.units[0]
var _contacts: Array[int] = []
# The finger that steers by sliding, where it is, and the point its travel is measured from.
# It joins _fingers once it has a heading. Until then it may still be a tap on a setting.
var _slider := NONE
var _slide_point := Vector2.ZERO
var _anchor := Vector2.ZERO


func _ready() -> void:
	# 导出时子场景根控件的位置可能被归零。四个箭头的旋转轴始终落在触摸中心。
	for arrow: Control in _pad.get_children():
		arrow.position = _pad.size * 0.5 - arrow.pivot_offset
	for key in _keys:
		key.modulate = IDLE_COLOR
	get_tree().quit_on_go_back = false
	get_window().size_changed.connect(_layout)
	set_process(false)


func configure(style: int, swap: bool, next_layout: Layout, custom: Dictionary = {}) -> void:
	if editor:
		return
	if layout != next_layout and (layout == Layout.BATTLE or next_layout == Layout.BATTLE):
		_set_opacity(1.)
	var enabled := style != TouchStyle.HIDDEN
	var same_style := not enabled or style == _style
	if visible == enabled and swapped == swap and same_style and _custom == custom:
		if layout != next_layout:
			layout = next_layout
			_clear(true)
		return
	_custom = custom
	visible = enabled
	swapped = swap
	layout = next_layout
	if enabled:
		_show_style(style)
	_layout()


func _show_style(style: int) -> void:
	_style = style
	_pad.cross = style == TouchStyle.CROSS
	_pad.visible = style != TouchStyle.SLIDE
	geometry.first = 0 if _pad.visible else 1


func _layout() -> void:
	_clear()
	if not visible:
		return
	var window := get_window().size
	if window.x < 2 or window.y < 2:
		return
	geometry.safe = Geometry.safe_area(window)
	if editor:
		editor.fit()
	_place_controls(true)


func slot_for(button: int) -> int:
	var upper := B if swapped else A
	return 1 if button == upper else 2


func _place_controls(cache: bool) -> void:
	var custom: Dictionary = editor.draft if editor else _custom
	geometry.arrange(geometry.safe, Geometry.phone_view(), custom)
	_place(_pad, 0, cache)
	_place($Confirm, slot_for(A), cache)
	_place($Cancel, slot_for(B), cache)
	_arrow.scale = Vector2.ONE * (geometry.slide_unit * VISUAL_SCALE)
	if editor:
		editor.queue_redraw()


func _place(node: Control, slot: int, cache: bool) -> void:
	node.scale = Vector2.ONE * (geometry.units[slot] * VISUAL_SCALE)
	# 对齐窗口像素，反复换位或切换大小时控件两侧偏移量相减不会累积小数误差。
	node.position = (geometry.centers[slot] - node.size * 0.5 * node.scale).round()
	if cache and Geometry.phone_view() and node is TouchOrnament:
		node.cache_border()


func edit_layout(field) -> void:
	if editor:
		return
	_clear()
	_set_opacity(1.)
	field.hide()
	visible = true
	_show_style(field._last_touch_style)
	editor = LayoutEditor.new()
	editor.setup(field, geometry)
	editor.changed.connect(_place_controls)
	editor.finished.connect(_finish_edit)
	add_child(editor)
	move_child(editor, 0)
	_layout()


func _finish_edit(save: bool) -> void:
	var field = editor.field
	if save:
		field.touch_layout = editor.draft
		field.save_prefs()
	editor.hide()
	editor.queue_free()
	editor = null
	field.show()
	field.ui.refresh_touch()
	_layout()
	field.queue_redraw()
	field.host.sfx.play(0x2c if save else 0x1a)


func _center(node: Control) -> Vector2:
	return node.position + node.size * 0.5 * node.scale


## 十字键按下时避开四角的空白。按住后允许斜向滑过两键间隙，便于一指连续转向。
func _hit(point: Vector2, previous: int = NONE) -> int:
	var offset := (point - _center(_pad)) / _pad_unit
	var radius := offset.length()
	var sliding := previous >= 0 and previous < A
	var reach := PAD_RADIUS * 1.30 if sliding else PAD_REACH
	var inside := radius <= reach
	if _pad.cross and not sliding:
		var edge := offset.abs()
		inside = maxf(edge.x, edge.y) <= reach and minf(edge.x, edge.y) <= TouchOrnament.ARM * 1.25
	if inside and _pad.visible:
		if radius < DEAD_ZONE:
			return NONE
		if absf(offset.x) > absf(offset.y):
			return 1 if offset.x > 0.0 else 3
		return 2 if offset.y > 0.0 else 0
	for button in [A, B]:
		var distance := point.distance_to(_center(_keys[button])) / geometry.units[slot_for(button)]
		if distance <= KEY_REACH:
			return button
	return NONE


func capture(event: InputEvent) -> bool:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return false
	if editor:
		editor.handle(event)
		return true
	if event is InputEventScreenTouch:
		_contacts.erase(event.index)
		if event.pressed and not event.canceled:
			_setting_finger = NONE
			_contacts.append(event.index)
			if not visible and _contacts.size() == 2:
				restore_requested.emit()
				return true
		if visible and _button(event.index, event.position, event.pressed, event.canceled):
			return true
		if layout == Layout.MENU:
			_setting_touch(event)
		return true
	if event is InputEventScreenDrag:
		if event.index == _slider:
			_slide(event.position)
		elif _fingers.has(event.index):
			_drag(event.index, event.position)
		if _setting_finger == event.index and not _near_start(event.position):
			_setting_finger = NONE
		return true
	if (event is InputEventKey or event is InputEventJoypadButton) and event.pressed:
		_setting_finger = NONE
	return false


# 只认单指轻点。等抬手才处理，避免双指唤回时先改掉摇杆样式。
func _setting_touch(event: InputEventScreenTouch) -> void:
	if event.pressed and not event.canceled and _contacts.size() == 1 and _fingers.is_empty():
		_setting_finger = event.index
		_setting_start = event.position
	elif _setting_finger == event.index:
		_setting_finger = NONE
		if not event.canceled and _near_start(event.position):
			setting_tapped.emit(_setting_start)


func _near_start(point: Vector2) -> bool:
	return point.distance_to(_setting_start) <= 18. * get_window().size.y / 720.


func _captures(point: Vector2, key: int) -> bool:
	if key != NONE:
		return true
	return _pad.visible and point.distance_to(_center(_pad)) < DEAD_ZONE * _pad_unit


func _button(id: int, point: Vector2, pressed: bool, canceled: bool) -> bool:
	if canceled or not pressed:
		# A quick flick can end before any drag event is delivered.
		if id == _slider and not canceled:
			_slide(point)
		if not _fingers.has(id):
			if id == _slider:
				_slider = NONE
			return false
		_release(id, canceled)
		return true
	var key := _hit(point)
	if not _captures(point, key):
		# A finger that rests without steering gives way to the next one.
		if not _pad.visible and not _fingers.has(_slider):
			_slider = id
			_anchor = point
		return false
	_change(id, key)
	return true


func _drag(id: int, point: Vector2) -> void:
	var previous := _fingers[id]
	var key := _hit(point, previous)
	# 方向区允许滑动转向。A/B 必须重新按下才可触发，滑出后只松键。
	if previous >= A:
		if key != previous:
			_release(id, true)
		return
	if key >= A:
		key = NONE
	if key != previous:
		_change(id, key)


## Sliding on in the held direction pulls the anchor along, and so does sideways drift of up to half that
## travel. Turning or going back therefore takes the same short slide from wherever the finger is.
func _slide(point: Vector2) -> void:
	var heading := _fingers.get(_slider, NONE) as int
	var travel := point - _anchor
	var needed := SLIDE
	_slide_point = point
	if heading != NONE:
		needed = TURN
		var ahead := travel.dot(HEADINGS[heading])
		if ahead > 0.0:
			var forward := HEADINGS[heading] * ahead
			_anchor += forward + (travel - forward).limit_length(ahead * 0.5)
			travel = point - _anchor
		_arrow.position = point - _arrow.pivot_offset
	if maxf(absf(travel.x), absf(travel.y)) < needed * geometry.slide_unit:
		return
	if absf(travel.x) > absf(travel.y):
		heading = 1 if travel.x > 0.0 else 3
	else:
		heading = 2 if travel.y > 0.0 else 0
	_anchor = point
	_arrow.position = point - _arrow.pivot_offset
	_arrow.rotation = heading * PI * 0.5
	_arrow.visible = true
	# The key may open another page at once, which lets go of the finger.
	_change(_slider, heading)


func _stop_slide() -> void:
	_slider = NONE
	_arrow.visible = false


func _change(id: int, key: int) -> void:
	var previous := _fingers.get(id, NONE) as int
	if previous != NONE:
		_pulse &= ~(1 << previous)
	_fingers.erase(id)
	_fingers[id] = key
	# 同一帧内滑过的中间方向不应额外走一步。
	if key >= 0 and key < A:
		_pulse &= ~15
		_pulse |= 1 << key
		set_process(true)
	_sync()


func _release(id: int, canceled := false) -> void:
	if not _fingers.has(id):
		return
	if canceled and _fingers[id] != NONE:
		_pulse &= ~(1 << _fingers[id])
	_fingers.erase(id)
	if id == _slider:
		_stop_slide()
	_sync()


## 只在敌将详情淡化覆盖文字的虚拟键。触点、尺寸与按住连发保持原样。
func set_inspecting_enemy(active: bool) -> void:
	_set_opacity(INSPECT_OPACITY if active else 1.)


func read_menu(active: bool) -> void:
	if not editor:
		_set_opacity(MENU_OPACITY if active else 1.)


func _set_opacity(opacity: float) -> void:
	if is_equal_approx(_pad.modulate.a, opacity):
		return
	_pad.modulate.a = opacity
	if visible and Geometry.phone_view():
		_pad.cache_border()
	_update_key_color(A)
	_update_key_color(B)


func _update_key_color(i: int) -> void:
	var color := HELD_COLOR if _down & (1 << i) else IDLE_COLOR
	# 方向键继承圆盘的透明度，独立的 A/B 键需要单独同步。
	if i >= A:
		color.a *= _pad.modulate.a
	_keys[i].modulate = color
	if i >= A and visible and Geometry.phone_view():
		_keys[i].cache_border()


func _sync() -> void:
	var mask := _pulse
	for key in _fingers.values():
		if key != NONE:
			if key < A:
				mask &= ~15
			mask |= 1 << key
	var changed := mask ^ _down
	_down = mask
	for i in KEYS.size():
		if changed & (1 << i):
			_update_key_color(i)
	# 按键可能立即换页，布局变化会释放旧触点。
	for i in KEYS.size():
		if changed & _down & (1 << i):
			if i < A:
				_repeat = 0.36
			key_pressed.emit(KEYS[i], false)


func held(index: int) -> bool:
	# field_ui 的次序是上、下、左、右。
	var button: int = [0, 2, 3, 1, A, B][index]
	return (_down & (1 << button)) != 0


func _process(delta: float) -> void:
	_pulse = 0
	_sync()
	if not (_down & 15):
		set_process(false)
		return
	if _fingers.has(_slider):
		_anchor = _anchor.move_toward(_slide_point, DRIFT * geometry.slide_unit * delta)
	if layout != Layout.FIELD:
		_repeat -= delta
		if _repeat <= 0.0:
			_repeat = 0.10
			for i in A:
				if _down & (1 << i):
					key_pressed.emit(KEYS[i], true)
					break


func _clear(keep_confirm := false) -> void:
	_setting_finger = NONE
	_contacts.clear()
	_stop_slide()
	if keep_confirm:
		# 进入或退出对话时手指可能还在 A 上。保留实际触点，不能重新发出确认。
		for id in _fingers.keys():
			if _fingers[id] != A:
				_fingers.erase(id)
	else:
		_fingers.clear()
	_pulse = 0
	_sync()


func inherit_confirm(previous) -> void:
	# 启动页和主场景的虚拟按键是两个节点。接过原触点后，抬手和取消仍能正常释放。
	if not visible or not previous.visible or swapped != previous.swapped:
		return
	for id in previous._fingers:
		if previous._fingers[id] == A:
			_fingers[id] = A
			_down |= 1 << A
			_update_key_color(A)


func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_layout()
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if editor:
				editor.release()
			_clear()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if editor:
				_finish_edit(false)
			elif layout == Layout.ATTRACT:
				key_pressed.emit(KEY_X, false)
			elif visible:
				_change(BACK, B)
				_release(BACK)


func _exit_tree() -> void:
	_clear()
