class_name CustomLevels
extends RefCounted
## 自定义关卡工具：结构校验、地图文本导出、存档读写（user://custom_levels.json）。
## 编辑器与主场景共用；校验只查“结构是否合法可玩”，不检查关卡是否有解。
##
## 一个关卡 = 格子行 rows + 单向门列表 doors：
##   rows  每格一个字符：# 墙、空格 地板、. 箱子终点、$ 箱子、* 箱子在箱子终点、@ 玩家、+ 玩家在箱子终点、E 玩家终点；
##   doors 每项 [x, y, axis, dir_x, dir_y]（见 Sokoban.edge_key / door_entry）。单向门贴在两个相邻格子的公共边上，
##         不占格子：axis = 0 是 (x,y) 与 (x+1,y) 之间的竖边，axis = 1 是 (x,y) 与 (x,y+1) 之间的横边；
##         (dir_x, dir_y) 是唯一允许跨过这条边的移动方向，反向相当于墙。

const SAVE_PATH := "user://custom_levels.json"
const MIN_SIDE := 4
## “复制文本”里格子行与单向门列表之间的分隔行；门按“尾格列,行,箭头”每行一扇。
const DOOR_SECTION := "--- 单向门（尾格列,行,箭头↑↓←→）---"
## 旧版单向门字符（以前占一格）→ 允许通过的方向；只用于迁移旧存档。
const LEGACY_DOOR_CHARS := {
	"^": Vector2i(0, -1),
	"v": Vector2i(0, 1),
	"V": Vector2i(0, 1),
	"<": Vector2i(-1, 0),
	">": Vector2i(1, 0),
}


static func _door_dir_char(dir: Vector2i) -> String:
	if dir == Vector2i(0, -1):
		return "^"
	if dir == Vector2i(0, 1):
		return "v"
	if dir == Vector2i(-1, 0):
		return "<"
	return ">"


static func _char_at(rows: Array, pos: Vector2i) -> String:
	if pos.y < 0 or pos.y >= rows.size() or pos.x < 0:
		return " "
	var line := String(rows[pos.y])
	return line[pos.x] if pos.x < line.length() else " "


## 把单向门条目规范成 [x, y, axis, dir_x, dir_y]；非法返回 []。
static func normalize_doors(doors: Array) -> Array:
	var out: Array = []
	for entry in doors:
		var info: Dictionary = Sokoban.parse_door_entry(entry)
		if info.is_empty():
			continue
		out.append(Sokoban.door_entry(info["key"], info["dir"]))
	return out


