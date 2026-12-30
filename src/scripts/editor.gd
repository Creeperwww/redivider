extends Node2D
## 游戏内关卡编辑器：设计自定义推箱子盘面。
## - 选好工具后在格子上左键点击 / 按住拖动连续绘制（快速划过会按经过的格子补齐，不漏格），右键点击 / 按住拖动连续擦除；
## - 拖动棋盘四条边 / 四个角的边框手柄改变盘面大小（拖哪条边就固定对边；外圈永远是墙，不能编辑）；
## - 鼠标停在格子上还没点击时，会用半透明“虚化”的样子预览当前工具要放的东西（墙 / 箱子 / 终点 / 玩家 / 单向门）；
## - 「单向门」工具：门贴在格子边界的一条边上、不占格子。鼠标落在格子里按两条对角线分出的哪个三角形，
##   就把门放在那条边上；箭头默认朝外（从鼠标所在格指向相邻格），按 R 反向（相邻格 → 鼠标所在格）。
##   只有顺着箭头方向才能跨过这条边，反向相当于墙；右键点在边上（同一个三角形）擦除那扇门；
## - 结构完整后可以「试玩」（直接进游戏玩当前盘面）、「保存」（存进自定义关卡，选关面板可玩）、
##   「复制文本」（把地图字符复制到剪贴板，方便分享）。
## 从游戏点「编辑」进来时会带入当前关卡作为草稿；编辑器内改完不保存直接返回游戏，会回到原来的关卡。

const CustomLevelsScript := preload("res://scripts/custom_levels.gd")
const EditorStateScript := preload("res://scripts/editor_state.gd")
const SokobanScript := preload("res://scripts/sokoban.gd")

const TOP_H := 96.0
const BOTTOM_H := 126.0
const MIN_COLS := 4
const MAX_COLS := 20
const MIN_ROWS := 4
const MAX_ROWS := 14
const DEFAULT_COLS := 8
const DEFAULT_ROWS := 6
const GRIP_W := 16.0
const GRIP_HIT := 10.0

const KIND_EMPTY := 0
const KIND_WALL := 1
const KIND_BOX := 2
const KIND_PLAYER := 3
const MARK_NONE := 0
const MARK_BOX_GOAL := 1
const MARK_PLAYER_GOAL := 2
const DOOR_UP := Vector2i(0, -1)
const DOOR_RIGHT := Vector2i(1, 0)
const DOOR_DOWN := Vector2i(0, 1)
const DOOR_LEFT := Vector2i(-1, 0)
const DOOR_DIRS: Array[Vector2i] = [DOOR_UP, DOOR_RIGHT, DOOR_DOWN, DOOR_LEFT]

const TOOLS: Array[String] = ["floor", "wall", "box", "box_goal", "player", "player_goal", "door", "button", "gate", "wire"]
const TOOL_LABELS := {
	"floor": "地板 / 擦除",
	"wall": "墙",
	"box": "箱子",
	"box_goal": "箱子终点",
	"player": "玩家起点",
	"player_goal": "玩家终点",
	"door": "单向门",
	"button": "按钮",
	"gate": "门",
	"wire": "电线",
}
const TOOL_SHORT := {
	"floor": "地板",
	"wall": "墙",
	"box": "箱子",
	"box_goal": "箱子终点",
	"player": "玩家",
	"player_goal": "玩家终点",
	"door": "单向门",
	"button": "按钮",
	"gate": "门",
	"wire": "电线",
}
const TOOL_TIPS := {
	"floor": "把格子清成空地（清除箱子、玩家、终点标记、按钮与门；电线要用电线工具右键擦除）",
	"wall": "画一堵墙：只能画在空的地板格上（外圈外墙固定，不能修改）",
	"box": "放一个箱子：可叠在地板 / 箱子终点 / 玩家终点 / 按钮上（得到 * / b 或压住按钮）；不能放在墙、门格或已有玩家 / 箱子的格子上",
	"box_goal": "标记箱子终点（地毯类）：可叠在箱子或玩家上（得到 * / +），也可和按钮、玩家终点换着放；不能放在墙、门格上",
	"player": "放玩家起点（只能有 1 个）：可叠在地板 / 终点 / 按钮上（得到 + / e 或踩住按钮）；不能放在墙、门格或已有箱子的格子上",
	"player_goal": "放玩家终点（只能有 1 个，地毯类）：可垫在玩家或箱子下面（得到 e / b），也可和箱子终点换着放；不能放在墙、门格上",
	"door": "单向门：贴在格子边界上、不占格子。鼠标在格子里靠哪条边（对角线分出的四个三角形）就放到哪条边上，箭头默认朝外；按 R 反向；只有顺着箭头方向能跨过这条边",
	"button": "按钮（地毯类）：放在地板 / 终点上，上面可以再放人或箱子。游戏里人站上去或箱子压上去就触发：经电线与它连通的门会打开。不能放在墙、门格上；右键擦掉这格的按钮",
	"gate": "门（阻挡实体）：占一整格，只能放在空的地板格上——上面不能再放东西，也不能压在箱子 / 玩家 / 终点 / 按钮上。关着时和墙一样（中间有菱形）；经电线连通的按钮被踩下时打开，变成可通行的浅绿空地格。右键擦掉这格的门",
	"wire": "电线：在棋盘上按住左键从最近的格点（格子中心 / 边中点 / 角点）拖到另一个格点，只走水平 / 竖直 / 45°，自动吸附。端点落在按钮 / 门的格子中心就自动连通（接通后变金色）；右键点 / 拖擦除",
}

# ---- 配色（与主场景一致） ----
const C_FLOOR_A := Color("#1b2538")
const C_FLOOR_B := Color("#1e2940")
const C_FLOOR_EDGE := Color("#2a3752")
const C_WALL_BASE := Color("#2a4fae")
const C_WALL_DARK := Color("#1e3a82")
const C_WALL_TOP := Color("#5c83e6")
const C_WALL_SHADOW := Color("#8fb4f7")
const C_BOX := Color("#e8943a")
const C_BOX_DARK := Color("#93480f")
const C_BOX_STRAP := Color("#ffe0ad")
const C_BOX_OK := Color("#46c08a")
const C_BOX_OK_DARK := Color("#156b4a")
const C_BOX_OK_STRAP := Color("#d6fbe9")
const C_PLAYER_RIM := Color("#2455b4")
const C_PLAYER_BODY := Color("#5c9dff")
const C_PLAYER_EYE := Color("#13264d")
const C_TEXT := Color("#eef3ff")
const C_TEXT_DIM := Color("#93a3c2")
const C_ACCENT := Color("#f5b942")
const C_DOOR_GLOW := Color(0.24, 0.86, 0.55, 0.16)
const C_DOOR_BORDER := Color(0.35, 0.92, 0.62, 0.68)
const C_DOOR_ARROW := Color(0.36, 0.95, 0.62, 0.95)
# 机关（按钮 / 电线 / 门）配色，与主场景一致
const C_MECH_GREEN := Color("#9ff0bd")
const C_GATE_OPEN := Color("#a4efbf")
const C_GATE_OPEN_EDGE := Color("#d6fbe6")
## 编辑器里门统一按“关着”的样子画（颜色深一档 + 2.5D 凸边；贴图与主场景开着时同一套）
const C_GATE_CLOSED := Color("#5da57f")
const C_GATE_CLOSED_EDGE := Color("#8ed4ae")
const C_WIRE_OFF := Color("#8d95a6")
const C_WIRE_OFF_DARK := Color("#343b4c")
const C_WIRE_ON := Color("#ffd166")
const C_WIRE_ON_DARK := Color("#7c5210")

## 旧版单向门字符（以前门占一格）→ 朝外的方向；只用于把旧草稿 / 旧存档迁移成边门。
const LEGACY_DOOR_CHARS := {
	"^": DOOR_UP,
	"v": DOOR_DOWN,
	"V": DOOR_DOWN,
	"<": DOOR_LEFT,
	">": DOOR_RIGHT,
}

# ---- 盘面数据 ----
var _cols: int = DEFAULT_COLS
var _rows: int = DEFAULT_ROWS
var _cells: Array = []      # [r][c] -> KIND_*（只描述格子里的东西；单向门不占格子）
var _marks: Array = []      # [r][c] -> MARK_*
## 单向门：键 = Sokoban.edge_key 的边键（Vector3i），值 = 允许跨过这条边的方向；不占格子。
var _doors: Dictionary = {}
## 机关：按钮格 / 门格（键 = Vector2i，占一格、放在空地格上）；电线单位线段（键 = Vector4i 格点端点，见 Sokoban.wire_key）。
var _buttons: Dictionary = {}
var _gates: Dictionary = {}
var _wires: Dictionary = {}
var _tool: String = "wall"
## 单向门工具的“反向”开关：false = 箭头朝外（鼠标所在格 → 相邻格），true = 朝里（相邻格 → 鼠标所在格）。按 R 切换。
var _door_rev: bool = false
## 电线工具正在拖画：起点 / 当前吸附终点（格点坐标）；_wire_erasing = 右键按住擦除中。
var _wire_drawing: bool = false
var _wire_erasing: bool = false
var _wire_from: Vector2i = Vector2i(-99, -99)
var _wire_to: Vector2i = Vector2i(-99, -99)

# ---- 布局与鼠标 ----
var _time: float = 0.0
var _ts: float = 56.0
var _origin: Vector2 = Vector2.ZERO
var _sb_cache: Dictionary = {}
var _painting: bool = false
## 当前笔画是不是右键擦除（左键绘制为 false，右键擦除为 true）。
var _stroke_erase: bool = false
var _last_cell: Vector2i = Vector2i(-99, -99)
var _drag_kind: String = ""        # "" / "left" / "right" / "top" / "bottom" / "tl" / "tr" / "bl" / "br"
var _drag_ts: float = 56.0
var _drag_origin: Vector2 = Vector2.ZERO
var _drag_cols: int = 0
var _drag_rows: int = 0
var _hover_cell: Vector2i = Vector2i(-99, -99)
## 鼠标在画布上的位置（用来判断落在格子的哪个三角形区域，决定单向门放在哪条边上，以及画虚化预览）。
var _hover_pos: Vector2 = Vector2.ZERO
var _hover_grip: String = ""

## 自定义关存档路径（测试里替换成临时文件，避免污染真实数据）。
var _levels_path: String = CustomLevelsScript.SAVE_PATH

# ---- 界面 ----
var _ui_font: Font
var _bold_font: Font
var _theme: Theme
var _hud_ui: Control
var _size_label: Label
var _name_edit: LineEdit
var _saved_option: OptionButton
var _status_label: Label
var _tip_label: Label
var _tool_buttons: Dictionary = {}
var _btn_play: Button
var _btn_save: Button
var _btn_copy: Button
var _saved_list: Array = []
var _toast_text: String = ""
var _toast_col: Color = Color.WHITE
var _toast_t: float = 0.0
var _toast_dur: float = 2.0


func _ready() -> void:
	_build_ui()
	get_viewport().size_changed.connect(_on_viewport_resized)
	_refresh_saved_option()
	if EditorStateScript.open_rows.size() > 0:
		_from_level(EditorStateScript.open_rows, EditorStateScript.open_doors, EditorStateScript.open_wires, EditorStateScript.open_buttons, EditorStateScript.open_gates)
		if EditorStateScript.open_name.strip_edges() != "":
			_name_edit.text = EditorStateScript.open_name
		else:
			_name_edit.text = CustomLevelsScript.suggest_name(_levels_path)
	else:
		_new_board(DEFAULT_COLS, DEFAULT_ROWS)
		_name_edit.text = CustomLevelsScript.suggest_name(_levels_path)
	_set_tool("wall")
	_recalc_layout()
	_refresh_ui()


