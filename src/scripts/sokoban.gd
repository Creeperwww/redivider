class_name Sokoban
extends RefCounted
## 推箱子核心规则：纯数据逻辑，不依赖任何节点，方便单独测试。

const UP := Vector2i(0, -1)
const DOWN := Vector2i(0, 1)
const LEFT := Vector2i(-1, 0)
const RIGHT := Vector2i(1, 0)

var width: int = 0
var height: int = 0
var walls: Dictionary = {}       # Vector2i -> true
var goals: Dictionary = {}       # Vector2i -> true（箱子终点）
var player_goals: Dictionary = {} # Vector2i -> true（玩家终点）
## 单向门：放在两个相邻格的公共边上，不占格子。键表示这条边：
##   Vector3i(x, y, 0)：左右相邻两格 (x,y) 与 (x+1,y) 之间的竖直边；
##   Vector3i(x, y, 1)：上下相邻两格 (x,y) 与 (x,y+1) 之间的水平边。
## 值 = 允许通过的方向（Sokoban.UP / DOWN / LEFT / RIGHT，即从边的一侧走向另一侧的移动方向）；
## 只有顺着这个方向跨过这条边才通行，反向相当于墙。
const EDGE_VERT := 0   # 竖直边：跨过它是在左右移动
const EDGE_HORIZ := 1  # 水平边：跨过它是在上下移动
## 序列化格式：[x, y, axis, dir_x, dir_y]。
const DOOR_KEYS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
var doors: Dictionary = {}
var boxes: Array[Vector2i] = []
var player: Vector2i = Vector2i.ZERO
var moves: int = 0
var pushes: int = 0
var won: bool = false

var _history: Array[Dictionary] = []
var _start_boxes: Array[Vector2i] = []
var _start_player: Vector2i = Vector2i.ZERO
var _started: bool = false


## 载入关卡。rows 只描述格子内容；单向门放在格子边上，单独通过 p_doors 传入
## （每项 [x, y, axis, dir_x, dir_y]）。无效 / 越界 / 贴在墙上的门会被忽略。
func load_level(rows: Array, p_doors: Array = []) -> void:
	walls.clear()
	goals.clear()
	player_goals.clear()
	doors.clear()
	boxes.clear()
	_history.clear()
	width = 0
	height = rows.size()
	for row in rows:
		width = maxi(width, String(row).length())
	for r in height:
		var line := String(rows[r])
		for c in width:
			var ch := line[c] if c < line.length() else " "
			var pos := Vector2i(c, r)
			match ch:
				"#":
					walls[pos] = true
				".":
					goals[pos] = true
				"$":
					boxes.append(pos)
				"*":
					boxes.append(pos)
					goals[pos] = true
				"@":
					_start_player = pos
				"+":
					_start_player = pos
					goals[pos] = true
				"E":
					player_goals[pos] = true
	for entry in p_doors:
		var info: Dictionary = parse_door_entry(entry)
		if info.is_empty():
			continue
		var key: Vector3i = info["key"]
		var dir: Vector2i = info["dir"]
		var ends: Array[Vector2i] = edge_cells(key)
		if ends.is_empty():
			continue
		var a: Vector2i = ends[0]
		var b: Vector2i = ends[1]
		if a.x < 0 or a.y < 0 or b.x < 0 or b.y < 0 or a.x >= width or a.y >= height or b.x >= width or b.y >= height:
			continue
		if walls.has(a) or walls.has(b):
			continue
		doors[key] = dir
	_start_boxes = boxes.duplicate()
	_started = true
	reset()


func reset() -> void:
	boxes = _start_boxes.duplicate()
	player = _start_player
	moves = 0
	pushes = 0
	won = false
	_history.clear()


func is_wall(pos: Vector2i) -> bool:
	if pos.x < 0 or pos.y < 0 or pos.x >= width or pos.y >= height:
		return true
	return walls.has(pos)


## 两个相邻格之间的边键；不相邻返回 Vector3i(-999, -999, -1)。
static func edge_key(a: Vector2i, b: Vector2i) -> Vector3i:
	if a.x == b.x:
		if absi(a.y - b.y) != 1:
			return Vector3i(-999, -999, -1)
		return Vector3i(a.x, mini(a.y, b.y), EDGE_HORIZ)
	if a.y == b.y and absi(a.x - b.x) == 1:
		return Vector3i(mini(a.x, b.x), a.y, EDGE_VERT)
	return Vector3i(-999, -999, -1)