## 校验关卡结构。返回：
## { "ok": bool, "errors": Array[String], "boxes": int, "goals": int, "player": int, "player_goals": int, "doors": int }
static func validate(rows: Array, doors: Array = []) -> Dictionary:
	var errors: Array[String] = []
	var boxes := 0
	var goals := 0
	var player := 0
	var player_goals := 0
	var door_count := 0
	if rows.is_empty():
		errors.append("盘面为空")
		return {"ok": false, "errors": errors, "boxes": 0, "goals": 0, "player": 0, "player_goals": 0, "doors": 0}

	var width: int = String(rows[0]).length()
	var height: int = rows.size()
	var same_len := true
	for r in height:
		var line := String(rows[r])
		if line.length() != width:
			same_len = false
			errors.append("第 %d 行长度（%d）和其他行（%d）不一致" % [r + 1, line.length(), width])
		for c in line.length():
			var ch := line[c]
			match ch:
				"#", " ":
					pass
				"$":
					boxes += 1
				"*":
					boxes += 1
					goals += 1
				".":
					goals += 1
				"@":
					player += 1
				"+":
					player += 1
					goals += 1
				"E":
					player_goals += 1
				"^", "v", "V", "<", ">":
					# 单向门现在贴在格子边界上、不占格子；格子行里出现旧的门字符直接指出问题
					errors.append("第 %d 行第 %d 列：「%s」是旧版写进格子里的单向门，现在门放在格子边上，请用编辑器重新放置" % [r + 1, c + 1, ch])
				_:
					errors.append("第 %d 行第 %d 列有无法识别的字符「%s」" % [r + 1, c + 1, ch])

	if same_len and (width < MIN_SIDE or height < MIN_SIDE):
		errors.append("盘面至少 %d × %d（含外墙）" % [MIN_SIDE, MIN_SIDE])
	if same_len and width >= 2 and height >= 2:
		var border_ok := true
		for c in width:
			if String(rows[0])[c] != "#" or String(rows[height - 1])[c] != "#":
				border_ok = false
		for r in height:
			var line := String(rows[r])
			if line[0] != "#" or line[width - 1] != "#":
				border_ok = false
		if not border_ok:
			errors.append("最外一圈必须全部是墙")

	# 单向门：必须贴在两个都在盘面内、且都不是墙的格子之间；同一条边只能有一扇门
	if same_len and width >= 1 and height >= 1:
		var seen_edges := {}
		for entry in doors:
			var info: Dictionary = Sokoban.parse_door_entry(entry)
			if info.is_empty():
				errors.append("单向门数据格式不对：%s" % str(entry))
				continue
			var key: Vector3i = info["key"]
			if seen_edges.has(key):
				errors.append("同一条边上放了不止一扇单向门（%d,%d 附近）" % [int(key.x), int(key.y)])
				continue
			seen_edges[key] = true
			var ends: Array[Vector2i] = Sokoban.edge_cells(key)
			var a: Vector2i = ends[0]
			var b: Vector2i = ends[1]
			var inside: bool = a.x >= 0 and a.y >= 0 and b.x >= 0 and b.y >= 0 and a.x < width and a.y < height and b.x < width and b.y < height
			if not inside:
				errors.append("单向门必须贴在盘面内两个相邻格子之间（%d,%d 附近）" % [int(key.x), int(key.y)])
				continue
			if _char_at(rows, a) == "#" or _char_at(rows, b) == "#":
				errors.append("单向门两侧都必须是可以走的格子，不能贴着墙（%d,%d 附近）" % [int(key.x), int(key.y)])
				continue
			door_count += 1

	if player == 0:
		errors.append("缺少玩家起点（需要 1 个）")
	elif player > 1:
		errors.append("玩家起点只能有 1 个（当前 %d 个）" % player)
	if player_goals == 0:
		errors.append("缺少玩家终点（需要 1 个）")
	elif player_goals > 1:
		errors.append("玩家终点只能有 1 个（当前 %d 个）" % player_goals)
	if boxes == 0:
		errors.append("至少需要 1 个箱子")
	elif boxes != goals:
		errors.append("箱子 %d 个，箱子终点 %d 个，数量要一致" % [boxes, goals])

	return {
		"ok": errors.is_empty(),
		"errors": errors,
		"boxes": boxes,
		"goals": goals,
		"player": player,
		"player_goals": player_goals,
		"doors": door_count,
	}


## 把关卡拼成可复制的文本：先是格子行（每行一行字符），有单向门时再空一行列出
## “尾格列,行,箭头”（0 起始；箭头是允许跨过那条边的方向，门贴在尾格和箭头所指相邻格之间的边上）。
static func rows_to_text(rows: Array, doors: Array = []) -> String:
	var lines: Array[String] = []
	for r in rows:
		lines.append(String(r))
	var parts: Array[String] = []
	for entry in normalize_doors(doors):
		var info: Dictionary = Sokoban.parse_door_entry(entry)
		var key: Vector3i = info["key"]
		var dir: Vector2i = info["dir"]
		var ends: Array[Vector2i] = Sokoban.edge_cells(key)
		# 尾格 = 站在这一侧、顺着箭头跨过这条边的那个格子
		var tail: Vector2i = ends[0] if ends[0] + dir == ends[1] else ends[1]
		parts.append("%d,%d,%s" % [tail.x, tail.y, _door_dir_char(dir)])
	if not parts.is_empty():
		lines.append(DOOR_SECTION)
		for p in parts:
			lines.append(p)
	return "\n".join(lines)