# =====================================================================
#  盘面数据
# =====================================================================

func _new_board(cols: int, rows: int) -> void:
	_cols = clampi(cols, MIN_COLS, MAX_COLS)
	_rows = clampi(rows, MIN_ROWS, MAX_ROWS)
	_cells = []
	_marks = []
	_doors = {}
	_buttons = {}
	_gates = {}
	_wires = {}
	for r in _rows:
		var cr: Array = []
		var mr: Array = []
		for c in _cols:
			cr.append(KIND_EMPTY)
			mr.append(MARK_NONE)
		_cells.append(cr)
		_marks.append(mr)
	_enforce_border()


## 外圈永远是墙，且墙格不带任何终点标记。
func _enforce_border() -> void:
	for r in _rows:
		for c in _cols:
			if r == 0 or r == _rows - 1 or c == 0 or c == _cols - 1:
				_cells[r][c] = KIND_WALL
				_marks[r][c] = MARK_NONE


## 载入关卡草稿：rows 是格子行；单向门贴在格子边界上，单独通过 doors 传入（每项 [x, y, axis, dir_x, dir_y]）；
## 机关通过 wires（电线 [ax, ay, bx, by]，格点坐标）/ buttons（按钮格）/ gates（门格）传入，缺省为空。
func _from_level(rows: Array, doors: Array = [], wires: Array = [], buttons: Array = [], gates: Array = []) -> void:
	_from_rows(rows)
	for entry in doors:
		var info: Dictionary = SokobanScript.parse_door_entry(entry)
		if info.is_empty():
			continue
		_doors[info["key"]] = info["dir"]
	for entry in wires:
		for u in SokobanScript.parse_wire_entry(entry):
			_wires[u] = true
	for entry in buttons:
		var bc: Vector2i = SokobanScript.parse_cell_entry(entry)
		if _in_grid(bc):
			_buttons[bc] = true
	for entry in gates:
		var gc: Vector2i = SokobanScript.parse_cell_entry(entry)
		if _in_grid(gc):
			_gates[gc] = true
	_prune_doors()
	_prune_mechs()


## 只解析格子行。兼容旧草稿里写在格子里的门字符（^ v < >）：迁移成同一格朝箭头方向那条边上的边门，
## 原来的格子恢复为空地。
func _from_rows(rows: Array) -> void:
	var w := 0
	for r in rows:
		w = maxi(w, String(r).length())
	_cols = clampi(maxi(w, MIN_COLS), MIN_COLS, MAX_COLS)
	_rows = clampi(maxi(rows.size(), MIN_ROWS), MIN_ROWS, MAX_ROWS)
	_cells = []
	_marks = []
	_doors = {}
	_buttons = {}
	_gates = {}
	_wires = {}
	for r in _rows:
		var cr: Array = []
		var mr: Array = []
		var line := String(rows[r]) if r < rows.size() else ""
		for c in _cols:
			var ch := line[c] if c < line.length() else " "
			var kind := KIND_EMPTY
			var mark := MARK_NONE
			if LEGACY_DOOR_CHARS.has(ch):
				var d: Vector2i = LEGACY_DOOR_CHARS[ch]
				var pos := Vector2i(c, r)
				_doors[SokobanScript.edge_key(pos, pos + d)] = d
			else:
				match ch:
					"#":
						kind = KIND_WALL
					"$":
						kind = KIND_BOX
					"*":
						kind = KIND_BOX
						mark = MARK_BOX_GOAL
					"@":
						kind = KIND_PLAYER
					"+":
						kind = KIND_PLAYER
						mark = MARK_BOX_GOAL
					".":
						mark = MARK_BOX_GOAL
					"E":
						mark = MARK_PLAYER_GOAL
					"e":
						kind = KIND_PLAYER
						mark = MARK_PLAYER_GOAL
					"b":
						kind = KIND_BOX
						mark = MARK_PLAYER_GOAL
			cr.append(kind)
			mr.append(mark)
		_cells.append(cr)
		_marks.append(mr)
	_enforce_border()
	_prune_doors()


func _to_rows() -> Array:
	var rows: Array = []
	for r in _rows:
		var line := ""
		for c in _cols:
			var kind: int = int(_cells[r][c])
			var mark: int = int(_marks[r][c])
			if kind == KIND_WALL:
				line += "#"
			elif mark == MARK_PLAYER_GOAL:
				if kind == KIND_BOX:
					line += "b"
				elif kind == KIND_PLAYER:
					line += "e"
				else:
					line += "E"
			elif kind == KIND_BOX:
				line += "*" if mark == MARK_BOX_GOAL else "$"
			elif kind == KIND_PLAYER:
				line += "+" if mark == MARK_BOX_GOAL else "@"
			elif mark == MARK_BOX_GOAL:
				line += "."
			else:
				line += " "
		rows.append(line)
	return rows


## 当前全部单向门（按行、列、先竖边后横边稳定输出），每项 [x, y, axis, dir_x, dir_y]。
func _to_doors() -> Array:
	var out: Array = []
	for r in _rows:
		for c in _cols:
			for axis in [SokobanScript.EDGE_VERT, SokobanScript.EDGE_HORIZ]:
				var key := Vector3i(c, r, axis)
				if _doors.has(key):
					out.append(SokobanScript.door_entry(key, _doors[key]))
	return out


## 删掉不合法的门：两侧必须都在盘面内、且都不是墙（画墙 / 擦除 / 缩小盘面后靠它自动清理）。
func _prune_doors() -> void:
	for key in _doors.keys():
		var ends: Array[Vector2i] = SokobanScript.edge_cells(key)
		if ends.size() < 2:
			_doors.erase(key)
			continue
		var a: Vector2i = ends[0]
		var b: Vector2i = ends[1]
		if not _in_grid(a) or not _in_grid(b) or int(_cells[a.y][a.x]) == KIND_WALL or int(_cells[b.y][b.x]) == KIND_WALL:
			_doors.erase(key)


## 当前全部按钮格（按行、列排序），每项 [x, y]。
func _to_buttons() -> Array:
	return _cell_dict_to_list(_buttons)


## 当前全部门格（按行、列排序），每项 [x, y]。
func _to_gates() -> Array:
	return _cell_dict_to_list(_gates)


func _cell_dict_to_list(d: Dictionary) -> Array:
	var out: Array = []
	for r in _rows:
		for c in _cols:
			if d.has(Vector2i(c, r)):
				out.append([c, r])
	return out


## 当前全部电线（规范化的单位线段，每项 [ax, ay, bx, by]，按端点排序）。
func _to_wires() -> Array:
	return SokobanScript.normalize_wires(_wires.keys())


## 删掉不合法的机关：按钮是地毯类，只要在盘面内、不在墙 / 门格上；门是阻挡实体，只能留在空地板格上
## （墙 / 箱子 / 玩家 / 终点 / 按钮都把门挤掉，和按钮同格时保留按钮）；
## 电线两端必须在盘面格点范围内（画墙 / 擦除 / 缩小盘面后靠它自动清理）。
func _prune_mechs() -> void:
	for c in _buttons.keys():
		var bc: Vector2i = c
		if not _in_grid(bc) or int(_cells[bc.y][bc.x]) == KIND_WALL or _gates.has(bc):
			_buttons.erase(c)
	for c in _gates.keys():
		var gc: Vector2i = c
		if not _in_grid(gc) or int(_cells[gc.y][gc.x]) != KIND_EMPTY or int(_marks[gc.y][gc.x]) != MARK_NONE or _buttons.has(gc):
			_gates.erase(c)
	var max_lx: int = _cols * 2
	var max_ly: int = _rows * 2
	for u in _wires.keys():
		var k: Vector4i = u
		if k.x < 0 or k.y < 0 or k.z < 0 or k.w < 0 or k.x > max_lx or k.z > max_lx or k.y > max_ly or k.w > max_ly:
			_wires.erase(u)


