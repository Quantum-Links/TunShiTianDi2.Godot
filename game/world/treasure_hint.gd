extends RefCounted
## 游戏辅助的「宝物提示」。只读隐藏物品表和本档拾取记录，不改动地图与存档。
const FRAMES := 16
const CELL := 24
const PERIOD := 1.5
const ABOVE_HOUSES := 3050  # 高于全部立面，低于云影和景深
const RIM := Color("5b3a00")
const GLOW := Color("ffe98a")
# 陈家村的火焰盾在出村线外。通关后改从客栈西侧路尽头调查，提示也放在那里。
const SHIELD := "385,927"
const SHIELD_POST := Vector2i(4, 22)
var spots: Dictionary[String, Vector2i] = {}
var stars: Array[Sprite2D] = []
var _map := -1
var _sheet: ImageTexture


# 每颗星由描边、十字和亮心组成，按原图像素绘制，不另附贴图。
static func _star(image: Image, center: Vector2i, reach: int) -> void:
	if reach <= 0:
		return
	var arm := 2 * reach + 1
	image.fill_rect(Rect2i(center - Vector2i(reach + 1, 1), Vector2i(arm + 2, 3)), RIM)
	image.fill_rect(Rect2i(center - Vector2i(1, reach + 1), Vector2i(3, arm + 2)), RIM)
	image.fill_rect(Rect2i(center - Vector2i(reach, 0), Vector2i(arm, 1)), GLOW)
	image.fill_rect(Rect2i(center - Vector2i(0, reach), Vector2i(1, arm)), GLOW)
	var core := int(reach > 2)
	image.fill_rect(Rect2i(center - Vector2i.ONE * core, Vector2i.ONE * (2 * core + 1)), Color.WHITE)


# 中间的星始终留着，两侧小星轮流闪，任何一帧都看得见。
static func make_sheet() -> ImageTexture:
	var image := Image.create_empty(CELL * FRAMES, CELL, false, Image.FORMAT_RGBA8)
	for i in FRAMES:
		var turn := TAU * i / FRAMES
		var center := Vector2i(CELL * i + CELL / 2, CELL / 2)
		_star(image, center, 2 + roundi((sin(turn) + 1.) * 1.5))
		_star(image, center + Vector2i(6, -5), roundi((sin(turn - 2.1) + 1.) * 1.5))
		_star(image, center + Vector2i(-6, 5), roundi((sin(turn - 4.2) + 1.) * 1.5))
	return ImageTexture.create_from_image(image)


# 换图时按全局坐标找出本图的隐藏物品，与调查时使用同一套编号。
func _collect(host) -> void:
	_map = host.index
	spots.clear()
	var origin: Array = host.maps[_map].origin
	var bounds := Rect2i(Vector2i.ZERO, host.grid.get_size())
	for key: String in host.front.field.army.db.hidden:
		var cell := Vector2i(int(key.get_slice(",", 0)), int(key.get_slice(",", 1)))
		cell -= Vector2i(origin[0], origin[1])
		if bounds.has_point(cell):
			spots[key] = SHIELD_POST if key == SHIELD else cell


# 已取走、剧情尚未放出或脚下还是水面的物品都不提示。
func available(host, key: String) -> bool:
	var field = host.front.field
	if field.s.found.has(key) or field.tally_sealed(key):
		return false
	if key == SHIELD:
		return host.front.wu.unlocked
	return host.tile_flag(spots[key]) in range(8)


func active(host) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var front = host.front
	if not front.field.treasure_hint or front.field.s.is_empty() or host.overview or host.layer_view:
		return cells
	# 切换设置时地图还露在菜单后面，立即显示效果。
	var configuring: bool = front.mode == front.Mode.COMMAND and front.field.current.get("id") == "settings"
	if front.mode != front.Mode.FIELD and not configuring:
		return cells
	if _map != host.index:
		_collect(host)
	for key in spots:
		if available(host, key):
			cells.append(spots[key])
	return cells


func display(host, stage: bool, origin: Vector2, scale_factor: float) -> void:
	var cells := active(host)
	if not cells.is_empty() and not _sheet:
		_sheet = make_sheet()
	while stars.size() < cells.size():
		var sprite := Sprite2D.new()
		sprite.texture = _sheet
		sprite.hframes = FRAMES
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		host.add_world(sprite)
		stars.append(sprite)
	for i in stars.size():
		var sprite := stars[i]
		sprite.visible = i < cells.size()
		if not sprite.visible:
			continue
		var cell := cells[i]
		var at := Vector2(cell) + Vector2(.5, .5)
		# 同图几件物品错开节奏，不会一起变暗。
		var beat: float = host.elapsed / PERIOD + cell.x * .247 + cell.y * .153
		sprite.frame = int(fposmod(beat, 1.) * FRAMES) % FRAMES
		if stage:
			sprite.position = host.paper.project(at)
			sprite.scale = Vector2.ONE * host.paper.ratio(at) / 16.
			sprite.z_index = ABOVE_HOUSES
		else:
			sprite.position = (origin + at * 16. * scale_factor).round()
			sprite.scale = Vector2.ONE * scale_factor
			sprite.z_index = 230