## 读取全部已保存的自定义关卡：[{ "name": String, "rows": Array[String], "doors": Array }, ...]。读不到返回空数组。
## 旧存档（没有 doors 字段、单向门以 ^ v < > 写在格子里）读入时自动迁移：门变成同一格朝箭头方向那条边上的边门，
## 原来的格子恢复为地板。
static func load_all(path: String = SAVE_PATH) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return out
	var raw := f.get_as_text()
	f.close()
	var data: Variant = JSON.parse_string(raw)
	if typeof(data) != TYPE_ARRAY:
		return out
	for item in data:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var nm := String((item as Dictionary).get("name", "")).strip_edges()
		var rows_v: Variant = (item as Dictionary).get("rows", [])
		if nm == "" or typeof(rows_v) != TYPE_ARRAY:
			continue
		var rows: Array = []
		for r in (rows_v as Array):
			rows.append(String(r))
		if rows.is_empty():
			continue
		var doors: Array = []
		var doors_v: Variant = (item as Dictionary).get("doors", null)
		if typeof(doors_v) == TYPE_ARRAY:
			doors = normalize_doors(doors_v as Array)
		else:
			# 旧存档迁移：门字符占一格时，把它换成“在该格上、朝箭头方向的边”上的门
			for r in rows.size():
				var line := String(rows[r])
				var rebuilt := ""
				for c in line.length():
					var ch := line[c]
					if LEGACY_DOOR_CHARS.has(ch):
						var d: Vector2i = LEGACY_DOOR_CHARS[ch]
						var axis: int = Sokoban.EDGE_VERT if d.x != 0 else Sokoban.EDGE_HORIZ
						var key := Vector3i(mini(c, c + d.x), mini(r, r + d.y), axis)
						doors.append(Sokoban.door_entry(key, d))
						rebuilt += " "
					else:
						rebuilt += ch
				rows[r] = rebuilt
		out.append({"name": nm, "rows": rows, "doors": doors})
	return out


## 整体写回存档。返回是否成功。
static func save_all(list: Array, path: String = SAVE_PATH) -> bool:
	var data: Array = []
	for item in list:
		var doors_v: Array = []
		if item.has("doors") and typeof(item["doors"]) == TYPE_ARRAY:
			doors_v = normalize_doors(item["doors"] as Array)
		data.append({"name": String(item["name"]), "rows": (item["rows"] as Array).duplicate(), "doors": doors_v})
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "  "))
	f.close()
	return true


## 新增或覆盖同名自定义关卡。返回 { "ok": bool, "replaced": bool, "index": int, "count": int }。
static func upsert(level_name: String, rows: Array, doors: Array = [], path: String = SAVE_PATH) -> Dictionary:
	var nm := level_name.strip_edges()
	if nm == "":
		return {"ok": false, "replaced": false, "index": -1, "count": load_all(path).size()}
	var list: Array = load_all(path)
	var idx := -1
	for i in list.size():
		if String(list[i]["name"]) == nm:
			idx = i
			break
	var replaced := idx >= 0
	var entry := {"name": nm, "rows": (rows as Array).duplicate(), "doors": normalize_doors(doors)}
	if replaced:
		list[idx] = entry
	else:
		list.append(entry)
		idx = list.size() - 1
	var ok := save_all(list, path)
	return {"ok": ok, "replaced": replaced, "index": idx, "count": list.size()}


## 删除指定下标的自定义关卡。返回是否成功。
static func remove_at(index: int, path: String = SAVE_PATH) -> bool:
	var list: Array = load_all(path)
	if index < 0 or index >= list.size():
		return false
	list.remove_at(index)
	return save_all(list, path)


## 给新关卡建议一个不重复的默认名称：“我的关卡 1”“我的关卡 2”……
static func suggest_name(path: String = SAVE_PATH) -> String:
	var list: Array = load_all(path)
	var used := {}
	for item in list:
		used[String(item["name"])] = true
	var i: int = list.size() + 1
	while used.has("我的关卡 %d" % i):
		i += 1
	return "我的关卡 %d" % i