func _in_grid(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < _cols and cell.y < _rows


func _is_border(cell: Vector2i) -> bool:
	return cell.x == 0 or cell.y == 0 or cell.x == _cols - 1 or cell.y == _rows - 1


## 按格子的两条对角线把正方形分成四个三角形：鼠标落在哪个三角形里，就选对应的那条边（返回朝外的方向）。
func _triangle_dir(cell: Vector2i, pos: Vector2) -> Vector2i:
	var local: Vector2 = (pos - _origin) / maxf(_ts, 1.0) - (Vector2(cell) + Vector2(0.5, 0.5))
	if absf(local.x) >= absf(local.y):
		return DOOR_RIGHT if local.x >= 0.0 else DOOR_LEFT
	return DOOR_DOWN if local.y >= 0.0 else DOOR_UP


## 在 cell 格朝 out_dir 的那条边上放门是否合法：两侧都得是盘面内可走的格子（不能贴墙或外圈）。
func _door_edge_valid(cell: Vector2i, out_dir: Vector2i) -> bool:
	if not _in_grid(cell) or absi(out_dir.x) + absi(out_dir.y) != 1:
		return false
	var nb: Vector2i = cell + out_dir
	if not _in_grid(nb) or _is_border(cell) or _is_border(nb):
		return false
	return int(_cells[cell.y][cell.x]) != KIND_WALL and int(_cells[nb.y][nb.x]) != KIND_WALL


## 以格坐标表示的边界中点 → 像素坐标（cell 格朝 out_dir 的那条边的中点）。
func _edge_mid_px(cell: Vector2i, out_dir: Vector2i) -> Vector2:
	return _origin + (Vector2(cell) + Vector2(0.5, 0.5) + Vector2(out_dir) * 0.5) * _ts


## 在 cell 格朝 out_dir 的那条边上放一扇单向门（reverse = true 时允许方向反过来：从相邻格跨进 cell 格）。
func _place_door(cell: Vector2i, out_dir: Vector2i, reverse: bool = false) -> bool:
	if not _door_edge_valid(cell, out_dir):
		_push_toast("单向门要放在两格之间：这条边两侧都必须是可走的格子（不能贴墙或外圈）", Color("#ffcf80"))
		return false
	var key: Vector3i = SokobanScript.edge_key(cell, cell + out_dir)
	_doors[key] = (-out_dir) if reverse else out_dir
	_after_edit()
	return true


## 擦除 cell 格朝 out_dir 的那条边上的单向门（没有门时返回 false）。
func _erase_door(cell: Vector2i, out_dir: Vector2i) -> bool:
	if not _in_grid(cell) or absi(out_dir.x) + absi(out_dir.y) != 1:
		return false
	var nb: Vector2i = cell + out_dir
	if not _in_grid(nb):
		return false
	var key: Vector3i = SokobanScript.edge_key(cell, nb)
	if not _doors.has(key):
		return false
	_doors.erase(key)
	_after_edit()
	return true


## 单向门工具：按鼠标在格子里的三角形决定放在哪条边上，箭头方向由 _door_rev 决定；erase = 右键擦除那条边上的门。
func _apply_door(cell: Vector2i, pos: Vector2, erase: bool) -> void:
	if not _in_grid(cell):
		return
	var out_dir: Vector2i = _triangle_dir(cell, pos)
	if erase:
		_erase_door(cell, out_dir)
		return
	if _is_border(cell):
		_push_toast("外圈是固定的墙，不能编辑", Color("#ffcf80"))
		return
	_place_door(cell, out_dir, _door_rev)


## 按钮 / 门工具：左键把这格设成按钮或门，右键只擦掉这格上的按钮 / 门（不动格子里的物品 / 终点标记）。
## 层级规则见 _can_place：按钮（地毯）可放在地板 / 终点 / 物品所在格上；门（阻挡实体）只能放在空地板格上。
func _apply_mech_cell(cell: Vector2i, tool: String, erase: bool) -> void:
	if not _in_grid(cell):
		return
	if _is_border(cell):
		if not erase:
			_push_toast("外圈是固定的墙，不能编辑", Color("#ffcf80"))
		return
	if erase:
		var removed: bool = _buttons.erase(cell) if tool == "button" else _gates.erase(cell)
		if removed:
			_after_edit()
		return
	if not _can_place(cell, tool):
		_push_toast(_place_blocked_reason(cell, tool), Color("#ffcf80"))
		return
	if tool == "button":
		_buttons[cell] = true
	else:
		_gates[cell] = true
	_after_edit()


## 这一格上能不能用这个工具（只判断层级规则，不改动盘面）：
## - 地板 / 擦除：替换整格；墙：只能画在空地板格上（不能压住箱子 / 玩家 / 终点 / 按钮 / 门）；
## - 地毯类（按钮、箱子终点、玩家终点）：不能放在墙 / 门格上；可以互相叠（终点只能是一种，放新终点会换掉旧终点）；
## - 物品类（箱子、玩家）：放在地毯（地板 / 终点 / 按钮，可带标记）上；不能放在墙 / 门格上，也不能叠在另一种物品上；
## - 门：阻挡实体，只能放在空的地板格上（不能压在箱子 / 玩家 / 终点 / 按钮上）；已经是门则重复放置视为允许。
## 外圈固定墙由调用方拦截；电线是地下设施，走格点，不参与格子层级。
func _can_place(cell: Vector2i, tool: String) -> bool:
	if not _in_grid(cell) or _is_border(cell):
		return false
	var kind: int = int(_cells[cell.y][cell.x])
	var mark: int = int(_marks[cell.y][cell.x])
	var has_gate: bool = _gates.has(cell)
	match tool:
		"floor":
			return true
		"wall":
			return kind == KIND_EMPTY and mark == MARK_NONE and not _buttons.has(cell) and not has_gate
		"button":
			return kind != KIND_WALL and not has_gate
		"box", "player":
			if kind == KIND_WALL or has_gate:
				return false
			if kind == KIND_BOX or kind == KIND_PLAYER:
				return (tool == "box") == (kind == KIND_BOX)
			return true
		"box_goal", "player_goal":
			return kind != KIND_WALL and not has_gate
		"gate":
			if has_gate:
				return true
			return kind == KIND_EMPTY and mark == MARK_NONE and not _buttons.has(cell)
		_:
			return true


## 放不下的原因（给提示条用）。
func _place_blocked_reason(cell: Vector2i, tool: String) -> String:
	var kind: int = int(_cells[cell.y][cell.x])
	if kind == KIND_WALL:
		if tool == "gate":
			return "门只能放在空的地板格上，不能放在墙上"
		return "这格是墙，不能在上面放东西（先用「地板 / 擦除」擦掉）"
	if _gates.has(cell) and tool != "gate":
		return "门格上不能放东西（先用右键或「地板 / 擦除」擦掉门）"
	if tool == "gate":
		return "门只能放在空的地板格上：不能压在箱子 / 玩家 / 终点 / 按钮上"
	if tool == "wall":
		return "墙只能画在空地板格上：先擦掉这格上的东西"
	if tool == "box":
		return "这格已经有玩家起点了：物品不能叠在物品上"
	if tool == "player":
		return "这格已经有箱子了：物品不能叠在物品上"
	return "这里不能放这个"


# ---------------------------------------------------------------- 电线：格点吸附与拖画

## 像素 → 最近的格点（半格点阵：格子中心 = (2x+1, 2y+1)，角点 = (2x, 2y)，边中点 = (2x+1, 2y) / (2x, 2y+1)）。
func _lat_at(pos: Vector2) -> Vector2i:
	var local: Vector2 = (pos - _origin) / maxf(_ts, 1.0) * 2.0
	return Vector2i(clampi(int(roundf(local.x)), 0, _cols * 2), clampi(int(roundf(local.y)), 0, _rows * 2))


## 格点 → 像素坐标。
func _lat_to_px(lat: Vector2i) -> Vector2:
	return _origin + Vector2(lat) * (_ts * 0.5)


## 鼠标是否在棋盘范围内（tol 以格为单位，允许压到棋盘外一点）。
func _pos_in_board(pos: Vector2, tol: float = 0.5) -> bool:
	var local: Vector2 = (pos - _origin) / maxf(_ts, 1.0)
	return local.x >= -tol and local.y >= -tol and local.x <= float(_cols) + tol and local.y <= float(_rows) + tol


## 从格点 a 出发，把鼠标位置吸附成最近的“与 a 水平 / 竖直 / 45° 对齐”的格点（终点），限制在盘面格点范围内。
## 鼠标几乎就在 a 上（投影不足半步）时返回 a 本身。
func _wire_snap_end(a: Vector2i, mouse: Vector2) -> Vector2i:
	var local: Vector2 = (mouse - _origin) / maxf(_ts, 1.0) * 2.0
	var dx: float = local.x - float(a.x)
	var dy: float = local.y - float(a.y)
	var best_dir := Vector2i.ZERO
	var best_score: float = 0.35     # 至少朝某个方向走出约半步，否则视为没拖动
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		var dir_len: float = sqrt(float(dir.x * dir.x + dir.y * dir.y))
		var score: float = (dx * float(dir.x) + dy * float(dir.y)) / dir_len
		if score > best_score:
			best_score = score
			best_dir = dir
	if best_dir == Vector2i.ZERO:
		return a
	var proj: float = (dx * float(best_dir.x) + dy * float(best_dir.y)) / float(best_dir.x * best_dir.x + best_dir.y * best_dir.y)
	var steps: int = maxi(int(roundf(proj)), 0)
	# 不超出盘面格点范围
	if best_dir.x > 0:
		steps = mini(steps, _cols * 2 - a.x)
	elif best_dir.x < 0:
		steps = mini(steps, a.x)
	if best_dir.y > 0:
		steps = mini(steps, _rows * 2 - a.y)
	elif best_dir.y < 0:
		steps = mini(steps, a.y)
	return a + best_dir * maxi(steps, 0)


## 电线工具左键按下：记住起点格点，开始拖画。
func _begin_wire(pos: Vector2) -> void:
	if not _pos_in_board(pos):
		return
	_wire_from = _lat_at(pos)
	_wire_to = _wire_from
	_wire_drawing = true
	queue_redraw()


## 拖画中：终点吸附到与起点水平 / 竖直 / 45° 的最近格点。
func _wire_drag_to(pos: Vector2) -> void:
	if not _wire_drawing:
		return
	_wire_to = _wire_snap_end(_wire_from, pos)
	queue_redraw()


## 松开左键：把起点 → 终点这一条直线（拆成单位线段）画进 _wires（已有的线段不重复加）。
## 画完自动连通：不需要手动“连线”，端点落在按钮 / 门的格子中心就算接上。
func _end_wire(commit: bool = true) -> void:
	if not _wire_drawing:
		return
	_wire_drawing = false
	var a: Vector2i = _wire_from
	var b: Vector2i = _wire_to
	_wire_from = Vector2i(-99, -99)
	_wire_to = Vector2i(-99, -99)
	if commit and a != b:
		var added := 0
		for u in SokobanScript.wire_units_from_segment(a.x, a.y, b.x, b.y):
			if not _wires.has(u):
				_wires[u] = true
				added += 1
		if added > 0:
			_after_edit()
			return
	queue_redraw()


## 点到线段的距离（像素）。
func _dist_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var l2: float = ab.length_squared()
	if l2 <= 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## 电线工具右键：擦掉离 pos 最近的那根单位电线（距离在 ~0.38 格以内）。
func _erase_wire_at(pos: Vector2) -> bool:
	if _wires.is_empty():
		return false
	var found := false
	var best_key := Vector4i.ZERO
	var best_d: float = _ts * 0.38
	for u in _wires.keys():
		var k: Vector4i = u
		var d: float = _dist_point_segment(pos, _lat_to_px(Vector2i(k.x, k.y)), _lat_to_px(Vector2i(k.z, k.w)))
		if d <= best_d:
			found = true
			best_d = d
			best_key = k
	if not found:
		return false
	_wires.erase(best_key)
	_after_edit()
	return true


## 在指定格子上使用工具（erase = true 或 tool = "" / "floor" 表示擦除整格）。
## pos = 鼠标位置：单向门工具用它判断落在格子的哪个三角形区域（决定放哪条边 / 擦哪条边）；其他工具忽略。
func _paint(cell: Vector2i, tool: String, erase: bool = false, pos: Vector2 = Vector2.INF) -> void:
	if not _in_grid(cell):
		return
	if tool == "door":
		_apply_door(cell, _hover_pos if pos == Vector2.INF else pos, erase)
		return
	if _is_border(cell):
		if not erase:
			_push_toast("外圈是固定的墙，不能编辑", Color("#ffcf80"))
		return
	var r: int = cell.y
	var c: int = cell.x
	var effective: String = "" if erase else tool
	if effective == "button" or effective == "gate":
		_apply_mech_cell(cell, effective, false)
		return
	if effective != "" and not _can_place(cell, effective):
		_push_toast(_place_blocked_reason(cell, effective), Color("#ffcf80"))
		return
	match effective:
		"", "floor":
			_cells[r][c] = KIND_EMPTY
			_marks[r][c] = MARK_NONE
			_buttons.erase(cell)
			_gates.erase(cell)
		"wall":
			_cells[r][c] = KIND_WALL
			_marks[r][c] = MARK_NONE
			_buttons.erase(cell)
			_gates.erase(cell)
		"box":
			# 物品层：只改物品，保留底下的地毯（箱子终点 / 玩家终点 / 按钮）
			_cells[r][c] = KIND_BOX
		"box_goal":
			# 地毯层（箱子终点）：保留已有物品（箱子 / 玩家）与按钮，换掉另一种终点
			_marks[r][c] = MARK_BOX_GOAL
		"player":
			# 玩家起点只能有 1 个：旧位置清掉玩家，保留那格的地毯（终点 / 按钮）
			for rr in _rows:
				for cc in _cols:
					if int(_cells[rr][cc]) == KIND_PLAYER and not (rr == r and cc == c):
						_cells[rr][cc] = KIND_EMPTY
			_cells[r][c] = KIND_PLAYER
		"player_goal":
			# 玩家终点只能有 1 个：地毯层，保留已有物品（箱子 / 玩家）与按钮，换掉箱子终点
			for rr in _rows:
				for cc in _cols:
					if int(_marks[rr][cc]) == MARK_PLAYER_GOAL and not (rr == r and cc == c):
						_marks[rr][cc] = MARK_NONE
			_marks[r][c] = MARK_PLAYER_GOAL
		_:
			return
	_after_edit()


## 改变盘面大小。默认保留左上角内容（拖右边 / 下边 / 右下角）；
## anchor_right = true 时固定右边界（拖左边 / 左上角 / 左下角：左边加出来的列补在左侧，原有内容整体右移）；
## anchor_bottom = true 时固定下边界（拖上边 / 左上角 / 右上角：上边加出来的行补在上方，原有内容整体下移）。
## 超出的部分截掉；外圈重新固定为墙；落在被截掉 / 变成墙的边上的门清掉，其余门随内容一起平移。
func _resize(new_cols: int, new_rows: int, anchor_right: bool = false, anchor_bottom: bool = false) -> void:
	var nc: int = clampi(new_cols, MIN_COLS, MAX_COLS)
	var nr: int = clampi(new_rows, MIN_ROWS, MAX_ROWS)
	if nc == _cols and nr == _rows:
		return
	var old_cells: Array = _cells
	var old_marks: Array = _marks
	var old_doors: Dictionary = _doors
	var old_buttons: Dictionary = _buttons
	var old_gates: Dictionary = _gates
	var old_wires: Dictionary = _wires
	var oc: int = _cols
	var orow: int = _rows
	# 旧内容在新盘面里的偏移：固定右边界 → 变宽时整体右移（左边补新列）；固定下边界 → 变高时整体下移（上边补新行）
	var off_x: int = (nc - oc) if anchor_right else 0
	var off_y: int = (nr - orow) if anchor_bottom else 0
	_cols = nc
	_rows = nr
	_cells = []
	_marks = []
	for r in _rows:
		var cr: Array = []
		var mr: Array = []
		var sr: int = r - off_y
		for c in _cols:
			var sc: int = c - off_x
			if sr >= 0 and sr < orow and sc >= 0 and sc < oc:
				cr.append(old_cells[sr][sc])
				mr.append(old_marks[sr][sc])
			else:
				cr.append(KIND_EMPTY)
				mr.append(MARK_NONE)
		_cells.append(cr)
		_marks.append(mr)
	_doors = {}
	for key in old_doors.keys():
		_doors[Vector3i(int(key.x) + off_x, int(key.y) + off_y, int(key.z))] = old_doors[key]
	# 按钮 / 门随格子平移；电线是格点坐标（半格单位），整体平移 2 * 偏移，超出新盘面范围的单位线段截掉
	_buttons = {}
	for bc in old_buttons.keys():
		_buttons[Vector2i(int(bc.x) + off_x, int(bc.y) + off_y)] = true
	_gates = {}
	for gc in old_gates.keys():
		_gates[Vector2i(int(gc.x) + off_x, int(gc.y) + off_y)] = true
	_wires = {}
	for u in old_wires.keys():
		var na := Vector2i(int(u.x) + off_x * 2, int(u.y) + off_y * 2)
		var nb := Vector2i(int(u.z) + off_x * 2, int(u.w) + off_y * 2)
		if na.x >= 0 and na.y >= 0 and nb.x >= 0 and nb.y >= 0 and na.x <= nc * 2 and nb.x <= nc * 2 and na.y <= nr * 2 and nb.y <= nr * 2:
			_wires[SokobanScript.wire_key(na, nb)] = true
	_enforce_border()
	_after_edit()


func _after_edit() -> void:
	_prune_doors()
	_prune_mechs()
	_refresh_ui()
	queue_redraw()


# =====================================================================
#  布局与手柄拖拽
# =====================================================================

func _recalc_layout() -> void:
	var vs: Vector2 = get_viewport_rect().size
	var area := Rect2(0.0, TOP_H, vs.x, maxf(vs.y - TOP_H - BOTTOM_H, 120.0))
	# 四周都留出手柄与面板阴影的位置，棋盘连同四边手柄整体居中
	var margin := Vector2(GRIP_W + 26.0, GRIP_W + 22.0)
	var usable := Rect2(area.position + margin, area.size - margin * 2.0)
	var fit: float = minf(usable.size.x * 0.96 / float(maxi(_cols, 1)), usable.size.y * 0.96 / float(maxi(_rows, 1)))
	_ts = clampf(floorf(fit), 18.0, 70.0)
	var board_size := Vector2(_cols, _rows) * _ts
	_origin = (usable.position + (usable.size - board_size) * 0.5).round()


func _on_viewport_resized() -> void:
	if _drag_kind == "":
		_recalc_layout()
	queue_redraw()


func _cell_at(pos: Vector2) -> Vector2i:
	var local: Vector2 = (pos - _origin) / maxf(_ts, 1.0)
	return Vector2i(floori(local.x), floori(local.y))


## 四个角手柄（tl / tr / bl / br）的矩形，画在棋盘四角外沿。
func _corner_rect(corner: String) -> Rect2:
	var grid := Rect2(_origin, Vector2(_cols, _rows) * _ts)
	var cs: float = GRIP_W + 8.0
	match corner:
		"tl":
			return Rect2(grid.position - Vector2(cs + 2.0, cs + 2.0), Vector2(cs, cs))
		"tr":
			return Rect2(Vector2(grid.end.x + 2.0, grid.position.y - cs - 2.0), Vector2(cs, cs))
		"bl":
			return Rect2(Vector2(grid.position.x - cs - 2.0, grid.end.y + 2.0), Vector2(cs, cs))
		"br":
			return Rect2(grid.end + Vector2(2.0, 2.0), Vector2(cs, cs))
	return Rect2()


## 四条边手柄（left / right / top / bottom）的矩形，贴着棋盘外沿。
func _edge_rect(side: String) -> Rect2:
	var grid := Rect2(_origin, Vector2(_cols, _rows) * _ts)
	match side:
		"left":
			return Rect2(Vector2(grid.position.x - 2.0 - GRIP_W, grid.position.y + 8.0), Vector2(GRIP_W, maxf(grid.size.y - 16.0, GRIP_W)))
		"right":
			return Rect2(Vector2(grid.end.x + 2.0, grid.position.y + 8.0), Vector2(GRIP_W, maxf(grid.size.y - 16.0, GRIP_W)))
		"top":
			return Rect2(Vector2(grid.position.x + 8.0, grid.position.y - 2.0 - GRIP_W), Vector2(maxf(grid.size.x - 16.0, GRIP_W), GRIP_W))
		"bottom":
			return Rect2(Vector2(grid.position.x + 8.0, grid.end.y + 2.0), Vector2(maxf(grid.size.x - 16.0, GRIP_W), GRIP_W))
	return Rect2()


## 鼠标位置命中了哪个边框手柄："" / "left" / "right" / "top" / "bottom" / "tl" / "tr" / "bl" / "br"（先判四角）。
func _hit_grip(pos: Vector2) -> String:
	for corner in ["tl", "tr", "bl", "br"]:
		if _corner_rect(corner).grow(GRIP_HIT).has_point(pos):
			return corner
	for side in ["left", "right", "top", "bottom"]:
		if _edge_rect(side).grow(GRIP_HIT).has_point(pos):
			return side
	return ""


func _begin_resize(kind: String) -> void:
	_drag_kind = kind
	_drag_ts = _ts
	_drag_origin = _origin
	_drag_cols = _cols
	_drag_rows = _rows
	_painting = false
	_stroke_erase = false
	_last_cell = Vector2i(-99, -99)


## 拖动边框：被拖的那条边贴着鼠标走，对边固定不动，实时改变盘面大小。
## 拖左边 / 上边时新增的列 / 行补在左侧 / 上方，原有内容整体平移，不改变相对位置。
func _drag_resize_to(mouse: Vector2) -> void:
	if _drag_kind == "":
		return
	var ts: float = maxf(_drag_ts, 1.0)
	var k: String = _drag_kind
	var nc: int = _cols
	var nr: int = _rows
	var right_x: float = _drag_origin.x + float(_drag_cols) * ts
	var bottom_y: float = _drag_origin.y + float(_drag_rows) * ts
	if k in ["left", "right", "tl", "tr", "bl", "br"]:
		if k in ["left", "tl", "bl"]:
			nc = int(round((right_x - mouse.x) / ts))
		else:
			nc = int(round((mouse.x - _drag_origin.x) / ts))
		nc = clampi(nc, MIN_COLS, MAX_COLS)
	if k in ["top", "bottom", "tl", "tr", "bl", "br"]:
		if k in ["top", "tl", "tr"]:
			nr = int(round((bottom_y - mouse.y) / ts))
		else:
			nr = int(round((mouse.y - _drag_origin.y) / ts))
		nr = clampi(nr, MIN_ROWS, MAX_ROWS)
	var anchor_right: bool = k in ["left", "tl", "bl"]
	var anchor_bottom: bool = k in ["top", "tl", "tr"]
	_resize(nc, nr, anchor_right, anchor_bottom)
	# 拖动过程中 _ts 锁定；固定对边，让被拖的那条边在画面上贴着鼠标（松手后再整体重新居中）
	if anchor_right:
		_origin.x = _drag_origin.x + float(_drag_cols - _cols) * ts
	if anchor_bottom:
		_origin.y = _drag_origin.y + float(_drag_rows - _rows) * ts


func _end_resize() -> void:
	_drag_kind = ""
	_recalc_layout()


# =====================================================================
#  输入
# =====================================================================

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_R:
			_toggle_door_reverse()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var g: String = _hit_grip(mb.position)
				if g != "":
					_begin_resize(g)
					get_viewport().set_input_as_handled()
					return
				if _tool == "wire":
					# 电线工具：左键按住拖动，从最近的格点画到另一个格点（松开时落线）
					_begin_wire(mb.position)
					get_viewport().set_input_as_handled()
					return
				# 在棋盘外按下也可以，拖进棋盘后从进入的格子开始连续绘制
				_begin_stroke(mb.position, false)
				get_viewport().set_input_as_handled()
			else:
				if _drag_kind != "":
					_end_resize()
				if _wire_drawing:
					_end_wire(true)
				_end_stroke()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				if _tool == "wire":
					# 电线工具：右键点 / 拖擦除最近的单位电线
					_wire_erasing = true
					_erase_wire_at(mb.position)
					get_viewport().set_input_as_handled()
					return
				# 右键同样支持按住拖动，连续擦除划过 / 跳过的格子
				_begin_stroke(mb.position, true)
				get_viewport().set_input_as_handled()
			else:
				_wire_erasing = false
				_end_stroke()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drag_kind != "":
			_drag_resize_to(mm.position)
		elif _wire_drawing:
			_wire_drag_to(mm.position)
		elif _wire_erasing:
			_erase_wire_at(mm.position)
		elif _painting:
			# 真实鼠标事件里按键若已松开（在窗外松手等情况）就结束笔画；测试合成的移动事件 button_mask 为 0，照常连画。
			var mask: int = mm.button_mask
			if mask != 0:
				var need: int = MOUSE_BUTTON_MASK_RIGHT if _stroke_erase else MOUSE_BUTTON_MASK_LEFT
				if (mask & need) == 0:
					_end_stroke()
					return
			_stroke_to(mm.position)


## 开始一笔：左键绘制（erase=false）或右键擦除（erase=true）。落点在棋盘内就立刻画这一格。
func _begin_stroke(pos: Vector2, erase: bool) -> void:
	_painting = true
	_stroke_erase = erase
	_last_cell = Vector2i(-99, -99)
	_stroke_to(pos)


## 结束当前笔画（松开鼠标 / 拖动改尺寸 / 换工具时调用）。
func _end_stroke() -> void:
	_painting = false
	_stroke_erase = false
	_last_cell = Vector2i(-99, -99)


## 笔画经过 pos：从上一格到当前格沿途补齐中间的格子（快速拖动也不会漏格）。
func _stroke_to(pos: Vector2) -> void:
	if not _painting:
		return
	var cell: Vector2i = _cell_at(pos)
	if not _in_grid(cell):
		return
	if cell == _last_cell:
		return
	var tool: String = _tool
	var erase: bool = _stroke_erase
	if _last_cell.x < 0 or _last_cell.y < 0:
		_last_cell = cell
		_paint(cell, tool, erase, pos)
		return
	var pts: Array[Vector2i] = _line_cells(_last_cell, cell)
	_last_cell = cell
	for i in range(1, pts.size()):
		_paint(pts[i], tool, erase, pos)


## 两格之间的连线（Bresenham 整数网格，含起点与终点）。
func _line_cells(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x0: int = from.x
	var y0: int = from.y
	var x1: int = to.x
	var y1: int = to.y
	var dx: int = absi(x1 - x0)
	var dy: int = -absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx + dy
	while true:
		out.append(Vector2i(x0, y0))
		if x0 == x1 and y0 == y1:
			break
		var e2: int = err * 2
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return out


func _process(delta: float) -> void:
	_time += delta
	var mp: Vector2 = get_local_mouse_position()
	_hover_pos = mp
	_hover_grip = _hit_grip(mp) if _drag_kind == "" else _drag_kind
	var cell: Vector2i = _cell_at(mp)
	_hover_cell = cell if _in_grid(cell) else Vector2i(-99, -99)
	var shape: int = Input.CURSOR_ARROW
	match (_drag_kind if _drag_kind != "" else _hover_grip):
		"left", "right":
			shape = Input.CURSOR_HSIZE
		"top", "bottom":
			shape = Input.CURSOR_VSIZE
		"tl", "br":
			shape = Input.CURSOR_FDIAGSIZE
		"tr", "bl":
			shape = Input.CURSOR_BDIAGSIZE
	if _tool == "wire" and _drag_kind == "" and _hover_grip == "":
		shape = Input.CURSOR_CROSS
	Input.set_default_cursor_shape(shape)
	if _toast_t > 0.0:
		_toast_t = maxf(0.0, _toast_t - delta)
	queue_redraw()


# =====================================================================
#  界面
# =====================================================================

func _build_ui() -> void:
	# 嵌入式中文字体（与 main.gd 相同的 Noto Sans SC 子集）：Web 版无法读系统字体。
	_ui_font = preload("res://fonts/NotoSansSC-Regular-subset.ttf")
	_bold_font = preload("res://fonts/NotoSansSC-Bold-subset.ttf")
	_theme = Theme.new()
	_theme.default_font = _ui_font
	_theme.default_font_size = 18

	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_hud_ui = Control.new()
	_hud_ui.theme = _theme
	_hud_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud_ui)
	_hud_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# ---------- 顶栏 ----------
	var top_margin := MarginContainer.new()
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_ui.add_child(top_margin)
	top_margin.anchor_left = 0.0
	top_margin.anchor_right = 1.0
	top_margin.anchor_top = 0.0
	top_margin.anchor_bottom = 0.0
	top_margin.offset_left = 26.0
	top_margin.offset_right = -26.0
	top_margin.offset_top = 14.0
	top_margin.offset_bottom = 14.0 + 64.0

	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _panel_style(Color("#131c2e"), 0.94, 20, Color("#2a3a58"), 1, 16, 8, 12, Color(0, 0, 0, 0.35)))
	top_margin.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(row)

	var title := _make_label("关卡编辑器", 26, C_TEXT, true)
	row.add_child(title)

	var size_pill := PanelContainer.new()
	size_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_pill.add_theme_stylebox_override("panel", _panel_style(Color(0.96, 0.73, 0.26, 0.13), 1.0, 14, Color(0.96, 0.73, 0.26, 0.45), 1, 12, 5))
	size_pill.tooltip_text = "盘面尺寸（含外墙）"
	row.add_child(size_pill)
	_size_label = _make_label("8 × 6", 16, Color("#ffd57d"))
	size_pill.add_child(_size_label)

	var name_lbl := _make_label("名称", 15, C_TEXT_DIM)
	row.add_child(name_lbl)
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(176, 40)
	_name_edit.max_length = 16
	_name_edit.placeholder_text = "关卡名称"
	_name_edit.add_theme_font_override("font", _ui_font)
	_name_edit.add_theme_font_size_override("font_size", 16)
	_name_edit.add_theme_color_override("font_color", C_TEXT)
	_name_edit.add_theme_color_override("font_placeholder_color", Color("#6c7d9d"))
	_name_edit.add_theme_stylebox_override("normal", _panel_style(Color("#1a2438"), 1.0, 12, Color("#31415f"), 1, 10, 6))
	_name_edit.add_theme_stylebox_override("focus", _panel_style(Color("#1c2840"), 1.0, 12, Color(0.96, 0.73, 0.26, 0.75), 1, 10, 6))
	_name_edit.text_changed.connect(_on_name_changed)
	row.add_child(_name_edit)

	_saved_option = OptionButton.new()
	_saved_option.custom_minimum_size = Vector2(146, 40)
	_saved_option.focus_mode = Control.FOCUS_NONE
	_saved_option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_saved_option.add_theme_font_override("font", _ui_font)
	_saved_option.add_theme_font_size_override("font_size", 15)
	_saved_option.add_theme_color_override("font_color", Color("#dfe7f7"))
	_saved_option.add_theme_color_override("font_hover_color", Color("#ffe7b0"))
	_saved_option.add_theme_stylebox_override("normal", _panel_style(Color("#1c2740"), 1.0, 12, Color("#31415f"), 1, 10, 5))
	_saved_option.add_theme_stylebox_override("hover", _panel_style(Color("#283755"), 1.0, 12, Color("#3a4d72"), 1, 10, 5))
	_saved_option.add_theme_stylebox_override("pressed", _panel_style(Color("#151e30"), 1.0, 12, Color("#3a4d72"), 1, 10, 5))
	_saved_option.item_selected.connect(_on_saved_selected)
	row.add_child(_saved_option)
	var pm := _saved_option.get_popup()
	pm.add_theme_stylebox_override("panel", _panel_style(Color("#131c2e"), 1.0, 12, Color("#3a4d72"), 1, 8, 8))
	pm.add_theme_font_override("font", _ui_font)
	pm.add_theme_font_size_override("font_size", 15)
	pm.add_theme_color_override("font_color", Color("#dfe7f7"))
	pm.add_theme_color_override("font_hover_color", Color("#ffd57d"))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	_btn_play = _make_button("试玩", true, 78, 42)
	_btn_play.tooltip_text = "直接进入游戏试玩当前盘面（结构完整后才可用）"
	_btn_play.pressed.connect(_on_playtest)
	row.add_child(_btn_play)
	_btn_save = _make_button("保存", false, 74, 42)
	_btn_save.tooltip_text = "保存为自定义关卡（同名覆盖），之后可在选关面板里玩"
	_btn_save.pressed.connect(_on_save)
	row.add_child(_btn_save)
	_btn_copy = _make_button("复制文本", false, 104, 42)
	_btn_copy.tooltip_text = "把地图字符复制到剪贴板，方便发给别人"
	_btn_copy.pressed.connect(_on_copy_text)
	row.add_child(_btn_copy)
	var btn_back := _make_button("返回游戏", false, 104, 42)
	btn_back.tooltip_text = "不保存草稿直接回到游戏（保存过的关卡不受影响）"
	btn_back.pressed.connect(_on_back)
	row.add_child(btn_back)

	# ---------- 底栏：工具栏 + 校验状态 + 操作提示 ----------
	var bottom_margin := MarginContainer.new()
	bottom_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_ui.add_child(bottom_margin)
	bottom_margin.anchor_left = 0.0
	bottom_margin.anchor_right = 1.0
	bottom_margin.anchor_top = 1.0
	bottom_margin.anchor_bottom = 1.0
	bottom_margin.offset_left = 26.0
	bottom_margin.offset_right = -26.0
	bottom_margin.offset_top = -14.0 - 96.0
	bottom_margin.offset_bottom = -14.0

	var bbar := PanelContainer.new()
	bbar.add_theme_stylebox_override("panel", _panel_style(Color("#131c2e"), 0.94, 20, Color("#2a3a58"), 1, 16, 10, 12, Color(0, 0, 0, 0.35)))
	bottom_margin.add_child(bbar)

	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 8)
	bbar.add_child(bv)

	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 8)
	bv.add_child(brow)

	var tools_lbl := _make_label("工具", 15, C_TEXT_DIM)
	brow.add_child(tools_lbl)
	var group := ButtonGroup.new()
	for t in TOOLS:
		var b := _make_tool_button(t)
		b.button_group = group
		b.pressed.connect(_on_tool_pressed.bind(t))
		_tool_buttons[t] = b
		brow.add_child(b)
	_status_label = _make_label("", 14, Color("#ffb27a"))
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.clip_text = true
	brow.add_child(_status_label)

	_tip_label = _make_label("", 13, Color("#7f90b0"))
	_tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_tip_label)