## 边键两侧的两个格子 [靠左 / 靠上的格, 靠右 / 靠下的格]；非法边返回空数组。
static func edge_cells(key: Vector3i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if int(key.z) == EDGE_VERT:
		out.append(Vector2i(key.x, key.y))
		out.append(Vector2i(key.x + 1, key.y))
	elif int(key.z) == EDGE_HORIZ:
		out.append(Vector2i(key.x, key.y))
		out.append(Vector2i(key.x, key.y + 1))
	return out


## 边键与方向是否自洽：竖边只能配左右方向，横边只能配上下方向。
static func valid_door_dir(axis: int, dir: Vector2i) -> bool:
	if axis == EDGE_VERT:
		return dir.y == 0 and (dir.x == 1 or dir.x == -1)
	if axis == EDGE_HORIZ:
		return dir.x == 0 and (dir.y == 1 or dir.y == -1)
	return false


## 解析序列化门项 [x, y, axis, dir_x, dir_y] → { "key": Vector3i, "dir": Vector2i }；非法返回 {}。
static func parse_door_entry(entry: Variant) -> Dictionary:
	if typeof(entry) != TYPE_ARRAY or (entry as Array).size() != 5:
		return {}
	var a: Array = entry
	var x: int = int(a[0])
	var y: int = int(a[1])
	var axis: int = int(a[2])
	var dir := Vector2i(int(a[3]), int(a[4]))
	if not valid_door_dir(axis, dir):
		return {}
	return {"key": Vector3i(x, y, axis), "dir": dir}


## 把边键 + 方向编码为可存档的数组 [x, y, axis, dir_x, dir_y]。
static func door_entry(key: Vector3i, dir: Vector2i) -> Array:
	return [int(key.x), int(key.y), int(key.z), dir.x, dir.y]


## 该边上是否放着单向门。
func is_door_edge(key: Vector3i) -> bool:
	return doors.has(key)


## 该边上的单向门允许通过的方向；不是门返回 Vector2i.ZERO。
func door_dir_on_edge(key: Vector3i) -> Vector2i:
	return doors.get(key, Vector2i.ZERO)


## 两个相邻格之间的门允许方向；不是门返回 Vector2i.ZERO。
func door_dir_between(a: Vector2i, b: Vector2i) -> Vector2i:
	return door_dir_on_edge(edge_key(a, b))


## 从 from_cell 朝 dir 跨过相邻边时，是否被单向门挡住：只有顺着门的允许方向通过才不挡。
func door_blocks(from_cell: Vector2i, dir: Vector2i) -> bool:
	var key: Vector3i = edge_key(from_cell, from_cell + dir)
	if not doors.has(key):
		return false
	return doors[key] != dir


## 当前全部单向门的序列化列表（按格子顺序稳定输出）。
func door_list() -> Array:
	var out: Array = []
	for r in height:
		for c in width:
			for axis in [EDGE_VERT, EDGE_HORIZ]:
				var key := Vector3i(c, r, axis)
				if doors.has(key):
					out.append(door_entry(key, doors[key]))
	return out


func is_goal(pos: Vector2i) -> bool:
	return goals.has(pos)


## 是否是玩家终点（必须由玩家操控的这个角色亲自站上去才算通关）。
func is_player_goal(pos: Vector2i) -> bool:
	return player_goals.has(pos)


func player_goal_count() -> int:
	return player_goals.size()


func box_index_at(pos: Vector2i) -> int:
	for i in boxes.size():
		if boxes[i] == pos:
			return i
	return -1


## 玩家当前是否正站在一只箱子上（回溯到“箱子压在脚下”的那一步后会出现这种叠放状态）。
func is_player_on_box() -> bool:
	return box_index_at(player) != -1


func box_count() -> int:
	return boxes.size()


func goal_count() -> int:
	return goals.size()


## 是否因“箱子数 < 终点数”而失败（箱子被顶掉 / 消失后，无法再满足“每个终点都有一只箱子”）。
## 新规则：箱子数必须 ≥ 终点数，否则本关判定失败。
func is_box_deficit() -> bool:
	return boxes.size() < goals.size()


func can_undo() -> bool:
	return not _history.is_empty()


## 尝试让玩家朝 dir 走一步。
## blocked：额外不可进入的格子（残影所在格），与墙/箱子同等阻挡。
## 返回字典：moved（是否走成）、pushed（是否推了箱）、box_from / box_to、player_from、won。
func try_move(dir: Vector2i, blocked: Dictionary = {}) -> Dictionary:
	var result := {
		"moved": false,
		"pushed": false,
		"box_from": Vector2i.ZERO,
		"box_to": Vector2i.ZERO,
		"player_from": player,
		"won": won,
	}
	if not _started or won:
		return result
	var target := player + dir
	if is_wall(target) or blocked.has(target):
		return result
	# 单向门贴在边界上：从 player 跨到 target 的那条边如果只允许反方向通过，对玩家来说就像墙一样过不去。
	if door_blocks(player, dir):
		return result
	var bi := box_index_at(target)
	if bi != -1:
		# 目标格有箱子：照常推它（玩家站在箱子上时也一样，脚下那只箱子不动，等于是从它上面下来再推前面的箱子）
		var beyond := target + dir
		if is_wall(beyond) or blocked.has(beyond) or box_index_at(beyond) != -1:
			return result
		# 推箱子：箱子要从 target 跨过 target→beyond 的这条边，逆着门的方向同样推不动。
		if door_blocks(target, dir):
			return result
		_history.append(_snapshot())
		boxes[bi] = beyond
		pushes += 1
		result["pushed"] = true
		result["box_from"] = target
		result["box_to"] = beyond
	else:
		# 普通走一步：目标格是空地（脚下若踩着箱子也不带走它——人从箱子上下来，箱子留在原地）。
		_history.append(_snapshot())
	player = target
	moves += 1
	won = _check_won()
	result["moved"] = true
	result["won"] = won
	return result


## 清空撤销栈（时间副本推动 / 炸掉箱子后，之前玩家步数的撤销快照已过期）。
func clear_history() -> void:
	_history.clear()


## 副本的强制移动：一个占位者从 origin 朝 dir 挤进 origin+dir。
## 历史不可违逆，所以不判断“能不能走”，只处理前方的一串占位者（当前玩家 / 箱子；玩家站在箱子上时这一格算一个叠放的占位者，两者一起被推走）：
##   - 串尾是空格：整串前移一格（可连续推两个或更多箱子，也能推动当前的玩家）；
##   - 串尾是墙（或逆着箭头方向的单向门边）：最靠挡板的若是箱子 → 该箱子爆炸消失，其余占位者前移一格顶进空位；
##               最靠挡板的若是当前玩家（哪怕正站在箱子上） → 玩家被挤爆，返回 crush = true（由主场景重来本关）。
## 返回：ok（这一步是否正常执行）、crush（玩家被挤爆）、blocked（起点前方直接是墙，理论上不会发生）、
##       exploded（炸掉的箱子格）、pushed_player、pushed_boxes、from、to、
##       moved（被推占位者的明细：{kind: "player"/"box", from, to}，按从远到近的顺序，仅供表现层做滑动动画）。
## 不改变副本自身记录；调用方在 ok 且非 crush 时更新副本位置。
func push_chain(origin: Vector2i, dir: Vector2i) -> Dictionary:
	var exploded: Array[Vector2i] = []
	var moved: Array[Dictionary] = []
	var res := {
		"ok": false,
		"crush": false,
		"blocked": false,
		"exploded": exploded,
		"pushed_player": false,
		"pushed_boxes": 0,
		"moved": moved,
		"from": origin,
		"to": origin + dir,
	}
	if dir == Vector2i.ZERO:
		res["blocked"] = true
		return res
	var front: Vector2i = origin + dir
	# 起点前方是墙，或 origin → front 这条边上有扇只许反方向通过的单向门：副本自己过不去，整步作废。
	if is_wall(front) or door_blocks(origin, dir):
		res["blocked"] = true
		return res
	# 沿 dir 收集连续的占位者（玩家或箱子；玩家站在箱子上的格子算一格，箱子和人一起被推），
	# 直到前方是空格，或者被墙 / 逆向单向门边挡住。
	# 单向门贴在边界上：逆着箭头时对强制推动来说等于一堵墙，挡在最前面的占位者会被顶爆。
	var chain: Array[Vector2i] = []
	var c: Vector2i = front
	var end_wall := false
	while true:
		if c != player and box_index_at(c) == -1:
			break
		chain.append(c)
		var nx: Vector2i = c + dir
		if is_wall(nx) or door_blocks(c, dir):
			end_wall = true
			break
		c = nx
	if end_wall:
		var tip: Vector2i = chain[chain.size() - 1]
		if tip == player:
			# 人（或站在箱子上的玩家）被挤在墙 / 逆向门上：挤爆重来（箱子上的箱子也救不了）
			res["crush"] = true
			return res
		# 最靠墙的是箱子：炸掉它，剩下的占位者往空出来的方向前移一格
		boxes.remove_at(box_index_at(tip))
		chain.pop_back()
		exploded.append(tip)
	# 从最靠前（离 pusher 最远）的占位者开始前移，避免互相覆盖；叠放格里的箱子和人一起移动
	var pushed_boxes := 0
	var pushed_player := false
	for k in range(chain.size() - 1, -1, -1):
		var cell: Vector2i = chain[k]
		var bi := box_index_at(cell)
		if bi != -1:
			moved.append({"kind": "box", "from": cell, "to": cell + dir})
			boxes[bi] = cell + dir
			pushed_boxes += 1
		if cell == player:
			moved.append({"kind": "player", "from": cell, "to": cell + dir})
			player += dir
			pushed_player = true
	won = _check_won()
	res["ok"] = true
	res["pushed_player"] = pushed_player
	res["pushed_boxes"] = pushed_boxes
	return res


## 撤销上一步；没有可撤销的步骤时返回 false。
func undo() -> bool:
	if _history.is_empty():
		return false
	var snap: Dictionary = _history.pop_back()
	_restore(snap)
	return true


func _snapshot() -> Dictionary:
	return {
		"boxes": boxes.duplicate(),
		"player": player,
		"moves": moves,
		"pushes": pushes,
	}


func _restore(snap: Dictionary) -> void:
	boxes.assign(snap["boxes"])
	player = snap["player"]
	moves = snap["moves"]
	pushes = snap["pushes"]
	won = _check_won()


## 通关条件（新规则：允许箱子多于终点，为“箱子多余终点”的关卡留空间）：
##   1. 箱子数 ≥ 终点数（箱子不够 → 失败）；
##   2. 每一个终点都至少有一只箱子压着（终点全被踩住）；
##   3. 玩家操控的角色站在玩家终点上。
## 三者同时满足才算通关。箱子多于终点时，多余的箱子可以停在非终点格上。
func _check_won() -> bool:
	if boxes.size() < goals.size():
		return false
	if player_goals.is_empty() or not player_goals.has(player):
		return false
	for g in goals.keys():
		if not boxes.has(g):
			return false
	return true


## 直接把棋盘设置为某个状态（时间跳转预览 / 确认“移动到这里”时使用）。
## 之前走过的撤销记录会被清空：新时间线分支从这一时刻重新开始。
func set_state(p_player: Vector2i, p_boxes: Array, p_moves: int, p_pushes: int) -> void:
	if not _started:
		return
	boxes.clear()
	boxes.assign(p_boxes)
	player = p_player
	moves = p_moves
	pushes = p_pushes
	won = _check_won()
	_history.clear()


## 完整存档（含撤销栈），时间模式里“人先过去看看”时用：离开且未确认时原样还原。
func save_full_state() -> Dictionary:
	return {
		"player": player,
		"boxes": boxes.duplicate(),
		"moves": moves,
		"pushes": pushes,
		"won": won,
		"history": _history.duplicate(true),
	}


func load_full_state(snap: Dictionary) -> void:
	if not _started or snap.is_empty():
		return
	boxes.clear()
	boxes.assign(snap["boxes"])
	player = snap["player"]
	moves = int(snap["moves"])
	pushes = int(snap["pushes"])
	won = bool(snap["won"])
	_history.clear()
	_history.assign(snap["history"])