func _make_tool_button(tool: String) -> Button:
	var b := Button.new()
	b.text = String(TOOL_SHORT[tool])
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = String(TOOL_TIPS[tool])
	b.add_theme_font_override("font", _bold_font)
	b.add_theme_font_size_override("font_size", 16)
	var w: float = 50.0
	match tool:
		"floor", "box_goal", "player_goal":
			w = 86.0
		"box", "player", "button", "wire":
			w = 58.0
		"door":
			w = 78.0
		"gate":
			w = 46.0
	b.custom_minimum_size = Vector2(w, 38)
	_apply_toggle_style(b)
	return b


## 工具按钮共用的开关样式。
func _apply_toggle_style(b: Button) -> void:
	var styles := {
		"normal": [Color("#1c2740"), Color("#31415f")],
		"hover": [Color("#283755"), Color("#3a4d72")],
		"pressed": [Color(0.96, 0.73, 0.26, 0.22), C_ACCENT],
		"hover_pressed": [Color(0.96, 0.73, 0.26, 0.30), C_ACCENT],
	}
	var text_col := Color("#dfe7f7")
	for state in styles.keys():
		var pair: Array = styles[state]
		var sb := StyleBoxFlat.new()
		sb.bg_color = pair[0] as Color
		sb.set_corner_radius_all(12)
		sb.set_border_width_all(1)
		sb.border_color = pair[1] as Color
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for cname in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(cname, text_col)


func _panel_style(bg: Color, alpha: float, radius: int, border_color: Color, border_w: int, pad_h: int, pad_v: int, shadow_size: int = 0, shadow_color: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var c := bg
	c.a *= alpha
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border_w)
	sb.border_color = border_color
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	if shadow_size > 0:
		sb.shadow_size = shadow_size
		sb.shadow_color = shadow_color
	return sb


func _make_label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", _bold_font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_button(text: String, primary: bool, min_w: float = 92.0, min_h: float = 44.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.add_theme_font_override("font", _bold_font)
	b.add_theme_font_size_override("font_size", 17)

	var bg := Color("#233049")
	var bg_hover := Color("#2e3f60")
	var bg_press := Color("#1b2740")
	var border := Color("#3a4d72")
	var text_col := Color("#e8eefc")
	if primary:
		bg = C_ACCENT
		bg_hover = Color("#ffcd6c")
		bg_press = Color("#dfa532")
		border = Color("#ffe2a6")
		text_col = Color("#221806")
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg if state == "normal" else (bg_hover if state == "hover" else bg_press)
		sb.set_corner_radius_all(13)
		sb.set_border_width_all(1)
		sb.border_color = border
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		b.add_theme_stylebox_override(state, sb)
	var sb_dis := StyleBoxFlat.new()
	sb_dis.bg_color = Color(0.13, 0.17, 0.25, 0.55)
	sb_dis.set_corner_radius_all(13)
	sb_dis.set_border_width_all(1)
	sb_dis.border_color = Color(0.2, 0.26, 0.37, 0.6)
	sb_dis.content_margin_left = 12
	sb_dis.content_margin_right = 12
	b.add_theme_stylebox_override("disabled", sb_dis)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", text_col)
	b.add_theme_color_override("font_hover_color", text_col)
	b.add_theme_color_override("font_pressed_color", text_col)
	b.add_theme_color_override("font_focus_color", text_col)
	b.add_theme_color_override("font_disabled_color", Color("#5f6e8a"))
	return b


func _set_tool(tool: String) -> void:
	if not TOOL_LABELS.has(tool):
		return
	if tool != "wire":
		_wire_drawing = false
		_wire_erasing = false
		_wire_from = Vector2i(-99, -99)
		_wire_to = Vector2i(-99, -99)
	_tool = tool
	for key in _tool_buttons.keys():
		(_tool_buttons[key] as Button).button_pressed = (key == tool)
	_refresh_ui()
	queue_redraw()


func _on_tool_pressed(tool: String) -> void:
	_set_tool(tool)


## R：切换单向门工具的箭头朝向（朝外 = 鼠标所在格 → 相邻格；朝里 = 相邻格 → 鼠标所在格）。
## 如果当前不是「单向门」工具，顺手切过去，方便直接看到反向后的预览。
func _toggle_door_reverse() -> void:
	_door_rev = not _door_rev
	if _tool != "door":
		_set_tool("door")
	else:
		_refresh_ui()
	_push_toast("单向门箭头：%s" % ("朝里（相邻格 → 鼠标所在格）" if _door_rev else "朝外（鼠标所在格 → 相邻格）"), Color("#8fe0bd"), 1.6)
	queue_redraw()


## 底栏操作提示（随单向门方向开关变化）。
func _tip_text() -> String:
	return "左键绘制（可拖动连画）　·　右键擦除　·　拖四条边 / 四个角的手柄：改盘面大小　·　电线：按住从格点拖到格点（水平 / 竖直 / 45° 自动吸附，接上按钮和门就自动连通，右键擦除）　·　单向门：鼠标在格子里靠哪条边（对角线分四块）就放到哪条边上，按 R 反向（当前：%s）" % ("朝里" if _door_rev else "朝外")


func _on_name_changed(_text: String) -> void:
	_refresh_ui()


func _refresh_ui() -> void:
	if _size_label == null:
		return
	_size_label.text = "%d × %d" % [_cols, _rows]
	if _tip_label != null:
		_tip_label.text = _tip_text()
	var rows: Array = _to_rows()
	var v: Dictionary = CustomLevelsScript.validate(rows, _to_doors(), _to_wires(), _to_buttons(), _to_gates())
	var ok: bool = bool(v["ok"])
	if ok:
		_status_label.text = "关卡完整，可以试玩 / 保存"
		_status_label.add_theme_color_override("font_color", Color("#8fe0bd"))
	else:
		var parts: Array[String] = []
		for e in (v["errors"] as Array):
			parts.append(String(e))
		_status_label.text = "还缺：" + "；".join(parts)
		_status_label.add_theme_color_override("font_color", Color("#ffb27a"))
	_status_label.tooltip_text = _status_label.text
	var name_ok: bool = _name_edit != null and _name_edit.text.strip_edges() != ""
	if _btn_play != null:
		_btn_play.disabled = not ok
	if _btn_save != null:
		_btn_save.disabled = (not ok) or (not name_ok)
	if _btn_copy != null:
		_btn_copy.disabled = not ok


func _refresh_saved_option() -> void:
	_saved_list = CustomLevelsScript.load_all(_levels_path)
	_saved_option.clear()
	_saved_option.add_item("已存关卡…（%d）" % _saved_list.size())
	for it in _saved_list:
		var rows: Array = it["rows"]
		var w: int = String(rows[0]).length() if rows.size() > 0 else 0
		_saved_option.add_item("%s（%d×%d）" % [String(it["name"]), w, rows.size()])
	_saved_option.select(0)


func _on_saved_selected(idx: int) -> void:
	if idx <= 0 or idx > _saved_list.size():
		return
	var item: Dictionary = _saved_list[idx - 1]
	_from_level(item["rows"], item.get("doors", []), item.get("wires", []), item.get("buttons", []), item.get("gates", []))
	_name_edit.text = String(item["name"])
	_recalc_layout()
	_refresh_ui()
	_push_toast("已载入「%s」" % String(item["name"]), Color("#8fe0bd"))


func _push_toast(text: String, col: Color, dur: float = 2.2) -> void:
	_toast_text = text
	_toast_col = col
	_toast_t = dur
	_toast_dur = dur


# =====================================================================
#  按钮动作
# =====================================================================

func _on_playtest() -> void:
	var rows: Array = _to_rows()
	var doors: Array = _to_doors()
	var wires: Array = _to_wires()
	var buttons: Array = _to_buttons()
	var gates: Array = _to_gates()
	var v: Dictionary = CustomLevelsScript.validate(rows, doors, wires, buttons, gates)
	if not bool(v["ok"]):
		_push_toast("关卡还不完整，先补全再试玩", Color("#ffcf80"))
		return
	var nm: String = _name_edit.text.strip_edges()
	if nm == "":
		nm = "未命名关卡"
	EditorStateScript.set_playtest(rows, nm, doors, wires, buttons, gates)
	_goto_main()


func _on_save() -> void:
	var rows: Array = _to_rows()
	var doors: Array = _to_doors()
	var wires: Array = _to_wires()
	var buttons: Array = _to_buttons()
	var gates: Array = _to_gates()
	var v: Dictionary = CustomLevelsScript.validate(rows, doors, wires, buttons, gates)
	if not bool(v["ok"]):
		_push_toast("关卡还不完整，不能保存", Color("#ffcf80"))
		return
	var nm: String = _name_edit.text.strip_edges()
	if nm == "":
		_push_toast("先给关卡起个名称（顶栏「名称」）", Color("#ffcf80"))
		_name_edit.grab_focus()
		return
	var res: Dictionary = CustomLevelsScript.upsert(nm, rows, doors, _levels_path, wires, buttons, gates)
	if bool(res["ok"]):
		_refresh_saved_option()
		_refresh_ui()
		if bool(res["replaced"]):
			_push_toast("已更新「%s」（自定义关卡共 %d 个，选关面板可玩）" % [nm, int(res["count"])], Color("#8fe0bd"))
		else:
			_push_toast("已保存「%s」到自定义关卡（共 %d 个，选关面板可玩）" % [nm, int(res["count"])], Color("#8fe0bd"))
	else:
		_push_toast("保存失败，请检查存档目录", Color("#ff9a9a"))


func _on_copy_text() -> void:
	var rows: Array = _to_rows()
	var doors: Array = _to_doors()
	var text: String = CustomLevelsScript.rows_to_text(rows, doors, _to_wires(), _to_buttons(), _to_gates())
	DisplayServer.clipboard_set(text)
	_push_toast("已复制关卡文本（%d × %d）到剪贴板" % [_cols, _rows], Color("#8fe0bd"))


func _on_back() -> void:
	EditorStateScript.clear_playtest()
	_goto_main()


func _goto_main() -> void:
	# 自动化测试里主场景不是 current_scene（为 null），此时不真的切换场景。
	# 用 call_deferred 推迟切换，避免在按钮信号回调里同步 change_scene 释放当前场景导致问题。
	if get_tree().current_scene != null:
		get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")


# =====================================================================
#  绘制
# =====================================================================

func _sb(bg: Color, radius: int, border_w: int = 0, border_col: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var key := "%s|%d|%d|%s" % [bg.to_html(true), radius, border_w, border_col.to_html(true)]
	if _sb_cache.has(key):
		return _sb_cache[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 8
	sb.anti_aliasing = true
	if border_w > 0:
		sb.set_border_width_all(border_w)
		sb.border_color = border_col
	_sb_cache[key] = sb
	return sb


func _draw() -> void:
	var vs: Vector2 = get_viewport_rect().size
	_draw_background(vs)
	_draw_board()
	_draw_handles()
	_draw_hover()
	_draw_toast()


func _draw_background(vs: Vector2) -> void:
	var pts := PackedVector2Array([
		Vector2.ZERO, Vector2(vs.x, 0.0), vs, Vector2(0.0, vs.y),
	])
	var cols := PackedColorArray([
		Color("#111a2c"), Color("#17233b"), Color("#0c1220"), Color("#0e1626"),
	])
	draw_polygon(pts, cols)
	var m: float = minf(vs.x, vs.y)
	draw_circle(Vector2(vs.x * 0.08, vs.y * 0.20), m * 0.44, Color(0.23, 0.40, 0.85, 0.055))
	draw_circle(Vector2(vs.x * 0.93, vs.y * 0.90), m * 0.48, Color(0.95, 0.66, 0.25, 0.045))


func _draw_board() -> void:
	var grid := Rect2(_origin, Vector2(_cols, _rows) * _ts)
	var pad: float = _ts * 0.40
	var panel := grid.grow(pad)
	draw_style_box(_sb(Color(0.0, 0.0, 0.0, 0.32), 26), Rect2(panel.position + Vector2(0.0, 10.0), panel.size + Vector2(0.0, 6.0)))
	draw_style_box(_sb(Color("#121a2b"), 24, 2, Color("#2c3c59")), panel)

	# 绘制层级（从低到高）：地板 → 网格线 → 电线 → 各种终点 → 按钮 → 墙 → 门 → 单向门 → 箱子 / 玩家。
	# 电线只比地板高一点：所有终点、按钮、墙、门都盖在电线上面。
	# 地板（严格直角方块）
	for r in _rows:
		for c in _cols:
			if int(_cells[r][c]) == KIND_WALL:
				continue
			var rect := Rect2(_origin + Vector2(c, r) * _ts, Vector2(_ts, _ts))
			var floor_col: Color = C_FLOOR_A if ((c + r) % 2 == 0) else C_FLOOR_B
			draw_rect(rect, floor_col)

	# 网格线：严格直角
	var grid_col := Color(C_FLOOR_EDGE)
	var grid_lw := maxf(1.0, _ts * 0.02)
	for r in _rows:
		for c in _cols:
			if int(_cells[r][c]) == KIND_WALL:
				continue
			var x0: float = _origin.x + c * _ts
			var y0: float = _origin.y + r * _ts
			if c + 1 < _cols and int(_cells[r][c + 1]) != KIND_WALL:
				draw_line(Vector2(x0 + _ts, y0), Vector2(x0 + _ts, y0 + _ts), grid_col, grid_lw)
			if r + 1 < _rows and int(_cells[r + 1][c]) != KIND_WALL:
				draw_line(Vector2(x0, y0 + _ts), Vector2(x0 + _ts, y0 + _ts), grid_col, grid_lw)

	# 各种终点标记
	for r in _rows:
		for c in _cols:
			if int(_cells[r][c]) == KIND_WALL:
				continue
			var mark: int = int(_marks[r][c])
			if mark != MARK_BOX_GOAL and mark != MARK_PLAYER_GOAL:
				continue
			var mrect := Rect2(_origin + Vector2(c, r) * _ts, Vector2(_ts, _ts))
			if mark == MARK_BOX_GOAL:
				_draw_box_goal_marker(mrect.get_center(), 1.0, float(c + r) * 0.6)
			else:
				_draw_player_goal_marker(mrect.get_center(), 1.0, float(c + r) * 0.6)

	# 按钮：空地格上的浅绿色踏板（在电线与终点之上）
	for c: Vector2i in _buttons.keys():
		_draw_button_cell(c, 1.0)

	# 墙
	for r in _rows:
		for c in _cols:
			if int(_cells[r][c]) == KIND_WALL:
				_draw_wall_cell(Rect2(_origin + Vector2(c, r) * _ts, Vector2(_ts, _ts)), Vector2i(c, r), _is_border(Vector2i(c, r)), 1.0)

	# 门（占一格；编辑器里统一画成关着的样子：深一档的绿色 + 2.5D 凸边 + 中间菱形）
	for c: Vector2i in _gates.keys():
		_draw_gate_cell(c, 1.0)

	# 单向门：贴在格子边界上，不占格子
	_draw_doors()

	# 电线：灰色 = 还没把按钮和门连起来；金色 = 所在连通分量两端已接上按钮和门（画完自动连接）
	# 电线在门之上：门关着时也盖在门面上
	_draw_wires_editor()

	# 箱子与玩家
	for r in _rows:
		for c in _cols:
			var kind: int = int(_cells[r][c])
			if kind != KIND_BOX and kind != KIND_PLAYER:
				continue
			var center: Vector2 = _origin + (Vector2(c, r) + Vector2(0.5, 0.5)) * _ts
			if kind == KIND_BOX:
				_draw_box(center, int(_marks[r][c]) == MARK_BOX_GOAL, 1.0)
			else:
				_draw_player(center, 1.0)

	# 电线工具的拖动预览画在最上面（只是操作提示，不参与层级）
	_draw_wire_preview()


## 箱子终点标记（金色圆环 + 中心点）；fade < 1 用于悬停时的虚化预览。
func _draw_box_goal_marker(pc: Vector2, fade: float, phase: float = 0.0) -> void:
	var pulse: float = 0.5 + 0.5 * sin(_time * 2.6 + phase)
	draw_circle(pc, _ts * 0.26, Color(0.96, 0.73, 0.26, (0.09 + 0.07 * pulse) * fade))
	draw_arc(pc, _ts * 0.17, 0.0, TAU, 36, Color(0.96, 0.73, 0.26, (0.72 + 0.28 * pulse) * fade), _ts * 0.065, true)
	draw_circle(pc, _ts * 0.062, Color(1.0, 0.83, 0.45, 0.95 * fade))


## 玩家终点标记（青色圆环 + 菱形）；fade < 1 用于悬停时的虚化预览。
func _draw_player_goal_marker(pc: Vector2, fade: float, phase: float = 0.0) -> void:
	var ppulse: float = 0.5 + 0.5 * sin(_time * 2.6 + phase)
	draw_circle(pc, _ts * 0.31, Color(0.36, 0.80, 1.0, (0.10 + 0.08 * ppulse) * fade))
	draw_arc(pc, _ts * 0.22, 0.0, TAU, 36, Color(0.55, 0.86, 1.0, (0.78 + 0.22 * ppulse) * fade), _ts * 0.07, true)
	var dr: float = _ts * 0.095
	var dia := PackedVector2Array([
		pc + Vector2(0.0, -dr), pc + Vector2(dr, 0.0),
		pc + Vector2(0.0, dr), pc + Vector2(-dr, 0.0),
	])
	draw_colored_polygon(dia, Color(0.80, 0.95, 1.0, 0.95 * fade))


## 一格墙：外圈外墙颜色略暗，表示固定不可编辑；fade < 1 用于悬停时的虚化预览。严格方块 + 瓦片阴影。
func _draw_wall_cell(cell_rect: Rect2, cell: Vector2i, border: bool, fade: float = 1.0) -> void:
	var rect: Rect2 = cell_rect
	var base_col: Color = C_WALL_BASE.darkened(0.24) if border else C_WALL_BASE
	draw_rect(rect, Color(base_col.r, base_col.g, base_col.b, fade))
	# 瓦片阴影：8 邻域判断，挨着空地的边画浅蓝阴影，外凸拐角补块消除缝隙
	var edge_w: float = maxf(1.5, _ts * 0.12)
	var shadow := Color(C_WALL_SHADOW.r, C_WALL_SHADOW.g, C_WALL_SHADOW.b, fade)
	var up := not _is_wall_at(cell + Vector2i(0, -1))
	var down := not _is_wall_at(cell + Vector2i(0, 1))
	var left := not _is_wall_at(cell + Vector2i(-1, 0))
	var right := not _is_wall_at(cell + Vector2i(1, 0))
	var up_left := not _is_wall_at(cell + Vector2i(-1, -1))
	var up_right := not _is_wall_at(cell + Vector2i(1, -1))
	var down_left := not _is_wall_at(cell + Vector2i(-1, 1))
	var down_right := not _is_wall_at(cell + Vector2i(1, 1))
	if up:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, edge_w)), shadow)
	if down:
		draw_rect(Rect2(rect.position + Vector2(0.0, rect.size.y - edge_w), Vector2(rect.size.x, edge_w)), shadow)
	if left:
		draw_rect(Rect2(rect.position, Vector2(edge_w, rect.size.y)), shadow)
	if right:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - edge_w, 0.0), Vector2(edge_w, rect.size.y)), shadow)
	# 外凸拐角：两条相邻边都是墙、但该角对角是空地 → 补一块阴影连起来
	if not up and not left and up_left:
		draw_rect(Rect2(rect.position, Vector2(edge_w, edge_w)), shadow)
	if not up and not right and up_right:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - edge_w, 0.0), Vector2(edge_w, edge_w)), shadow)
	if not down and not left and down_left:
		draw_rect(Rect2(rect.position + Vector2(0.0, rect.size.y - edge_w), Vector2(edge_w, edge_w)), shadow)
	if not down and not right and down_right:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - edge_w, rect.size.y - edge_w), Vector2(edge_w, edge_w)), shadow)


## 判断某格是否为墙（越界视为墙，用于瓦片阴影判断）。
func _is_wall_at(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= _cols or cell.y >= _rows:
		return true
	return int(_cells[cell.y][cell.x]) == KIND_WALL


## 画当前所有单向门（每扇门贴在两个相邻格的公共边上，不占格子）。
func _draw_doors() -> void:
	for key in _doors.keys():
		var ends: Array[Vector2i] = SokobanScript.edge_cells(key)
		if ends.size() < 2:
			continue
		var pa: Vector2 = _origin + (Vector2(ends[0]) + Vector2(0.5, 0.5)) * _ts
		var pb: Vector2 = _origin + (Vector2(ends[1]) + Vector2(0.5, 0.5)) * _ts
		_draw_edge_door((pa + pb) * 0.5, _doors[key] as Vector2i)


## 单向门贴图：贴在格子边界上的一条绿色发光边 + 跨过边界的箭头（箭头指向唯一能通过的方向）。
## mid = 边界中点像素坐标；alpha < 1 时整体半透明，用于鼠标悬停时的虚化预览。
func _draw_edge_door(mid: Vector2, dir: Vector2i, alpha: float = 1.0) -> void:
	var s: float = _ts
	var d := Vector2(float(dir.x), float(dir.y))
	var t := Vector2(-d.y, d.x)      # 沿边界的方向
	var u := Vector2(absf(t.x), absf(t.y))
	var v := Vector2(absf(d.x), absf(d.y))
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
	# 沿边界的柔光
	var glow_sz: Vector2 = u * (s * 0.92) + v * (s * 0.30)
	draw_style_box(_sb(Color(C_DOOR_GLOW.r, C_DOOR_GLOW.g, C_DOOR_GLOW.b, 0.28 * alpha), int(s * 0.22)), Rect2(mid - glow_sz * 0.5, glow_sz))
	# 边界发光条：深色描边 + 亮绿内芯
	var bar_sz: Vector2 = u * (s * 0.74) + v * (s * 0.135)
	draw_style_box(_sb(Color(0.05, 0.24, 0.15, 0.92 * alpha), int(s * 0.14)), Rect2(mid - bar_sz * 0.5, bar_sz))
	var core_sz: Vector2 = u * (s * 0.68) + v * (s * 0.07)
	draw_style_box(_sb(Color(C_DOOR_ARROW.r, C_DOOR_ARROW.g, C_DOOR_ARROW.b, (0.80 + 0.20 * pulse) * alpha), int(s * 0.10)), Rect2(mid - core_sz * 0.5, core_sz))
	# 跨过边界的箭头：尾在来源格一侧，尖端指向能通过的方向
	var col := Color(C_DOOR_ARROW.r, C_DOOR_ARROW.g, C_DOOR_ARROW.b, (0.90 + 0.10 * pulse) * alpha)
	var edge := Color(0.05, 0.25, 0.15, 0.9 * alpha)
	var shaft: Array[Vector2] = [
		mid + d * (-s * 0.34) + t * (-s * 0.105),
		mid + d * (s * 0.02) + t * (-s * 0.105),
		mid + d * (s * 0.02) + t * (s * 0.105),
		mid + d * (-s * 0.34) + t * (s * 0.105),
	]
	var head: Array[Vector2] = [
		mid + d * (s * 0.02) + t * (-s * 0.22),
		mid + d * (s * 0.34),
		mid + d * (s * 0.02) + t * (s * 0.22),
	]
	draw_colored_polygon(PackedVector2Array([shaft[0], shaft[1], shaft[2], shaft[3]]), col)
	draw_colored_polygon(PackedVector2Array([head[0], head[1], head[2]]), col)
	var lw: float = maxf(1.2, s * 0.028)
	draw_polyline(PackedVector2Array([shaft[0], shaft[1], shaft[2], shaft[3], shaft[0]]), edge, lw, true)
	draw_polyline(PackedVector2Array([head[0], head[1], head[2], head[0]]), edge, lw, true)


func _draw_box(center: Vector2, on_goal: bool, fade: float = 1.0) -> void:
	var s: float = _ts
	var body := Rect2(center - Vector2(s * 0.5, s * 0.5), Vector2(s, s))
	var base: Color = C_BOX_OK if on_goal else C_BOX
	var dark: Color = C_BOX_OK_DARK if on_goal else C_BOX_DARK
	if on_goal:
		draw_rect(body.grow(-s * 0.02), Color(0.35, 0.90, 0.65, 0.22 * fade))
	draw_rect(body, Color(base.r, base.g, base.b, base.a * fade))
	draw_rect(body, Color(dark.r, dark.g, dark.b, dark.a * fade), false, maxf(1.5, s * 0.04))
	draw_rect(body.grow(-s * 0.10), Color(1.0, 1.0, 1.0, 0.10 * fade))


func _draw_player(c: Vector2, fade: float = 1.0) -> void:
	var s: float = _ts
	var body := Rect2(c - Vector2(s * 0.5, s * 0.5), Vector2(s, s))
	draw_rect(body, Color(C_PLAYER_RIM.r, C_PLAYER_RIM.g, C_PLAYER_RIM.b, fade))
	draw_rect(body.grow(-s * 0.07), Color(C_PLAYER_BODY.r, C_PLAYER_BODY.g, C_PLAYER_BODY.b, fade))
	draw_rect(body, Color(C_PLAYER_RIM.r, C_PLAYER_RIM.g, C_PLAYER_RIM.b, fade), false, maxf(1.5, s * 0.04))
	var eye_y: float = c.y - s * 0.05
	for sx in [-1.0, 1.0]:
		var ep := Vector2(c.x + sx * s * 0.14, eye_y)
		var pr := s * 0.055
		draw_rect(Rect2(ep + Vector2(0.0, s * 0.025) - Vector2(pr, pr), Vector2(pr * 2.0, pr * 2.0)), Color(C_PLAYER_EYE.r, C_PLAYER_EYE.g, C_PLAYER_EYE.b, fade))


## 按钮踏板（画在空地格上）：浅绿色方框底座 + 内芯；fade < 1 用于悬停虚化预览。
func _draw_button_cell(cell: Vector2i, fade: float = 1.0) -> void:
	var s: float = _ts
	var c: Vector2 = _origin + (Vector2(cell) + Vector2(0.5, 0.5)) * s
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.4 + float(cell.x + cell.y))
	var outer_sz: float = s * 0.60
	var outer := Rect2(c - Vector2(outer_sz, outer_sz) * 0.5, Vector2(outer_sz, outer_sz))
	draw_rect(outer, Color(0.34, 0.62, 0.47, 0.40 * fade))
	draw_rect(outer, Color(C_MECH_GREEN.r, C_MECH_GREEN.g, C_MECH_GREEN.b, (0.62 + 0.22 * pulse) * fade), false, maxf(1.5, s * 0.045))
	var inner_sz: float = s * 0.36
	var inner := Rect2(c - Vector2(inner_sz, inner_sz) * 0.5, Vector2(inner_sz, inner_sz))
	draw_rect(inner, Color(0.55, 0.80, 0.66, 0.42 * fade))


## 门（占一格）：和主场景同一张图（方块 + 内框 + 中间菱形），编辑器里统一按“关着”画——
## 颜色深一档、无凸边；fade < 1 用于悬停虚化预览。
func _draw_gate_cell(cell: Vector2i, fade: float = 1.0) -> void:
	var s: float = _ts
	var rect := Rect2(_origin + Vector2(cell) * s, Vector2(s, s))
	var base: Color = C_GATE_CLOSED
	var light: Color = C_GATE_CLOSED_EDGE
	draw_rect(rect, Color(base.r, base.g, base.b, fade))
	var c: Vector2 = rect.get_center()
	draw_rect(rect.grow(-s * 0.13), Color(light.r, light.g, light.b, 0.50 * fade), false, maxf(1.2, s * 0.028))
	_draw_diamond_cell(c, s * 0.20, Color(0.14, 0.34, 0.26, 0.92 * fade), Color(0.86, 0.98, 0.92, 0.95 * fade), maxf(1.5, s * 0.05))


func _draw_diamond_cell(c: Vector2, r: float, fill: Color, outline: Color, lw: float) -> void:
	var pts := PackedVector2Array([
		c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0),
	])
	if fill.a > 0.0:
		draw_colored_polygon(pts, fill)
	if outline.a > 0.0 and lw > 0.0:
		draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), outline, lw, true)


## 编辑器里哪些电线线段已经“接通”：所在连通分量里同时有按钮格中心与门格中心（金 = 接通，灰 = 还没接通）。
## 电线的连接完全由端点重合自动决定——画完就自动连上，不需要额外的连线操作。
func _wire_lit_set() -> Dictionary:
	var out: Dictionary = {}
	if _wires.is_empty() or _buttons.is_empty() or _gates.is_empty():
		return out
	var adj: Dictionary = {}
	for u in _wires.keys():
		var k: Vector4i = u
		var a := Vector2i(k.x, k.y)
		var b := Vector2i(k.z, k.w)
		if not adj.has(a):
			adj[a] = []
		if not adj.has(b):
			adj[b] = []
		(adj[a] as Array).append(b)
		(adj[b] as Array).append(a)
	var btn_pts: Dictionary = {}
	for bc in _buttons.keys():
		btn_pts[SokobanScript.cell_center_lat(bc)] = true
	var gate_pts: Dictionary = {}
	for gc in _gates.keys():
		gate_pts[SokobanScript.cell_center_lat(gc)] = true
	var seen: Dictionary = {}
	var lit_pts: Dictionary = {}
	for start in adj.keys():
		if seen.has(start):
			continue
		var comp: Array = [start]
		seen[start] = true
		var has_btn := false
		var has_gate := false
		var head := 0
		while head < comp.size():
			var p: Vector2i = comp[head]
			head += 1
			if btn_pts.has(p):
				has_btn = true
			if gate_pts.has(p):
				has_gate = true
			for q in (adj[p] as Array):
				if not seen.has(q):
					seen[q] = true
					comp.append(q)
		if has_btn and has_gate:
			for p in comp:
				lit_pts[p] = true
	for u in _wires.keys():
		var k: Vector4i = u
		if lit_pts.has(Vector2i(k.x, k.y)):
			out[k] = true
	return out


## 编辑器里的电线：每根单位线段一条（灰色 = 还没接通，金色 = 已把按钮和门连起来）。
func _draw_wires_editor() -> void:
	if _wires.is_empty():
		return
	var s: float = _ts
	var lit: Dictionary = _wire_lit_set()
	var lw_out: float = maxf(2.0, s * 0.15)
	var lw_in: float = maxf(1.4, s * 0.085)
	var r_joint: float = lw_in * 0.5
	for u in _wires.keys():
		var k: Vector4i = u
		var a: Vector2 = _lat_to_px(Vector2i(k.x, k.y))
		var b: Vector2 = _lat_to_px(Vector2i(k.z, k.w))
		var col: Color = C_WIRE_ON if lit.has(k) else C_WIRE_OFF
		var dark: Color = C_WIRE_ON_DARK if lit.has(k) else C_WIRE_OFF_DARK
		draw_line(a, b, dark, lw_out, true)
		draw_line(a, b, col, lw_in, true)
		draw_circle(a, r_joint, col)
		draw_circle(b, r_joint, col)


## 电线工具的预览：拖画时画出“起点 → 吸附终点”的预览线段与两端圆圈；没拖时在鼠标最近的格点上画一个吸附标记。
func _draw_wire_preview() -> void:
	if _tool != "wire":
		return
	var s: float = _ts
	if _wire_drawing:
		var a: Vector2 = _lat_to_px(_wire_from)
		var b: Vector2 = _lat_to_px(_wire_to)
		if a != b:
			draw_line(a, b, C_WIRE_OFF_DARK, maxf(2.0, s * 0.15), true)
			draw_line(a, b, Color(1.0, 0.88, 0.50, 0.88), maxf(1.5, s * 0.085), true)
		var ring := Color(1.0, 0.92, 0.6, 0.95)
		var lw: float = maxf(1.5, s * 0.04)
		draw_arc(a, s * 0.11, 0.0, TAU, 16, ring, lw, true)
		draw_arc(b, s * 0.11, 0.0, TAU, 16, ring, lw, true)
		draw_circle(a, s * 0.05, ring)
		draw_circle(b, s * 0.05, ring)
	elif not _painting and not _wire_erasing and _drag_kind == "" and _hover_grip == "" and _pos_in_board(_hover_pos):
		var snap: Vector2i = _lat_at(_hover_pos)
		var c: Vector2 = _lat_to_px(snap)
		var pulse: float = 0.5 + 0.5 * sin(_time * 5.0)
		draw_arc(c, s * (0.10 + 0.03 * pulse), 0.0, TAU, 16, Color(1.0, 0.92, 0.6, 0.75), maxf(1.5, s * 0.035), true)
		draw_circle(c, s * 0.04, Color(1.0, 0.92, 0.6, 0.9))


## 某个方向的手柄当前是否高亮（悬停或正在拖动；拖角时相邻两条边一起亮）。
func _grip_side_active(side: String) -> bool:
	var k: String = _drag_kind if _drag_kind != "" else _hover_grip
	if k == "":
		return false
	match side:
		"left":
			return k in ["left", "tl", "bl"]
		"right":
			return k in ["right", "tr", "br"]
		"top":
			return k in ["top", "tl", "tr"]
		"bottom":
			return k in ["bottom", "bl", "br"]
	return false


## 四条边 + 四个角的拖动边框手柄（拖哪条边就固定对边；拖角同时改宽高）。
func _draw_handles() -> void:
	var active: String = _drag_kind if _drag_kind != "" else _hover_grip
	var dot_col_idle := Color(0.47, 0.83, 1.0, 0.55)
	var dot_col_hot := Color(0.82, 0.95, 1.0, 0.95)
	# 四条边：竖边手柄画竖排三点，横边手柄画横排三点
	for side in ["left", "right", "top", "bottom"]:
		var on: bool = _grip_side_active(side)
		var r: Rect2 = _edge_rect(side)
		draw_style_box(_sb(Color(0.47, 0.83, 1.0, 0.30 if on else 0.13), int(GRIP_W * 0.5), 1, Color(0.47, 0.83, 1.0, 0.85 if on else 0.32)), r)
		for i in 3:
			var t: float = 0.5 + (float(i) - 1.0) * 0.05
			var p: Vector2
			if side == "left" or side == "right":
				p = Vector2(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * t)
			else:
				p = Vector2(r.position.x + r.size.x * t, r.position.y + r.size.y * 0.5)
			draw_circle(p, maxf(1.6, GRIP_W * 0.11), dot_col_hot if on else dot_col_idle)
	# 四个角：斜纹小方块（tl / br 为 \ 向，tr / bl 为 / 向），同时改宽高
	for corner in ["tl", "tr", "bl", "br"]:
		var on: bool = active == corner
		var cr: Rect2 = _corner_rect(corner)
		draw_style_box(_sb(Color(0.96, 0.73, 0.26, 0.45 if on else 0.22), 8, 1, Color(1.0, 0.85, 0.55, 0.95 if on else 0.5)), cr)
		var cc: Vector2 = cr.get_center()
		for i in 2:
			var off: float = 2.5 + float(i) * 4.5
			var col := Color(1.0, 0.90, 0.65, 0.9 if on else 0.55)
			if corner == "tl" or corner == "br":
				draw_line(cc + Vector2(-off, -off), cc + Vector2(off, off), col, 1.8, true)
			else:
				draw_line(cc + Vector2(-off, off), cc + Vector2(off, -off), col, 1.8, true)


## 鼠标悬停：先画格子高亮框，再用半透明“虚化”的样子预览当前工具要放置的东西，告诉玩家选了什么。
## - 单向门：按鼠标落在格子的哪个三角形，在对应的那条边上预览一扇门（绿色箭头朝外，按 R 反向就是朝里）；
## - 墙 / 箱子 / 箱子终点 / 玩家 / 玩家终点：在悬停格上预览虚化的物品；外圈（固定墙）只画红色提示框。
func _draw_hover() -> void:
	if _drag_kind != "" or _painting or _wire_drawing or _wire_erasing or _hover_grip != "":
		return
	var cell: Vector2i = _hover_cell
	if not _in_grid(cell):
		return
	var rect := Rect2(_origin + Vector2(cell) * _ts, Vector2(_ts, _ts))
	# 外圈（固定墙）以及按层级放不下的格子：高亮框显示为红色
	var border_cell: bool = _is_border(cell)
	var blocked_cell: bool = border_cell
	if not blocked_cell and _tool != "door" and _tool != "wire" and _tool != "floor":
		blocked_cell = not _can_place(cell, _tool)
	var col := Color(1.0, 0.62, 0.55, 0.75) if blocked_cell else Color(0.55, 0.88, 1.0, 0.72)
	draw_style_box(_sb(Color(col.r, col.g, col.b, 0.08), int(_ts * 0.16), 2, col), rect.grow(-2.0))
	if _tool == "door":
		var out_dir: Vector2i = _triangle_dir(cell, _hover_pos)
		if _door_edge_valid(cell, out_dir):
			var want: Vector2i = -out_dir if _door_rev else out_dir
			_draw_edge_door(_edge_mid_px(cell, out_dir), want, 0.55)
		return
	if _tool == "wire":
		# 吸附标记由 _draw_wire_preview 画，这里只保留格子高亮框
		return
	if blocked_cell:
		return
	var center: Vector2 = rect.get_center()
	match _tool:
		"wall":
			_draw_wall_cell(rect, cell, false, 0.5)
		"box":
			_draw_box(center, false, 0.55)
		"box_goal":
			_draw_box_goal_marker(center, 0.68)
		"player":
			_draw_player(center, 0.55)
		"player_goal":
			_draw_player_goal_marker(center, 0.68)
		"button":
			_draw_button_cell(cell, 0.55)
		"gate":
			_draw_gate_cell(cell, 0.55)


func _draw_toast() -> void:
	if _toast_t <= 0.0 or _toast_text == "":
		return
	var vs: Vector2 = get_viewport_rect().size
	var fade: float = clampf(_toast_t / 0.35, 0.0, 1.0)
	var tw: Vector2 = _bold_font.get_string_size(_toast_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	var w: float = minf(tw.x + 48.0, vs.x - 60.0)
	var rect := Rect2(roundf((vs.x - w) * 0.5), TOP_H + 6.0, w, 38.0)
	draw_style_box(_sb(Color(0.05, 0.08, 0.14, 0.94 * fade), 19, 1, Color(_toast_col.r, _toast_col.g, _toast_col.b, 0.65 * fade)), rect)
	draw_string(_bold_font, Vector2(rect.position.x + 24.0, rect.position.y + 25.0), _toast_text, HORIZONTAL_ALIGNMENT_LEFT, w - 48.0, 16, Color(_toast_col.r, _toast_col.g, _toast_col.b, fade))
