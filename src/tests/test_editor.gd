extends SceneTree
## 关卡编辑器与自定义关卡的自动化测试：
## godot --headless --path game -s res://tests/test_editor.gd

const CustomLevelsScript := preload("res://scripts/custom_levels.gd")
const EditorStateScript := preload("res://scripts/editor_state.gd")
const LevelsScript := preload("res://scripts/levels.gd")
const SokobanScript := preload("res://scripts/sokoban.gd")

const TMP_LEVELS := "user://test_custom_levels.json"

# 旧版第 1 关盘面（7×5，玩家 (2,2)、箱子 (3,2)、箱子终点 (4,2)、玩家终点 E (6,2)）：
# 试玩流程测试依赖这套固定坐标，独立于正式关卡表，避免关卡改版时连带失效。
const LEGACY_L1_ROWS: Array = [
	"#######",
	"#    E#",
	"# @$. #",
	"#     #",
	"#######",
]

var _checks: int = 0
var _fails: int = 0


func _initialize() -> void:
	_run()


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)
		print("  FAIL: " + msg)


func _has_err(v: Dictionary, sub: String) -> bool:
	for e in (v["errors"] as Array):
		if String(e).find(sub) != -1:
			return true
	return false


func _remove_file(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _spawn_editor() -> Node:
	var ed: Node = load("res://scenes/editor.tscn").instantiate()
	ed._levels_path = TMP_LEVELS
	root.add_child(ed)
	await process_frame
	await process_frame
	return ed


func _cell_pos(ed: Node, cell: Vector2i) -> Vector2:
	return ed._origin + (Vector2(cell) + Vector2(0.5, 0.5)) * ed._ts


func _settle_main(main: Node) -> void:
	var guard := 0
	while main._anim_active and guard < 600:
		await process_frame
		guard += 1
	for i in 2:
		await process_frame


func _run() -> void:
	_remove_file(TMP_LEVELS)
	EditorStateScript.has_open = false
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.clear_playtest()

	print("== 1. 关卡校验 validate ==")
	_test_validate()
	print("== 2. 自定义关卡存储 ==")
	_test_storage()
	print("== 3. 编辑器基础：绘制工具与状态 ==")
	await _test_editor_basics()
	print("== 3b. 编辑器：单向门边门工具（三角形选边 / R 反向 / 擦除）与试玩 ==")
	await _test_editor_door()
	print("== 4. 编辑器：拖动边框改变盘面大小 ==")
	await _test_editor_resize()
	print("== 4c. 编辑器：四向（四边 + 四角）拖拽与门平移 ==")
	await _test_editor_resize_four_dirs()
	print("== 4b. 编辑器：鼠标输入路径（左键绘制 / 拖动连画 / 右键擦除 / 拖动边框） ==")
	await _test_editor_mouse_input()
	print("== 5. 编辑器：保存 / 读取 / 复制文本 / 内置关卡往返 ==")
	await _test_editor_save_load()
	print("== 6. 编辑器试玩 → 主场景自定义关卡模式 ==")
	await _test_playtest_flow()
	print("== 7. 主场景编辑入口、选关面板自定义关卡与返回恢复 ==")
	await _test_main_editor_entry()
	print("== 8. 端到端：游戏 → 编辑器 → 试玩 → 编辑器 → 返回游戏 的真实场景切换 ==")
	await _test_scene_switching()
	print("== 9. 编辑器机关：按钮 / 门 / 电线工具、校验、存储与试玩 ==")
	await _test_editor_mechanisms()

	_remove_file(TMP_LEVELS)
	EditorStateScript.has_open = false
	EditorStateScript.clear_playtest()
	print("---- 共 %d 项检查，失败 %d 项 ----" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)


func _test_validate() -> void:
	var good := ["#####", "#@$.#", "#  E#", "#####"]
	var v: Dictionary = CustomLevelsScript.validate(good)
	_check(bool(v["ok"]) and (v["errors"] as Array).is_empty(), "合法关卡校验通过")
	_check(int(v["boxes"]) == 1 and int(v["goals"]) == 1 and int(v["player"]) == 1 and int(v["player_goals"]) == 1, "统计数量正确")

	v = CustomLevelsScript.validate(["#####", "# $.#", "#  E#", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "缺少玩家起点"), "缺玩家起点时报错")
	v = CustomLevelsScript.validate(["#####", "#@$@#", "#  E#", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "玩家起点只能有 1 个"), "两个玩家起点时报错")
	v = CustomLevelsScript.validate(["#####", "#@$.#", "#   #", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "缺少玩家终点"), "缺玩家终点时报错")
	v = CustomLevelsScript.validate(["#####", "#@$.#", "# EEE", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "玩家终点只能有 1 个"), "两个以上玩家终点时报错")
	v = CustomLevelsScript.validate(["#####", "# @.#", "#  E#", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "至少需要 1 个箱子"), "没有箱子时报错")
	v = CustomLevelsScript.validate(["#####", "#@$  #", "#  E#", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "数量要一致"), "箱子数与箱子终点数不一致时报错")
	v = CustomLevelsScript.validate(["######", "#@$. #", "#   E#", "######"])
	_check(bool(v["ok"]), "箱子数 = 箱子终点数（各 1 个）时通过校验")
	v = CustomLevelsScript.validate(["#####", "#@$.#", "   E#", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "最外一圈必须全部是墙"), "外围不是墙时报错")
	v = CustomLevelsScript.validate(["###", "#@#", "###"])
	_check(not bool(v["ok"]) and _has_err(v, "盘面至少 4 × 4"), "盘面小于 4 × 4 时报错")
	v = CustomLevelsScript.validate(["#####", "#@$x#", "#  E#", "#####"])
	_check(not bool(v["ok"]) and _has_err(v, "无法识别的字符"), "非法字符时报错")
	v = CustomLevelsScript.validate(["#####", "#@$.#", "#  E#", "####"])
	_check(not bool(v["ok"]) and _has_err(v, "长度"), "行长不一致时报错")
	v = CustomLevelsScript.validate([])
	_check(not bool(v["ok"]) and _has_err(v, "盘面为空"), "空盘面时报错")

	for i in LevelsScript.LIST.size():
		var vv: Dictionary = CustomLevelsScript.validate(LevelsScript.LIST[i]["rows"])
		_check(bool(vv["ok"]), "内置第 %d 关通过结构校验" % (i + 1))


func _test_storage() -> void:
	_check(CustomLevelsScript.rows_to_text(["###", "# #"]) == "###\n# #", "rows_to_text 每行一行、保留空格")
	_check(CustomLevelsScript.load_all(TMP_LEVELS).is_empty(), "没有存档文件时返回空列表")
	_check(CustomLevelsScript.suggest_name(TMP_LEVELS) == "我的关卡 1", "默认建议名称从 我的关卡 1 开始")

	var rows_a := ["#####", "#@$.#", "#  E#", "#####"]
	var rows_b := ["######", "#@$ .#", "#   E#", "######"]
	var r1: Dictionary = CustomLevelsScript.upsert("关卡A", rows_a, [], TMP_LEVELS)
	_check(bool(r1["ok"]) and not bool(r1["replaced"]) and int(r1["index"]) == 0 and int(r1["count"]) == 1, "首次保存：新增并写入下标 0")
	_check(CustomLevelsScript.suggest_name(TMP_LEVELS) == "我的关卡 2", "已有 1 关时建议名称为 我的关卡 2")
	var r2: Dictionary = CustomLevelsScript.upsert("关卡B", rows_b, [], TMP_LEVELS)
	_check(bool(r2["ok"]) and int(r2["index"]) == 1 and int(r2["count"]) == 2, "第二个关卡追加到末尾")
	var r3: Dictionary = CustomLevelsScript.upsert("关卡A", rows_b, [], TMP_LEVELS)
	_check(bool(r3["ok"]) and bool(r3["replaced"]) and int(r3["index"]) == 0 and int(r3["count"]) == 2, "同名保存：覆盖原关卡、数量不变")
	var list: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(list.size() == 2 and String(list[0]["name"]) == "关卡A" and list[0]["rows"] == rows_b and String(list[1]["name"]) == "关卡B", "读取到的名称、行与顺序正确")
	_check(list[0]["doors"] == [] and list[1]["doors"] == [], "没有门的关卡读回 doors 为空数组")
	_check(CustomLevelsScript.remove_at(0, TMP_LEVELS), "删除下标 0 成功")
	list = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(list.size() == 1 and String(list[0]["name"]) == "关卡B", "删除后只剩原来的第二个")
	_check(not CustomLevelsScript.remove_at(5, TMP_LEVELS), "越界删除返回 false")
	_check(not bool(CustomLevelsScript.upsert("   ", rows_a, [], TMP_LEVELS)["ok"]), "空白名称拒绝保存")
	_check(CustomLevelsScript.save_all([{"name": "关卡C", "rows": rows_a}], TMP_LEVELS), "save_all 可整体写入")
	var list2: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(list2.size() == 1 and String(list2[0]["name"]) == "关卡C" and list2[0]["rows"] == rows_a and list2[0]["doors"] == [], "save_all 后读回内容正确（无 doors 字段时补空数组）")

	# 带单向门的关卡：保存 / 读回时门列表原样保留
	var door_list := [[2, 1, 0, 1, 0]]
	var r4: Dictionary = CustomLevelsScript.upsert("带门关卡", rows_b, door_list, TMP_LEVELS)
	_check(bool(r4["ok"]) and int(r4["index"]) == 1 and int(r4["count"]) == 2, "带门的关卡保存成功，追加到下标 1")
	var lw: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(lw.size() == 2 and lw[1]["rows"] == rows_b and lw[1]["doors"] == door_list, "带门的关卡读回：格子行与门列表一致")
	_check(bool(CustomLevelsScript.validate(lw[1]["rows"], lw[1]["doors"])["ok"]), "读回的带门关卡通过结构校验")
	var r5: Dictionary = CustomLevelsScript.upsert("格式错的门", rows_b, [[2, 1, 0, 0, 1]], TMP_LEVELS)
	_check(bool(r5["ok"]) and int(r5["count"]) == 3, "upsert 保存时把格式不对的门条目丢弃")
	var lw_bad: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(lw_bad[2]["doors"] == [], "格式不对的门条目不会写进存档")
	# save_all 写入门字段
	_check(CustomLevelsScript.save_all([{"name": "门2", "rows": rows_b, "doors": [[1, 1, 1, 0, 1]]}], TMP_LEVELS), "save_all 可写入带门的关卡")
	var lw2: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(lw2.size() == 1 and lw2[0]["doors"] == [[1, 1, 1, 0, 1]], "save_all 后读回门列表一致")

	# 旧存档迁移：没有 doors 字段、单向门以 ^ v < > 写在格子里
	var old_json := JSON.stringify([{"name": "旧存档", "rows": ["#######", "#@ >  #", "# $ . #", "#  E  #", "#######"]}])
	var f := FileAccess.open(TMP_LEVELS, FileAccess.WRITE)
	f.store_string(old_json)
	f.close()
	var legacy: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(legacy.size() == 1 and String(legacy[0]["name"]) == "旧存档", "旧存档能正常读入")
	_check(legacy[0]["rows"] == ["#######", "#@    #", "# $ . #", "#  E  #", "#######"], "旧存档里格子中的门字符迁移后该格恢复为空地")
	_check(legacy[0]["doors"] == [[3, 1, 0, 1, 0]], "旧字符 > 迁移为 (3,1)-(4,1) 竖边上的朝右门")
	_check(bool(CustomLevelsScript.validate(legacy[0]["rows"], legacy[0]["doors"])["ok"]), "迁移后的旧存档通过结构校验")
	_remove_file(TMP_LEVELS)
func _test_editor_basics() -> void:
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	_check(ed._cols == 8 and ed._rows == 6, "默认新建 8 × 6 盘面（含外墙）")
	_check(ed._tool == "wall", "默认工具是墙")
	_check(ed._name_edit.text == "我的关卡 1", "默认名称为 我的关卡 1")
	var border_ok := true
	for r in ed._rows:
		for c in ed._cols:
			var is_border: bool = r == 0 or r == ed._rows - 1 or c == 0 or c == ed._cols - 1
			if is_border and (ed._cells[r][c] != ed.KIND_WALL or ed._marks[r][c] != ed.MARK_NONE):
				border_ok = false
			if (not is_border) and (ed._cells[r][c] != ed.KIND_EMPTY or ed._marks[r][c] != ed.MARK_NONE):
				border_ok = false
	_check(border_ok, "默认盘面外圈全是墙、内部全空、没有任何标记")

	var v: Dictionary = CustomLevelsScript.validate(ed._to_rows())
	_check(not bool(v["ok"]), "空盘面结构不完整")
	_check(ed._status_label.text.find("还缺") != -1 and ed._status_label.text.find("玩家起点") != -1 and ed._status_label.text.find("玩家终点") != -1 and ed._status_label.text.find("箱子") != -1, "状态栏提示还缺玩家起点 / 玩家终点 / 箱子")
	_check(ed._btn_play.disabled and ed._btn_save.disabled and ed._btn_copy.disabled, "结构不完整时试玩 / 保存 / 复制文本按钮禁用")

	# 外圈：不能改
	ed._paint(Vector2i(0, 0), "floor")
	_check(ed._cells[0][0] == ed.KIND_WALL, "外圈外墙不能被擦成地板")
	_check(ed._toast_text.find("外圈是固定的墙") != -1, "改动外圈时提示外墙固定")
	ed._paint(Vector2i(4, 5), "floor", true)
	_check(ed._cells[5][4] == ed.KIND_WALL, "右键也擦不掉外圈外墙")

	# 内部墙：可画可擦
	ed._paint(Vector2i(3, 2), "wall")
	_check(ed._cells[2][3] == ed.KIND_WALL and ed._to_rows()[2][3] == "#", "墙工具在内部画出一堵墙")
	# 墙是阻挡实体：不能被放东西，也不能盖住已有东西
	ed._paint(Vector2i(3, 2), "box_goal")
	_check(ed._cells[2][3] == ed.KIND_WALL and ed._marks[2][3] == ed.MARK_NONE and ed._to_rows()[2][3] == "#", "箱子终点放在墙上：拒绝，墙保持不变")
	_check(ed._toast_text.find("墙") != -1, "往墙上放东西：提示这格是墙")
	ed._paint(Vector2i(3, 2), "player")
	_check(ed._cells[2][3] == ed.KIND_WALL, "玩家起点放在墙上：拒绝")
	ed._paint(Vector2i(3, 2), "", true)
	_check(ed._cells[2][3] == ed.KIND_EMPTY and ed._marks[2][3] == ed.MARK_NONE, "擦除清掉内容与终点标记")

	# 玩家起点只能有 1 个；可叠在地板 / 终点 / 按钮上，但不能叠在箱子 / 门 / 墙上
	ed._paint(Vector2i(2, 2), "player")
	_check(ed._cells[2][2] == ed.KIND_PLAYER and ed._to_rows()[2][2] == "@", "玩家工具放置玩家起点")
	ed._paint(Vector2i(5, 4), "player")
	_check(ed._cells[4][5] == ed.KIND_PLAYER and ed._cells[2][2] == ed.KIND_EMPTY, "再放一个玩家起点：旧的自动移走，只保留最新一个")
	ed._paint(Vector2i(5, 4), "wall")
	_check(ed._cells[4][5] == ed.KIND_PLAYER, "有玩家起点的格子不能直接画成墙（先擦掉）")
	ed._paint(Vector2i(5, 4), "box")
	_check(ed._cells[4][5] == ed.KIND_PLAYER, "物品不能叠在物品上：玩家起点上的箱子被拒绝")
	ed._paint(Vector2i(5, 4), "", true)

	# 箱子 + 箱子终点叠成 *
	ed._paint(Vector2i(3, 3), "box")
	ed._paint(Vector2i(3, 3), "box_goal")
	_check(ed._cells[3][3] == ed.KIND_BOX and ed._marks[3][3] == ed.MARK_BOX_GOAL and ed._to_rows()[3][3] == "*", "箱子终点叠在箱子上得到 *")
	ed._paint(Vector2i(4, 3), "box_goal")
	_check(ed._to_rows()[3][4] == ".", "单独放箱子终点得到 .")

	# 按钮（地毯类）：人和箱子可以再叠在按钮上，按钮保留
	ed._paint(Vector2i(4, 4), "button")
	ed._paint(Vector2i(4, 4), "box")
	_check(ed._buttons.has(Vector2i(4, 4)) and ed._cells[4][4] == ed.KIND_BOX and ed._to_rows()[4][4] == "$", "按钮上可以再放箱子（按钮保留）")
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(2, 2), "button")
	_check(ed._buttons.has(Vector2i(2, 2)) and ed._cells[2][2] == ed.KIND_PLAYER and ed._to_rows()[2][2] == "@", "按钮可以放在玩家起点格上（玩家保留）")
	ed._paint(Vector2i(2, 2), "button", true)
	ed._paint(Vector2i(2, 2), "", true)
	ed._paint(Vector2i(4, 4), "", true)

	# 玩家终点（地毯类）：只能有 1 个；可垫在箱子 / 玩家下面，也保留箱子和玩家
	ed._paint(Vector2i(6, 2), "player_goal")
	_check(ed._marks[2][6] == ed.MARK_PLAYER_GOAL and ed._to_rows()[2][6] == "E", "玩家终点工具放置 E")
	ed._paint(Vector2i(6, 4), "player_goal")
	_check(ed._marks[2][6] == ed.MARK_NONE and ed._marks[4][6] == ed.MARK_PLAYER_GOAL, "再放一个玩家终点：旧的自动移走")
	ed._paint(Vector2i(5, 4), "box")
	ed._paint(Vector2i(5, 4), "player_goal")
	_check(ed._marks[4][5] == ed.MARK_PLAYER_GOAL and ed._cells[4][5] == ed.KIND_BOX, "玩家终点垫在箱子下面：箱子保留")
	_check(ed._to_rows()[4][5] == "b", "箱子在玩家终点上导出字符 b")
	ed._paint(Vector2i(5, 4), "player")
	_check(ed._cells[4][5] == ed.KIND_BOX, "玩家起点不能放在箱子格上（物品不能叠物品）")
	ed._paint(Vector2i(5, 4), "box")
	_check(ed._marks[4][5] == ed.MARK_PLAYER_GOAL and ed._to_rows()[4][5] == "b", "在玩家终点格上放箱子：E 保留，得到 b")
	ed._paint(Vector2i(5, 4), "", true)
	# 玩家起点放在 E 上：保留 E，导出 e
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(2, 2), "player_goal")
	_check(ed._marks[2][2] == ed.MARK_PLAYER_GOAL and ed._cells[2][2] == ed.KIND_PLAYER and ed._to_rows()[2][2] == "e", "玩家起点放在玩家终点上：E 保留，导出 e")
	ed._paint(Vector2i(2, 2), "box")
	_check(ed._cells[2][2] == ed.KIND_PLAYER, "玩家起点格上不能放箱子（物品不能叠物品）")
	ed._paint(Vector2i(2, 2), "", true)

	# 补全成合法关卡：玩家 (2,2)、箱子* (3,3)、E (6,4)；多出来的箱子终点 (4,3) 擦掉，让箱子数与终点数一致
	ed._paint(Vector2i(4, 3), "", true)
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(6, 4), "player_goal")
	var rows: Array = ed._to_rows()
	_check(rows[2][2] == "@" and rows[3][3] == "*" and rows[3][4] == " " and rows[4][6] == "E", "导出字符 @ * E 正确、多余终点已擦除")
	var v2: Dictionary = CustomLevelsScript.validate(rows)
	_check(bool(v2["ok"]), "补全后结构校验通过")
	_check(ed._status_label.text.find("关卡完整") != -1, "状态栏提示关卡完整")
	_check(not ed._btn_play.disabled and not ed._btn_save.disabled and not ed._btn_copy.disabled, "完整后试玩 / 保存 / 复制文本按钮可用")
	ed.queue_free()
	await process_frame


func _test_editor_resize() -> void:
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(5, 3), "box")
	ed._name_edit.text = "拖动测试"
	ed._refresh_ui()

	# 命中检测
	var grid_end: Vector2 = ed._origin + Vector2(ed._cols, ed._rows) * ed._ts
	_check(ed._hit_grip(Vector2(grid_end.x + 10.0, ed._origin.y + ed._ts * 2.0)) == "right", "命中右边手柄")
	_check(ed._hit_grip(Vector2(ed._origin.x + ed._ts * 2.0, grid_end.y + 10.0)) == "bottom", "命中下边手柄")
	_check(ed._hit_grip(grid_end + Vector2(6.0, 6.0)) == "br", "命中右下角手柄")
	_check(ed._hit_grip(ed._origin - Vector2(6.0, 6.0)) == "tl", "命中左上角手柄")
	_check(ed._hit_grip(Vector2(ed._origin.x + ed._ts * 2.0, ed._origin.y - 10.0)) == "top", "命中上边手柄")
	_check(ed._hit_grip(Vector2(ed._origin.x - 10.0, ed._origin.y + ed._ts * 2.0)) == "left", "命中左边手柄")
	_check(ed._hit_grip(ed._origin + Vector2(ed._ts * 2.5, ed._ts * 2.5)) == "", "棋盘内部不算命中手柄")
	_check(ed._hit_grip(ed._origin - Vector2(80.0, 80.0)) == "", "棋盘外远处不算命中手柄")

	# 拖右边：8 列 → 11 列
	var keep_origin: Vector2 = ed._origin
	var keep_ts: float = ed._ts
	ed._begin_resize("right")
	ed._drag_resize_to(Vector2(ed._origin.x + ed._ts * 11.0, ed._origin.y + 10.0))
	_check(ed._cols == 11 and ed._rows == 6, "拖右边手柄：列数 8 → 11、行数不变")
	_check(ed._cells[2][2] == ed.KIND_PLAYER and ed._cells[3][5] == ed.KIND_BOX, "拉宽后原有内容保留")
	_check(ed._origin == keep_origin and is_equal_approx(ed._ts, keep_ts), "拖动过程中盘面原点与格子大小锁定不变")
	_check(ed._size_label.text == "11 × 6", "尺寸胶囊实时显示 11 × 6")
	ed._end_resize()
	_check(ed._drag_kind == "" and ed._cols == 11, "松手结束拖动")

	# 拖下边：最小 4 行
	grid_end = ed._origin + Vector2(ed._cols, ed._rows) * ed._ts
	ed._begin_resize("bottom")
	ed._drag_resize_to(Vector2(ed._origin.x + 10.0, ed._origin.y + ed._ts * 1.2))
	_check(ed._cols == 11 and ed._rows == 4, "往下拖缩小行数：最少 4 行（含外墙）")
	ed._end_resize()

	# 右下角：同时改宽高，超上限 clamp 到 20 × 14
	ed._begin_resize("br")
	ed._drag_resize_to(Vector2(ed._origin.x + ed._ts * 40.0, ed._origin.y + ed._ts * 40.0))
	_check(ed._cols == 20 and ed._rows == 14, "右下角拖动同时改宽高：上限 20 × 14")
	_check(ed._cells[2][2] == ed.KIND_PLAYER, "放大到 20 × 14 后玩家仍在原位（原箱子所在行在前一步缩到 4 行时压到外墙被清掉了）")
	# 往回拖到 6 × 5
	ed._drag_resize_to(Vector2(ed._origin.x + ed._ts * 6.0, ed._origin.y + ed._ts * 5.0))
	_check(ed._cols == 6 and ed._rows == 5, "往回拖能缩小到 6 × 5")
	ed._end_resize()
	# 缩小后：玩家 (2,2) 仍在内部；(5,3) 被压到新外墙 → 墙、内容清掉
	_check(ed._cells[2][2] == ed.KIND_PLAYER, "缩小后仍在新盘面内部的内容保留")
	_check(ed._cells[3][5] == ed.KIND_WALL and ed._cells[3][5] != ed.KIND_BOX, "缩小后被压到新外墙上的内容被清掉、恢复为墙")
	# 外圈仍然全是墙
	var border_ok := true
	for r in ed._rows:
		for c in ed._cols:
			var is_border: bool = r == 0 or r == ed._rows - 1 or c == 0 or c == ed._cols - 1
			if is_border and ed._cells[r][c] != ed.KIND_WALL:
				border_ok = false
	_check(border_ok, "放大缩小后外圈始终保持为墙")
	_check(ed._size_label.text == "6 × 5", "尺寸胶囊显示 6 × 5")
	# 直接调用 _resize 的边界
	ed._resize(1, 1)
	_check(ed._cols == 4 and ed._rows == 4, "_resize 小于下限时 clamp 到 4 × 4")
	ed._resize(99, 99)
	_check(ed._cols == 20 and ed._rows == 14, "_resize 大于上限时 clamp 到 20 × 14")
	ed.queue_free()
	await process_frame


func _test_editor_resize_four_dirs() -> void:
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	# 6 × 5，玩家在 (2,2)，箱子在 (4,3)
	ed._new_board(6, 5)
	ed._recalc_layout()
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(4, 3), "box")
	# 放一扇门（竖边 (2,2)-(3,2)，朝右），验证拖拽时门键跟着平移
	ed._set_tool("door")
	ed._place_door(Vector2i(2, 2), SokobanScript.RIGHT)
	_check(ed._doors.size() == 1, "准备：放了一扇门在 (2,2)-(3,2) 竖边")
	var door_key: Vector3i = ed._doors.keys()[0]
	_check(door_key == Vector3i(2, 2, 0), "门键初始为 (2,2,0)")

	# —— 拖左边：往左 2 格 → 列数 +2，内容整体右移，固定右边界 ——
	var keep_ts: float = ed._ts
	var right_edge: float = ed._origin.x + float(ed._cols) * ed._ts
	ed._begin_resize("left")
	ed._drag_resize_to(Vector2(ed._origin.x - ed._ts * 2.0, ed._origin.y + ed._ts * 2.0))
	_check(ed._cols == 8 and ed._rows == 5, "拖左边手柄：列数 6 → 8、行数不变")
	_check(ed._cells[2][4] == ed.KIND_PLAYER, "拖左边后玩家整体右移 2 列到 (4,2)")
	_check(ed._cells[3][6] == ed.KIND_BOX, "拖左边后箱子右移到 (6,3)")
	_check(ed._doors.has(Vector3i(4, 2, 0)), "拖左边后门键 x 平移 +2 到 (4,2,0)")
	_check(is_equal_approx(ed._origin.x, right_edge - float(ed._cols) * ed._ts), "拖左边时右边界固定不动")
	ed._end_resize()

	# —— 拖上边：往上 2 格 → 行数 +2，内容整体下移，固定下边界 ——
	var bottom_edge: float = ed._origin.y + float(ed._rows) * ed._ts
	ed._begin_resize("top")
	ed._drag_resize_to(Vector2(ed._origin.x + ed._ts * 2.0, ed._origin.y - ed._ts * 2.0))
	_check(ed._rows == 7, "拖上边手柄：行数 5 → 7")
	_check(ed._cells[4][4] == ed.KIND_PLAYER, "拖上边后玩家整体下移 2 行到 (4,4)")
	_check(ed._doors.has(Vector3i(4, 4, 0)), "拖上边后门键 y 平移 +2 到 (4,4,0)")
	_check(is_equal_approx(ed._origin.y, bottom_edge - float(ed._rows) * ed._ts), "拖上边时下边界固定不动")
	ed._end_resize()

	# —— 拖左上角：同时加宽加高，内容向右下平移 ——
	ed._begin_resize("tl")
	ed._drag_resize_to(Vector2(ed._origin.x - ed._ts * 1.0, ed._origin.y - ed._ts * 1.0))
	_check(ed._cols == 9 and ed._rows == 8, "拖左上角：宽高各 +1 → 9 × 8")
	_check(ed._cells[5][5] == ed.KIND_PLAYER, "拖左上角后玩家右下平移 1 格到 (5,5)")
	_check(ed._doors.has(Vector3i(5, 5, 0)), "拖左上角后门键平移 +1 到 (5,5,0)")
	ed._end_resize()

	# —— 拖右上角：固定左边与下边，加宽（内容列不动）+ 加高（内容下移） ——
	ed._begin_resize("tr")
	var tr_o: Vector2 = ed._drag_origin
	var tr_rows: int = ed._drag_rows
	ed._drag_resize_to(Vector2(tr_o.x + ed._drag_ts * 10.0, tr_o.y + float(tr_rows) * ed._drag_ts - ed._drag_ts * 9.0))
	_check(ed._cols == 10 and ed._rows == 9, "拖右上角：列 9 → 10、行 8 → 9")
	_check(ed._cells[6][5] == ed.KIND_PLAYER, "拖右上角后玩家列不变 (5)、行下移 1 到 (6,5)")
	_check(ed._doors.has(Vector3i(5, 6, 0)), "拖右上角后门键 y 平移 +1 到 (5,6,0)")
	ed._end_resize()

	# —— 拖左下角：固定右边与上边，加宽（内容右移）+ 行不变 ——
	ed._begin_resize("bl")
	var bl_o: Vector2 = ed._drag_origin
	var bl_cols: int = ed._drag_cols
	ed._drag_resize_to(Vector2(bl_o.x + float(bl_cols) * ed._drag_ts - ed._drag_ts * 11.0, bl_o.y + ed._drag_ts * 9.0))
	_check(ed._cols == 11 and ed._rows == 9, "拖左下角：列 10 → 11、行 9 不变")
	_check(ed._cells[6][6] == ed.KIND_PLAYER, "拖左下角后玩家列右移 1 到 (6,6)、行不变")
	_check(ed._doors.has(Vector3i(6, 6, 0)), "拖左下角后门键 x 平移 +1 到 (6,6,0)")
	ed._end_resize()

	# —— 缩小：拖右边往左，内容靠右的部分被截掉 ——
	ed._begin_resize("right")
	ed._drag_resize_to(Vector2(ed._origin.x + ed._ts * 5.0, ed._origin.y + ed._ts * 2.0))
	_check(ed._cols == 5, "拖右边往左缩小：列数 11 → 5")
	_check(ed._cells[6][4] == ed.KIND_WALL and ed._cells[6][4] != ed.KIND_PLAYER, "缩小后被压到新外墙的玩家被清掉")
	ed._end_resize()

	# —— 拖上边往下缩小：行数减少，靠上的内容被截掉 ——
	ed._begin_resize("top")
	var top_o: Vector2 = ed._drag_origin
	var top_rows: int = ed._drag_rows
	ed._drag_resize_to(Vector2(top_o.x + ed._drag_ts * 2.0, top_o.y + float(top_rows) * ed._drag_ts - ed._drag_ts * 4.0))
	_check(ed._rows == 4, "拖上边往下缩小：行数 clamp 到 4")
	ed._end_resize()
	# 外圈仍全是墙
	var border2_ok := true
	for r in ed._rows:
		for c in ed._cols:
			var is_border: bool = r == 0 or r == ed._rows - 1 or c == 0 or c == ed._cols - 1
			if is_border and ed._cells[r][c] != ed.KIND_WALL:
				border2_ok = false
	_check(border2_ok, "四向拖拽后外圈始终保持为墙")
	ed.queue_free()
	await process_frame


func _test_editor_mouse_input() -> void:
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	ed._new_board(8, 6)
	ed._recalc_layout()
	ed._set_tool("wall")
	var ts: float = ed._ts
	var origin: Vector2 = ed._origin
	var cell_center: Vector2 = origin + Vector2(3.5, 3.5) * ts

	# 左键点击格子绘制
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = cell_center
	ed._unhandled_input(ev)
	_check(ed._cells[3][3] == ed.KIND_WALL, "鼠标左键点击格子：用当前工具画出墙")
	_check(ed._painting, "按住左键进入连续绘制状态")
	# 按住拖到相邻格子
	var mv := InputEventMouseMotion.new()
	mv.position = cell_center + Vector2(ts, 0.0)
	ed._unhandled_input(mv)
	_check(ed._cells[3][4] == ed.KIND_WALL, "按住左键拖动：滑过的相邻格子继续画墙")
	# 松开
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = mv.position
	ed._unhandled_input(up)
	_check(not ed._painting and ed._drag_kind == "", "松开左键：结束绘制")

	# 右键擦除
	ed._set_tool("box")
	var rb := InputEventMouseButton.new()
	rb.button_index = MOUSE_BUTTON_RIGHT
	rb.pressed = true
	rb.position = cell_center
	ed._unhandled_input(rb)
	_check(ed._cells[3][3] == ed.KIND_EMPTY, "鼠标右键点击格子：擦除该格（不管当前是什么工具）")
	_check(ed._cells[3][4] == ed.KIND_WALL, "右键只擦点中的那一格")
	var rb_up := InputEventMouseButton.new()
	rb_up.button_index = MOUSE_BUTTON_RIGHT
	rb_up.pressed = false
	rb_up.position = cell_center
	ed._unhandled_input(rb_up)
	_check(not ed._painting, "松开右键：结束擦除")

	# ---------- 连续拖动：快速划过不漏格 / 右键拖动擦除 / 棋盘外拖入 / 拖出拖回 / 按键已松就停 ----------
	ed._new_board(8, 6)
	ed._recalc_layout()
	ed._set_tool("wall")
	ts = ed._ts
	origin = ed._origin
	# 快速向下划 4 格：中间跨过的格子要全部补齐
	var mp := InputEventMouseButton.new()
	mp.button_index = MOUSE_BUTTON_LEFT
	mp.pressed = true
	mp.position = _cell_pos(ed, Vector2i(2, 1))
	ed._unhandled_input(mp)
	var mmv := InputEventMouseMotion.new()
	mmv.position = _cell_pos(ed, Vector2i(2, 4))
	mmv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(mmv)
	var col_ok := true
	for rr in range(1, 5):
		if ed._cells[rr][2] != ed.KIND_WALL:
			col_ok = false
	_check(col_ok, "按住左键快速向下划过：第 2 列第 1~4 行全部补成墙，不漏格")
	_check(ed._last_cell == Vector2i(2, 4), "连续拖动后记录新的落笔格 (2,4)")
	# 再快速横向划到右边：中间 3~5 列补齐
	mmv = InputEventMouseMotion.new()
	mmv.position = _cell_pos(ed, Vector2i(6, 4))
	mmv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(mmv)
	var row4_ok := true
	for cc in range(2, 7):
		if ed._cells[4][cc] != ed.KIND_WALL:
			row4_ok = false
	_check(row4_ok, "按住左键快速横向划过：第 4 行第 2~6 列全部补成墙")
	# 模拟在窗外松手后仍收到移动事件（button_mask 不含左键）：自动结束笔画，不继续画
	mmv = InputEventMouseMotion.new()
	mmv.position = _cell_pos(ed, Vector2i(5, 1))
	mmv.button_mask = MOUSE_BUTTON_MASK_RIGHT
	ed._unhandled_input(mmv)
	_check(not ed._painting and ed._cells[1][5] != ed.KIND_WALL, "拖动途中左键已松开：自动结束笔画，不再继续画")
	# 真正松开左键
	var mup := InputEventMouseButton.new()
	mup.button_index = MOUSE_BUTTON_LEFT
	mup.pressed = false
	mup.position = mmv.position
	ed._unhandled_input(mup)
	_check(not ed._painting, "松开左键后不在绘制状态")

	# 斜向笔画：按下 (1,1) 直接拖到 (4,4)，对角线 4 格全补齐、旁边格子不受影响
	ed._new_board(8, 6)
	ed._recalc_layout()
	ts = ed._ts
	origin = ed._origin
	mp = InputEventMouseButton.new()
	mp.button_index = MOUSE_BUTTON_LEFT
	mp.pressed = true
	mp.position = _cell_pos(ed, Vector2i(1, 1))
	ed._unhandled_input(mp)
	mmv = InputEventMouseMotion.new()
	mmv.position = _cell_pos(ed, Vector2i(4, 4))
	mmv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(mmv)
	var diag_ok := true
	for i in 4:
		if ed._cells[1 + i][1 + i] != ed.KIND_WALL:
			diag_ok = false
	_check(diag_ok, "斜向快速拖动：对角线 (1,1)~(4,4) 四格全部补齐")
	_check(ed._cells[1][2] != ed.KIND_WALL and ed._cells[3][4] != ed.KIND_WALL, "斜向笔画不会误画到线外的格子")
	ed._unhandled_input(mup)

	# 右键按住拖动：连续擦除划过的整段
	ed._new_board(8, 6)
	ed._recalc_layout()
	ts = ed._ts
	origin = ed._origin
	ed._set_tool("box")
	# 先在第 2 行铺 2~6 列箱子
	for cc in range(2, 7):
		ed._paint(Vector2i(cc, 2), "box")
	_check(ed._cells[2][2] == ed.KIND_BOX and ed._cells[2][6] == ed.KIND_BOX, "右键拖动前：第 2 行第 2~6 列都是箱子")
	var rp := InputEventMouseButton.new()
	rp.button_index = MOUSE_BUTTON_RIGHT
	rp.pressed = true
	rp.position = _cell_pos(ed, Vector2i(2, 2))
	ed._unhandled_input(rp)
	_check(ed._painting and ed._stroke_erase, "按住右键进入连续擦除状态")
	var rmv := InputEventMouseMotion.new()
	rmv.position = _cell_pos(ed, Vector2i(6, 2))
	rmv.button_mask = MOUSE_BUTTON_MASK_RIGHT
	ed._unhandled_input(rmv)
	var erase_ok := true
	for cc in range(2, 7):
		if ed._cells[2][cc] != ed.KIND_EMPTY:
			erase_ok = false
	_check(erase_ok, "按住右键拖动：快速划过第 2 行第 2~6 列全部擦除")
	_check(ed._tool == "box", "右键拖动擦除不改变当前选中的工具")
	var rup := InputEventMouseButton.new()
	rup.button_index = MOUSE_BUTTON_RIGHT
	rup.pressed = false
	rup.position = rmv.position
	ed._unhandled_input(rup)
	_check(not ed._painting and not ed._stroke_erase, "松开右键：退出擦除状态")

	# 在棋盘外按下，拖进棋盘开始画；拖出棋盘再拖回，继续从上一笔画补齐
	ed._new_board(8, 6)
	ed._recalc_layout()
	ts = ed._ts
	origin = ed._origin
	ed._set_tool("box")
	var op := InputEventMouseButton.new()
	op.button_index = MOUSE_BUTTON_LEFT
	op.pressed = true
	op.position = origin + Vector2(-2.0 * ts, 3.5 * ts)
	ed._unhandled_input(op)
	_check(ed._painting and ed._last_cell.x < 0, "在棋盘外空白处按下：进入待绘制状态，还没画到格子")
	var omv := InputEventMouseMotion.new()
	omv.position = _cell_pos(ed, Vector2i(3, 2))
	omv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(omv)
	_check(ed._cells[2][3] == ed.KIND_BOX and ed._cells[2][2] == ed.KIND_EMPTY, "从棋盘外拖进棋盘：从进入的格子 (3,2) 开始画箱子")
	# 拖出棋盘外面（左外侧），再拖回到 (6,2)：中间 4、5 列补齐
	omv = InputEventMouseMotion.new()
	omv.position = origin + Vector2(-2.0 * ts, 3.5 * ts)
	omv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(omv)
	omv = InputEventMouseMotion.new()
	omv.position = _cell_pos(ed, Vector2i(6, 2))
	omv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(omv)
	var gap_ok := true
	for cc in range(3, 7):
		if ed._cells[2][cc] != ed.KIND_BOX:
			gap_ok = false
	_check(gap_ok, "拖出棋盘再拖回：从上一落笔格到回到的格子之间 (3,2)~(6,2) 全部补齐")
	_check(ed._cells[1][3] == ed.KIND_EMPTY and ed._cells[3][3] == ed.KIND_EMPTY, "拖到棋盘外时不会误改其他格子")
	ed._unhandled_input(mup)

	# 玩家起点工具：按住拖动时玩家跟着路线走，最后只保留 1 个
	ed._set_tool("player")
	var pp := InputEventMouseButton.new()
	pp.button_index = MOUSE_BUTTON_LEFT
	pp.pressed = true
	pp.position = _cell_pos(ed, Vector2i(2, 1))
	ed._unhandled_input(pp)
	var pmv := InputEventMouseMotion.new()
	pmv.position = _cell_pos(ed, Vector2i(6, 1))
	pmv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(pmv)
	var player_cells: Array[Vector2i] = []
	for rr in ed._rows:
		for cc in ed._cols:
			if ed._cells[rr][cc] == ed.KIND_PLAYER:
				player_cells.append(Vector2i(cc, rr))
	_check(player_cells == ([Vector2i(6, 1)] as Array[Vector2i]), "玩家起点工具按住拖动：玩家沿路线移动，始终只有 1 个")
	ed._unhandled_input(mup)

	# 恢复到后面手柄测试期待的状态：8×6 盘面，内部 (列 4, 行 3) 有一堵墙
	ed._new_board(8, 6)
	ed._recalc_layout()
	ed._paint(Vector2i(4, 3), "wall")
	ed._set_tool("wall")
	ts = ed._ts
	origin = ed._origin

	# 左键点外圈：不修改并提示
	var border_center: Vector2 = origin + Vector2(0.5, 0.5) * ts
	var bc := InputEventMouseButton.new()
	bc.button_index = MOUSE_BUTTON_LEFT
	bc.pressed = true
	bc.position = border_center
	ed._unhandled_input(bc)
	_check(ed._cells[0][0] == ed.KIND_WALL and ed._toast_text.find("外圈是固定的墙") != -1, "鼠标左键点外圈：不修改外墙并提示固定")
	var bc_up := InputEventMouseButton.new()
	bc_up.button_index = MOUSE_BUTTON_LEFT
	bc_up.pressed = false
	bc_up.position = border_center
	ed._unhandled_input(bc_up)

	# 鼠标拖动右边手柄：按下 → 移动 → 松开
	var grid_end: Vector2 = origin + Vector2(ed._cols, ed._rows) * ed._ts
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(grid_end.x + 10.0, origin.y + ed._ts * 2.0)
	ed._unhandled_input(press)
	_check(ed._drag_kind == "right" and not ed._painting, "鼠标按在右边手柄：开始拖动改列数（不会顺手画格子）")
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(origin.x + ed._ts * 10.0, origin.y + ed._ts * 2.0)
	ed._unhandled_input(drag)
	_check(ed._cols == 10 and ed._rows == 6, "鼠标拖动右边手柄：盘面实时变成 10 列 6 行")
	_check(ed._cells[3][4] == ed.KIND_WALL, "拖动改尺寸时原有内容保留")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = drag.position
	ed._unhandled_input(release)
	_check(ed._drag_kind == "" and ed._cols == 10, "松开鼠标：结束拖动并保留新尺寸")
	ed.queue_free()
	await process_frame


func _test_editor_save_load() -> void:
	EditorStateScript.open_rows = LevelsScript.LIST[3]["rows"]
	EditorStateScript.open_name = "无解谜题"
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	_check(ed._cols == 8 and ed._rows == 5, "从游戏带入的关卡按原尺寸载入（第 4 关 8 × 5）")
	_check(ed._name_edit.text == "无解谜题", "进入编辑器时带入关卡名")
	_check(ed._to_rows() == LevelsScript.LIST[3]["rows"], "带进来的盘面导出后与原关卡一致")

	# 全部内置关卡：解析 → 导出 往返一致
	for i in LevelsScript.LIST.size():
		ed._from_rows(LevelsScript.LIST[i]["rows"])
		_check(ed._to_rows() == LevelsScript.LIST[i]["rows"], "内置第 %d 关在编辑器里解析再导出完全一致" % (i + 1))
		_check(bool(CustomLevelsScript.validate(ed._to_rows())["ok"]), "内置第 %d 关在编辑器里校验通过" % (i + 1))
	# 第 5 关带 * 与 E 的情况
	ed._from_rows(LevelsScript.LIST[4]["rows"])
	_check(ed._to_rows()[2][6] == "." and ed._to_rows()[2][7] == "E", "第 5 关：箱子终点 . 与玩家终点 E 解析导出正确")

	# 修改一个内置关卡并保存为新自定义关卡
	ed._from_rows(LevelsScript.LIST[0]["rows"])
	ed._name_edit.text = "我的第一关"
	ed._refresh_ui()
	# 第 1 关 6×6 的 (4,4) 是空地板，可以在上面画墙
	ed._paint(Vector2i(4, 4), "wall")
	_check(ed._to_rows()[4][4] == "#", "在棋盘内部画一堵墙并导出")
	ed._on_save()
	_check(ed._toast_text.find("已保存「我的第一关」") != -1, "首次保存提示：已保存")
	var saved: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(saved.size() == 1 and String(saved[0]["name"]) == "我的第一关" and saved[0]["rows"] == ed._to_rows(), "保存内容写入存档且与编辑器一致")
	_check(ed._saved_option.item_count == 2 and ed._saved_list.size() == 1, "保存后「已存关卡」下拉刷新（占位 + 1 关）")

	# 同名再保存：覆盖
	ed._paint(Vector2i(4, 4), "floor")
	ed._on_save()
	_check(ed._toast_text.find("已更新「我的第一关」") != -1, "同名再次保存提示：已更新")
	saved = CustomLevelsScript.load_all(TMP_LEVELS)
	_check(saved.size() == 1 and saved[0]["rows"] == ed._to_rows(), "同名保存覆盖旧内容、不新增条目")

	# 换个名字保存 → 2 个
	ed._name_edit.text = "我的第二关"
	ed._refresh_ui()
	ed._on_save()
	_check(CustomLevelsScript.load_all(TMP_LEVELS).size() == 2, "换名保存后有两个自定义关卡")
	_check(ed._toast_text.find("共 2 个") != -1, "提示自定义关卡数量")

	# 名称为空：保存禁用、点保存给出提示
	ed._name_edit.text = "   "
	ed._refresh_ui()
	_check(ed._btn_save.disabled, "名称为空时保存按钮禁用")
	ed._name_edit.text = "我的第二关"
	ed._refresh_ui()
	_check(not ed._btn_save.disabled, "填好名称后保存按钮恢复可用")

	# 不完整关卡不能保存
	ed._from_rows(["#####", "#@  #", "#   #", "#####"])
	ed._refresh_ui()
	_check(ed._btn_save.disabled and ed._btn_play.disabled, "不完整关卡不能保存 / 试玩")
	var before: int = CustomLevelsScript.load_all(TMP_LEVELS).size()
	ed._on_save()
	ed._on_playtest()
	_check(CustomLevelsScript.load_all(TMP_LEVELS).size() == before and EditorStateScript.playtest_rows.is_empty(), "不完整关卡点保存 / 试玩不会写入存档也不会开始试玩")

	# 新编辑器（不带草稿）：下拉读取已存关卡
	var saved_before: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	var ed2: Node = await _spawn_editor()
	_check(ed2._name_edit.text == "我的关卡 3", "不带草稿进入时默认名称顺延为 我的关卡 3")
	_check(ed2._saved_option.item_count == 3 and ed2._saved_list.size() == 2, "新编辑器的下拉列出 2 个已存关卡")
	ed2._on_saved_selected(1)
	_check(ed2._name_edit.text == "我的第一关" and ed2._to_rows() == saved_before[0]["rows"], "从下拉载入「我的第一关」：盘面与名称恢复")
	_check(ed2._toast_text.find("已载入「我的第一关」") != -1, "载入已存关卡后有提示")
	ed2._on_saved_selected(2)
	_check(ed2._name_edit.text == "我的第二关" and ed2._to_rows() == saved_before[1]["rows"], "从下拉载入「我的第二关」：盘面与名称恢复")

	# 复制文本
	ed2._on_copy_text()
	_check(ed2._toast_text.find("已复制关卡文本") != -1, "复制文本后给出提示")
	_check(ed2._toast_text.find("%d × %d" % [ed2._cols, ed2._rows]) != -1, "复制文本提示包含盘面尺寸")
	ed.queue_free()
	ed2.queue_free()
	await process_frame


func _test_playtest_flow() -> void:
	EditorStateScript.open_rows = LEGACY_L1_ROWS
	EditorStateScript.open_name = "测试关卡"
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	ed._name_edit.text = "试玩关"
	ed._refresh_ui()
	ed._on_playtest()
	_check(EditorStateScript.playtest_rows == ed._to_rows() and EditorStateScript.playtest_name == "试玩关", "点试玩：把当前盘面与名称交给主场景")

	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main._custom_mode and main._sok.moves == 0, "主场景以自定义关卡身份载入试玩盘面")
	_check(EditorStateScript.playtest_rows.is_empty(), "试玩请求被消费，不会重复触发")
	_check(main._current_name == "试玩关", "自定义关卡名带入")
	_check(main._level_label.text == "自定义 · 试玩关", "HUD 显示“自定义 · 关卡名”")
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "自定义关卡不弹教学悬浮窗")
	_check(main.get("_btn_editor") == null, "顶栏不再有「编辑」按钮（改为 Ctrl+P）")
	_check(main._sok.player == Vector2i(2, 2) and main._sok.boxes == ([Vector2i(3, 2)] as Array[Vector2i]), "试玩盘面布局与原关卡一致")

	# 通关：自定义关卡不计入内置进度
	main._cleared[0] = false
	main._best_moves[0] = 0
	for d in [SokobanScript.RIGHT, SokobanScript.UP, SokobanScript.RIGHT, SokobanScript.RIGHT]:
		main._do_move(d)
		await _settle_main(main)
	await create_timer(0.8).timeout
	_check(main._sok.won and main._overlay_mode == "win", "自定义关卡通关后弹出胜利面板")
	_check(main._win_title.text == "关卡完成！" and main._win_sub.text == "自定义关卡 · 试玩关", "胜利面板显示“自定义关卡 · 试玩关”")
	_check(main._win_best.text.find("不计入内置进度") != -1, "胜利面板说明不计入内置进度")
	_check(main._btn_win_next.text == "回到第一关", "自定义关卡胜利按钮为“回到第一关”")
	_check(not main._cleared[0] and main._best_moves[0] == 0, "自定义关卡通关不写入内置进度")
	# 主按钮：回到内置第 1 关
	main._on_win_primary()
	await process_frame
	_check(not main._custom_mode and main._level_index == 0 and main._level_label.text.find("上右下左") != -1, "自定义关卡胜利后回到内置第 1 关")
	_check(main._sok.player == Vector2i(2, 3) and not main._sok.won, "回到内置第 1 关后盘面重置（玩家在 (2,3)：起点即 E）")
	main.queue_free()
	ed.queue_free()
	await process_frame


func _test_main_editor_entry() -> void:
	_remove_file(TMP_LEVELS)
	CustomLevelsScript.save_all([
		{"name": "我的第一关", "rows": LevelsScript.LIST[0]["rows"]},
		{"name": "我的第二关", "rows": LevelsScript.LIST[1]["rows"]},
	], TMP_LEVELS)
	EditorStateScript.has_open = false
	EditorStateScript.open_rows = []
	EditorStateScript.clear_playtest()

	var main: Node = load("res://scenes/main.tscn").instantiate()
	main._custom_levels_path = TMP_LEVELS
	root.add_child(main)
	await process_frame
	await process_frame
	_check(not main._custom_mode and main._level_index == 0, "普通启动进入内置第 1 关")
	_check(main.get("_btn_editor") == null, "顶栏没有「编辑」按钮（改为 Ctrl+P 快捷键）")

	# 选关面板：内置 6 个 + 自定义 2 个
	main._open_level_select()
	await process_frame
	_check(main._overlay_mode == "select", "打开选关面板")
	_check(main._custom_grid.get_child_count() == 2 and not main._custom_empty_label.visible and main._custom_scroll.visible, "选关面板列出 2 个自定义关卡")
	_check(main._custom_grid.get_child(0).text == "1  我的第一关" and main._custom_grid.get_child(1).text == "2  我的第二关", "自定义关卡按钮文字带序号与名称")
	# 关闭面板、选中自定义关卡
	main._close_overlay()
	main._on_custom_level_selected(1)
	await process_frame
	_check(main._custom_mode and main._current_name == "我的第二关" and main._level_label.text == "自定义 · 我的第二关", "选中自定义关卡后以自定义身份载入")
	_check(main._sok.boxes.size() == 2 and main._sok.player == Vector2i(1, 1), "自定义关卡内容正确（= 内置第 2 关：2 个箱子）")
	_check(not main._cleared[1], "载入自定义关卡不影响内置进度")
	# 按 Ctrl+P：把当前自定义关卡当草稿交给编辑器
	var ctrlp := InputEventKey.new()
	ctrlp.keycode = KEY_P
	ctrlp.pressed = true
	ctrlp.ctrl_pressed = true
	main._handle_key(ctrlp)
	_check(EditorStateScript.open_rows == LevelsScript.LIST[1]["rows"] and EditorStateScript.open_name == "我的第二关" and EditorStateScript.open_custom, "Ctrl+P：当前自定义关卡作为草稿交给编辑器")
	_check(EditorStateScript.open_index == main._level_index and EditorStateScript.has_open, "Ctrl+P：记住返回游戏时回到哪一关")
	_check(EditorStateScript.playtest_rows.is_empty(), "Ctrl+P：不会误触发试玩")
	main.queue_free()
	await process_frame

	# 从编辑器点「返回游戏」：重新实例化主场景应恢复进入编辑器前的那一关（自定义）
	var main2: Node = load("res://scenes/main.tscn").instantiate()
	main2._custom_levels_path = TMP_LEVELS
	root.add_child(main2)
	await process_frame
	await process_frame
	_check(main2._custom_mode and main2._current_name == "我的第二关" and main2._level_label.text == "自定义 · 我的第二关", "从编辑器返回游戏：恢复进入编辑器前的自定义关卡")
	_check(main2._sok.boxes.size() == 2 and main2._sok.moves == 0, "恢复的自定义关卡盘面正确")
	main2.queue_free()
	await process_frame

	# 内置关卡点编辑 → 从编辑器返回：恢复内置关卡
	EditorStateScript.set_open_game_level(LevelsScript.LIST[2]["rows"], "一推到底", false, 2)
	var main3: Node = load("res://scenes/main.tscn").instantiate()
	main3._custom_levels_path = TMP_LEVELS
	root.add_child(main3)
	await process_frame
	await process_frame
	_check(not main3._custom_mode and main3._level_index == 2 and main3._level_label.text == "第 3 关 · 一推到底", "从编辑器返回游戏：恢复进入编辑器前的内置关卡")
	main3.queue_free()
	await process_frame

	# 没有自定义关卡时：选关面板显示空状态提示
	_remove_file(TMP_LEVELS)
	EditorStateScript.has_open = false
	var main4: Node = load("res://scenes/main.tscn").instantiate()
	main4._custom_levels_path = TMP_LEVELS
	root.add_child(main4)
	await process_frame
	await process_frame
	main4._open_level_select()
	await process_frame
	_check(main4._custom_grid.get_child_count() == 0 and main4._custom_empty_label.visible and not main4._custom_scroll.visible, "没有自定义关卡时选关面板显示空状态提示")
	main4.queue_free()
	await process_frame


func _wait_frames(n: int) -> void:
	for i in n:
		await process_frame


func _test_scene_switching() -> void:
	_remove_file(TMP_LEVELS)
	EditorStateScript.has_open = false
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.clear_playtest()

	var main: Node = load("res://scenes/main.tscn").instantiate()
	main._custom_levels_path = TMP_LEVELS
	root.add_child(main)
	current_scene = main
	await _wait_frames(2)
	_check(current_scene == main, "端到端：主场景成为 current_scene")

	# 游戏 → 编辑器
	main._open_editor()
	await _wait_frames(4)
	var ed: Node = current_scene
	_check(ed != null and ed != main and ed.has_method("_on_playtest") and ed.has_method("_paint"), "端到端：点「编辑」切换到关卡编辑器场景")
	if ed == null or not ed.has_method("_on_playtest"):
		current_scene = null
		return
	_check(ed.get("_name_edit").text == "上右下左" and ed.get("_cols") == 6 and ed.get("_rows") == 6, "端到端：编辑器带入当前关卡的盘面与名称")
	# 编辑器里清空重画成一个新关卡，点试玩
	ed._new_board(6, 5)
	ed._recalc_layout()
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(3, 2), "box")
	ed._paint(Vector2i(4, 2), "box_goal")
	ed._paint(Vector2i(4, 3), "player_goal")
	ed._name_edit.text = "端到端试玩"
	ed._refresh_ui()
	_check(ed._status_label.text.find("关卡完整") != -1, "端到端：编辑器里新画的关卡结构完整")
	ed._on_playtest()
	await _wait_frames(4)
	var main2: Node = current_scene
	_check(main2 != null and main2 != ed and main2.get("_custom_mode") == true, "端到端：点「试玩」切回游戏并进入自定义关卡模式")
	if main2 == null or not (main2.get("_custom_mode") == true):
		current_scene = null
		return
	_check(String(main2.get("_current_name")) == "端到端试玩" and main2.get("_level_label").text == "自定义 · 端到端试玩", "端到端：试玩关卡名显示为“自定义 · 端到端试玩”")
	_check(main2.get("_sok").player == Vector2i(2, 2) and main2.get("_sok").boxes == ([Vector2i(3, 2)] as Array[Vector2i]), "端到端：试玩盘面与编辑器里画的一致")
	# 试玩通关（右推箱到终点 → 下 → 右踩上玩家终点）→ 不写内置进度（和通关前的记录比较）
	var cleared0_before: bool = bool(main2.get("_cleared")[0])
	var best0_before: int = int(main2.get("_best_moves")[0])
	for d in [SokobanScript.RIGHT, SokobanScript.DOWN, SokobanScript.RIGHT]:
		main2._do_move(d)
		await _settle_main(main2)
	_check(bool(main2.get("_sok").won), "端到端：试玩关能正常通关")
	_check(bool(main2.get("_cleared")[0]) == cleared0_before and int(main2.get("_best_moves")[0]) == best0_before, "端到端：自定义关卡通关不写入内置进度")
	await create_timer(0.8).timeout
	_check(main2.get("_overlay_mode") == "win" and main2.get("_win_sub").text == "自定义关卡 · 端到端试玩", "端到端：试玩关通关弹出胜利面板")
	# 胜利后重来（关掉浮层）再点编辑回编辑器
	main2.call("_on_restart")
	await _wait_frames(2)
	main2.call("_open_editor")
	await _wait_frames(4)
	var ed2: Node = current_scene
	_check(ed2 != null and ed2.has_method("_on_playtest") and ed2.get("_cols") == 6 and ed2.get("_rows") == 5, "端到端：试玩后点「编辑」回到编辑器，盘面还是刚才画的 6 × 5")
	if ed2 != null and ed2.has_method("_on_playtest"):
		_check(ed2.get("_name_edit").text == "端到端试玩" and ed2._to_rows()[2][2] == "@" and ed2._to_rows()[2][3] == "$" and ed2._to_rows()[2][4] == ".", "端到端：编辑器恢复草稿的名称与盘面")
		# 编辑器点返回游戏：恢复进入编辑器前的试玩关
		ed2.call("_on_back")
		await _wait_frames(4)
		var main3: Node = current_scene
		_check(main3 != null and main3.get("_custom_mode") == true and String(main3.get("_current_name")) == "端到端试玩", "端到端：编辑器点「返回游戏」恢复到之前的试玩关")
		if main3 != null:
			main3.queue_free()
	current_scene = null
	await _wait_frames(2)


func _test_editor_door() -> void:
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.has_open = false
	var ed: Node = await _spawn_editor()
	ed._new_board(8, 6)
	ed._recalc_layout()
	_check(ed._tool_buttons.has("door") and ed._tool_buttons.size() == ed.TOOLS.size(), "工具栏有「单向门」工具按钮")
	_check(ed.get("_dir_buttons") == null and ed.get("_dirs") == null and ed.get("_door_dir") == null, "不再有旧的格内门 / 方向按钮状态（单向门不占格子）")
	_check(not ed._door_rev and ed._tip_label.text.find("朝外") != -1 and ed._tip_label.text.find("按 R 反向") != -1, "默认箭头朝外；底栏提示鼠标在格子里靠哪条边就放哪条边、按 R 反向")
	_check(ed._tip_label.text.find("对角线分四块") != -1, "底栏提示：按对角线把格子分成四块决定方向")

	# 1) 对角线分出的四个三角形 → 对应的四条边（方向 = 从格子朝外）
	var cell := Vector2i(3, 2)
	var cen: Vector2 = ed._origin + (Vector2(cell) + Vector2(0.5, 0.5)) * ed._ts
	_check(ed._triangle_dir(cell, cen + Vector2(0.0, -0.38) * ed._ts) == ed.DOOR_UP, "三角形分块：靠上 → 上边")
	_check(ed._triangle_dir(cell, cen + Vector2(0.0, 0.38) * ed._ts) == ed.DOOR_DOWN, "三角形分块：靠下 → 下边")
	_check(ed._triangle_dir(cell, cen + Vector2(-0.38, 0.0) * ed._ts) == ed.DOOR_LEFT, "三角形分块：靠左 → 左边")
	_check(ed._triangle_dir(cell, cen + Vector2(0.38, 0.0) * ed._ts) == ed.DOOR_RIGHT, "三角形分块：靠右 → 右边")
	_check(ed._triangle_dir(cell, cen + Vector2(0.30, 0.30) * ed._ts) == ed.DOOR_RIGHT, "三角形分块：右下角 |dx| >= |dy| → 右边")
	_check(ed._triangle_dir(cell, cen + Vector2(-0.22, 0.36) * ed._ts) == ed.DOOR_DOWN, "三角形分块：偏左下角 |dx| < |dy| → 下边")
	_check(ed._triangle_dir(cell, cen + Vector2(0.0, 0.0)) == ed.DOOR_RIGHT, "三角形分块：正中心归右边")

	# 2) 合法的边：两侧都得是盘面内可走格；外圈 / 贴墙不合法
	_check(ed._door_edge_valid(cell, ed.DOOR_UP) and ed._door_edge_valid(cell, ed.DOOR_DOWN) and ed._door_edge_valid(cell, ed.DOOR_LEFT) and ed._door_edge_valid(cell, ed.DOOR_RIGHT), "内部格的四条边都能放门")
	_check(not ed._door_edge_valid(cell, Vector2i(1, 1)) and not ed._door_edge_valid(cell, Vector2i.ZERO), "非单位方向不合法")
	_check(not ed._door_edge_valid(Vector2i(1, 1), ed.DOOR_UP) and not ed._door_edge_valid(Vector2i(1, 1), ed.DOOR_LEFT), "贴着外圈墙的边不能放门")
	_check(not ed._door_edge_valid(Vector2i(0, 2), ed.DOOR_RIGHT), "外圈墙格上不能放门")
	_check(not ed._place_door(Vector2i(1, 1), ed.DOOR_UP), "往贴墙的边放门失败并提示")
	_check(ed._toast_text.find("两格之间") != -1, "贴墙放门的提示说明要放在两格之间")
	var mid_edge: Vector2 = ed._edge_mid_px(cell, ed.DOOR_RIGHT)
	_check(mid_edge.distance_to(cen + Vector2(0.5, 0.0) * ed._ts) < 0.01, "_edge_mid_px：右边中点 = 格子中心向右半格")

	# 3) 左键按三角形放门：方向朝外；不占格子、不改变格子内容
	ed._paint(cell, "door", false, cen + Vector2(0.4, 0.0) * ed._ts)
	_check(ed._doors.size() == 1 and ed._doors.has(Vector3i(3, 2, SokobanScript.EDGE_VERT)), "鼠标在 (3,2) 右侧三角形 → 门放在 (3,2)-(4,2) 这条竖边上")
	_check(ed._doors[Vector3i(3, 2, SokobanScript.EDGE_VERT)] == SokobanScript.RIGHT, "箭头朝外：从 (3,2) 指向 (4,2)（方向向右）")
	_check(ed._cells[2][3] == ed.KIND_EMPTY and ed._marks[2][3] == ed.MARK_NONE and ed._to_rows()[2][3] == " ", "单向门不占格子：(3,2) 仍然是空地")
	_check(ed._to_doors() == [[3, 2, 0, 1, 0]], "_to_doors 导出 [3,2,0,1,0]")
	# 另外三条边各放一扇（同一格）
	ed._paint(cell, "door", false, cen + Vector2(0.0, -0.4) * ed._ts)
	ed._paint(cell, "door", false, cen + Vector2(0.0, 0.4) * ed._ts)
	ed._paint(cell, "door", false, cen + Vector2(-0.4, 0.0) * ed._ts)
	_check(ed._doors.size() == 4, "同一格四周的四条边可以各放一扇门（共 4 扇）")
	_check(ed._doors[Vector3i(3, 1, SokobanScript.EDGE_HORIZ)] == SokobanScript.UP, "上边：横边 (3,1)-(3,2)，方向向上")
	_check(ed._doors[Vector3i(3, 2, SokobanScript.EDGE_HORIZ)] == SokobanScript.DOWN, "下边：横边 (3,2)-(3,3)，方向向下")
	_check(ed._doors[Vector3i(2, 2, SokobanScript.EDGE_VERT)] == SokobanScript.LEFT, "左边：竖边 (2,2)-(3,2)，方向向左")
	_check(ed._to_doors() == [[3, 1, 1, 0, -1], [2, 2, 0, -1, 0], [3, 2, 0, 1, 0], [3, 2, 1, 0, 1]], "_to_doors 按行、列、先竖边后横边稳定输出")

	# 4) 从相邻格的另一侧放同一条边：覆盖而不是重复
	ed._paint(Vector2i(4, 2), "door", false, ed._origin + (Vector2(4, 2) + Vector2(0.5, 0.5) - Vector2(0.4, 0.0)) * ed._ts)
	_check(ed._doors.size() == 4 and ed._doors[Vector3i(3, 2, SokobanScript.EDGE_VERT)] == SokobanScript.LEFT, "从 (4,2) 左侧三角形放门：同一条边被覆盖，方向改为向左，总数仍是 4")

	# 5) 按 R 反向：箭头朝里（相邻格 → 鼠标所在格）；工具自动切到单向门；按住不放的重复事件不反复切换
	ed._set_tool("wall")
	var rkey := InputEventKey.new()
	rkey.keycode = KEY_R
	rkey.pressed = true
	ed._unhandled_input(rkey)
	_check(ed._tool == "door" and ed._door_rev, "按 R：切到单向门工具并切换为反向（朝里）")
	_check(ed._toast_text.find("朝里") != -1 and ed._tip_label.text.find("当前：朝里") != -1, "按 R 后提示与底栏都显示“朝里”")
	var rkey_echo := InputEventKey.new()
	rkey_echo.keycode = KEY_R
	rkey_echo.pressed = true
	rkey_echo.echo = true
	ed._unhandled_input(rkey_echo)
	_check(ed._door_rev, "按住 R 的重复事件（echo）不会反复切换方向")
	var cen2: Vector2 = ed._origin + (Vector2(2, 2) + Vector2(0.5, 0.5)) * ed._ts
	var cen4: Vector2 = ed._origin + (Vector2(4, 2) + Vector2(0.5, 0.5)) * ed._ts
	ed._paint(Vector2i(2, 2), "door", false, cen2 + Vector2(-0.4, 0.0) * ed._ts)
	_check(ed._doors.get(Vector3i(1, 2, SokobanScript.EDGE_VERT), Vector2i.ZERO) == SokobanScript.RIGHT and ed._doors.size() == 5, "反向放置：鼠标在 (2,2) 左侧三角形 → 门在 (1,2)-(2,2) 边上，箭头朝里（向右，从 (1,2) 跨进 (2,2)）")
	ed._paint(Vector2i(4, 2), "door", false, cen4 + Vector2(-0.4, 0.0) * ed._ts)
	_check(ed._doors.size() == 5 and ed._doors[Vector3i(3, 2, SokobanScript.EDGE_VERT)] == SokobanScript.RIGHT, "反向放置覆盖同一条边上原来朝左的门：总数不变，方向改为朝里（向右）")
	var rkey_up := InputEventKey.new()
	rkey_up.keycode = KEY_R
	rkey_up.pressed = false
	ed._unhandled_input(rkey_up)
	_check(ed._door_rev, "松开 R 不再切换方向")
	ed._unhandled_input(rkey)
	ed._unhandled_input(rkey_up)
	_check(not ed._door_rev and ed._tip_label.text.find("当前：朝外") != -1, "再按一次 R 切回朝外")

	# 6) 悬停位置：_paint 不传 pos 时使用 _hover_pos（与虚化预览用同一套三角形判定）
	ed._hover_pos = cen + Vector2(0.0, -0.4) * ed._ts
	ed._hover_cell = cell
	ed._door_rev = false
	ed._set_tool("door")
	ed._paint(Vector2i(3, 2), "door", false, Vector2.INF)
	_check(ed._doors[Vector3i(3, 1, SokobanScript.EDGE_HORIZ)] == SokobanScript.UP, "不传 pos 时按 _hover_pos 落在上方三角形 → 上边那扇门保持向上")
	ed._hover_pos = cen + Vector2(0.0, 0.4) * ed._ts
	ed._paint(Vector2i(3, 2), "door", false, Vector2.INF)
	_check(ed._doors[Vector3i(3, 2, SokobanScript.EDGE_HORIZ)] == SokobanScript.DOWN, "鼠标移到下方三角形 → 下边那扇门保持向下")
	_check(ed._hover_cell == cell, "悬停格记录不变")

	# 7) 方块类工具不改变已有的门；画墙会清掉贴着这堵墙的门
	ed._paint(Vector2i(5, 2), "box")
	_check(ed._doors.size() == 5 and ed._cells[2][5] == ed.KIND_BOX, "画箱子不影响已有的门")
	ed._paint(Vector2i(3, 1), "wall")
	_check(ed._doors.size() == 4 and not ed._doors.has(Vector3i(3, 1, SokobanScript.EDGE_HORIZ)), "在 (3,1) 画墙：贴墙的上边那扇门被自动清理，其余 4 扇保留")
	ed._paint(Vector2i(3, 2), "wall")
	_check(ed._doors.size() == 1 and ed._doors.has(Vector3i(1, 2, SokobanScript.EDGE_VERT)), "再在 (3,2) 画墙：贴着它的三扇门（左、右、下）全被清理，只剩 (1,2)-(2,2) 那扇")
	ed._paint(Vector2i(3, 1), "floor")
	ed._paint(Vector2i(3, 2), "floor")
	_check(ed._doors.size() == 1, "把墙擦成地板不会凭空多出门")

	# 8) 新开一张盘面：右键按三角形擦门
	ed._new_board(8, 6)
	ed._recalc_layout()
	_check(ed._doors.is_empty(), "新盘面没有门")
	ed._paint(Vector2i(2, 2), "door", false, cen2 + Vector2(0.4, 0.0) * ed._ts)
	ed._paint(Vector2i(2, 2), "door", false, cen2 + Vector2(0.0, -0.4) * ed._ts)
	_check(ed._doors.size() == 2, "放两扇门（右边与上边）")
	ed._paint(Vector2i(2, 2), "door", true, cen2 + Vector2(0.4, 0.0) * ed._ts)
	_check(ed._doors.size() == 1 and not ed._doors.has(Vector3i(2, 2, SokobanScript.EDGE_VERT)) and ed._doors.has(Vector3i(2, 1, SokobanScript.EDGE_HORIZ)), "右键在右侧三角形擦除：只擦掉右边那扇，上边的还在")
	ed._paint(Vector2i(2, 2), "door", true, cen2 + Vector2(0.0, -0.4) * ed._ts)
	_check(ed._doors.is_empty(), "右键在上方三角形擦除：上边那扇也没了")
	_check(not ed._erase_door(Vector2i(2, 2), ed.DOOR_RIGHT), "同一条边没有门时擦除返回 false")

	# 9) 鼠标输入：左键按三角形放门、拖动沿路径连续放门、右键按三角形擦门
	ed._set_tool("door")
	ed._door_rev = true
	# 9a) 左键单击 (2,2) 下方三角形 → 下边朝里（向上）
	var mpd := InputEventMouseButton.new()
	mpd.button_index = MOUSE_BUTTON_LEFT
	mpd.pressed = true
	mpd.position = cen2 + Vector2(0.0, 0.4) * ed._ts
	ed._unhandled_input(mpd)
	var mpu := InputEventMouseButton.new()
	mpu.button_index = MOUSE_BUTTON_LEFT
	mpu.pressed = false
	mpu.position = mpd.position
	ed._unhandled_input(mpu)
	_check(ed._doors.size() == 1 and ed._doors.get(Vector3i(2, 2, SokobanScript.EDGE_HORIZ)) == SokobanScript.UP, "左键点 (2,2) 下方三角形：在 (2,2)-(2,3) 这条横边上放门，R 反向开启 → 箭头朝里（向上）")
	# 9b) 拖动连续放门：从 (2,2) 拖到 (5,2)，朝外 → 一路向右的四条边
	ed._new_board(8, 6)
	ed._recalc_layout()
	ed._door_rev = false
	ed._set_tool("door")
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = ed._origin + (Vector2(2, 2) + Vector2(0.5, 0.5)) * ed._ts
	ed._unhandled_input(down)
	var mv := InputEventMouseMotion.new()
	mv.position = ed._origin + (Vector2(5, 2) + Vector2(0.5, 0.5)) * ed._ts
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	ed._unhandled_input(mv)
	var mup2 := InputEventMouseButton.new()
	mup2.button_index = MOUSE_BUTTON_LEFT
	mup2.pressed = false
	mup2.position = mv.position
	ed._unhandled_input(mup2)
	_check(ed._doors.size() == 4, "拖动连续放门：从 (2,2) 拖到 (5,2) 得到 4 扇门")
	var drag_ok := true
	for cc in range(2, 6):
		if ed._doors.get(Vector3i(cc, 2, SokobanScript.EDGE_VERT), Vector2i.ZERO) != SokobanScript.RIGHT:
			drag_ok = false
	_check(drag_ok, "拖动连续放门：第 2 行 (2,2)-(3,2)…(5,2)-(6,2) 四条竖边都是向右的单向门")
	_check(ed._cells[2][2] == ed.KIND_EMPTY and ed._cells[2][5] == ed.KIND_EMPTY, "连续放门不会改动格内内容")
	# 9c) 右键点 (3,2) 右侧三角形：擦掉 (3,2)-(4,2) 那条边上的门
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	rmb.pressed = true
	rmb.position = ed._origin + (Vector2(3, 2) + Vector2(0.5, 0.5) + Vector2(0.4, 0.0)) * ed._ts
	ed._unhandled_input(rmb)
	var rmb_up := InputEventMouseButton.new()
	rmb_up.button_index = MOUSE_BUTTON_RIGHT
	rmb_up.pressed = false
	rmb_up.position = rmb.position
	ed._unhandled_input(rmb_up)
	_check(ed._doors.size() == 3 and not ed._doors.has(Vector3i(3, 2, SokobanScript.EDGE_VERT)) and ed._doors.has(Vector3i(2, 2, SokobanScript.EDGE_VERT)) and ed._doors.has(Vector3i(4, 2, SokobanScript.EDGE_VERT)), "右键点 (3,2) 右侧三角形：只擦掉 (3,2)-(4,2) 的门，相邻两扇保留")

	# 10) 旧草稿里的格内门字符：读入时迁移成同一格朝箭头方向那条边上的边门，格子恢复为空
	ed._from_rows([
		"########",
		"#@$.   #",
		"# < >  #",
		"#  v   #",
		"# E ^  #",
		"########",
	])
	ed._recalc_layout()
	_check(ed._to_rows() == ["########", "#@$.   #", "#      #", "#      #", "# E    #", "########"], "旧格内门字符读入后格子恢复为空地")
	_check(ed._doors.get(Vector3i(1, 2, SokobanScript.EDGE_VERT), Vector2i.ZERO) == SokobanScript.LEFT, "旧字符 < 迁移为 (1,2)-(2,2) 竖边、朝左")
	_check(ed._doors.get(Vector3i(4, 2, SokobanScript.EDGE_VERT), Vector2i.ZERO) == SokobanScript.RIGHT, "旧字符 > 迁移为 (4,2)-(5,2) 竖边、朝右")
	_check(ed._doors.get(Vector3i(3, 3, SokobanScript.EDGE_HORIZ), Vector2i.ZERO) == SokobanScript.DOWN, "旧字符 v 迁移为 (3,3)-(3,4) 横边、朝下")
	_check(ed._doors.get(Vector3i(4, 3, SokobanScript.EDGE_HORIZ), Vector2i.ZERO) == SokobanScript.UP, "旧字符 ^ 迁移为 (4,4)-(4,3) 横边、朝上")
	_check(ed._doors.size() == 4, "旧字符迁移后正好 4 扇门")
	_check(bool(CustomLevelsScript.validate(ed._to_rows(), ed._to_doors())["ok"]), "迁移后的关卡通过结构校验")

	# 11) 带门的关卡：读入 / 导出往返一致、校验通过
	var rows := ["########", "#@$.   #", "#      #", "#  E   #", "########"]
	var doors := [[2, 2, 0, 1, 0], [3, 2, 1, 0, 1], [4, 2, 0, -1, 0]]
	ed._from_level(rows, doors)
	ed._recalc_layout()
	_check(ed._to_rows() == rows, "带门的关卡读入格子行 → 导出完全一致（门不写进格子行）")
	_check(ed._to_doors() == doors, "带门的关卡读入 → _to_doors 往返一致")
	_check(bool(CustomLevelsScript.validate(rows, doors)["ok"]) and int(CustomLevelsScript.validate(rows, doors)["doors"]) == 3, "带 3 扇门的关卡通过结构校验")
	ed._from_level(rows, [[0, 1, 0, 1, 0], [1, 0, 1, 0, 1], [2, 2, 0, 9, 9]])
	_check(ed._to_doors().is_empty(), "读入时忽略贴墙（(0,1) 是外墙）、越界/格式错误的门")

	# 12) 改变盘面大小：保留门；被压到外圈 / 墙上的门清掉
	ed._from_level(rows, doors)
	ed._recalc_layout()
	ed._resize(10, 7)
	_check(ed._to_doors() == doors, "拉大盘面后 3 扇门原样保留")
	ed._resize(4, 4)
	_check(ed._to_doors().is_empty(), "缩小盘面后落在外圈 / 变成墙的格子上的门被清掉")

	# 13) 试玩：带门的盘面与门列表交给主场景，并真正加载进 Sokoban
	ed._from_level(rows, doors)
	ed._recalc_layout()
	ed._name_edit.text = "单向门测试"
	ed._refresh_ui()
	_check(not ed._btn_play.disabled and not ed._btn_save.disabled, "带单向门的完整关卡可以试玩 / 保存")
	_check(ed._status_label.text.find("关卡完整") != -1, "状态栏对带门的关卡显示“关卡完整，可以试玩 / 保存”")
	ed._on_playtest()
	_check(EditorStateScript.playtest_rows == rows and EditorStateScript.playtest_name == "单向门测试" and EditorStateScript.playtest_doors == doors, "带门的关卡点试玩：盘面、门列表与名称一起交给主场景")
	var test_main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(test_main)
	await process_frame
	await process_frame
	_check(test_main._sok.doors.size() == 3, "试玩进入主场景后 Sokoban 加载了 3 扇边门")
	_check(test_main._sok.door_dir_between(Vector2i(2, 2), Vector2i(3, 2)) == SokobanScript.RIGHT, "试玩盘面：(2,2)-(3,2) 竖边朝右")
	_check(test_main._sok.door_dir_between(Vector2i(4, 2), Vector2i(5, 2)) == SokobanScript.LEFT, "试玩盘面：(4,2)-(5,2) 竖边朝左")
	_check(test_main._sok.door_dir_between(Vector2i(3, 2), Vector2i(3, 3)) == SokobanScript.DOWN, "试玩盘面：(3,2)-(3,3) 横边朝下")
	_check(test_main._current_doors == doors, "主场景记住当前关卡的门列表")
	EditorStateScript.clear_playtest()
	test_main.queue_free()
	await process_frame
	ed.queue_free()
	await process_frame


func _test_editor_mechanisms() -> void:
	var good: Array = ["#####", "#@$.#", "#  E#", "#####"]
	# —— validate：机关校验 ——
	var v_btn_wall: Dictionary = CustomLevelsScript.validate(good, [], [], [[0, 0]], [])
	_check(not bool(v_btn_wall["ok"]) and _has_err(v_btn_wall, "按钮只能放在空地上"), "按钮放在墙上：校验报错")
	var v_gate_wall: Dictionary = CustomLevelsScript.validate(good, [], [], [], [[0, 1]])
	_check(not bool(v_gate_wall["ok"]) and _has_err(v_gate_wall, "门只能放在空地格上"), "门放在墙上：校验报错")
	var v_same: Dictionary = CustomLevelsScript.validate(good, [], [], [[2, 2]], [[2, 2]])
	_check(not bool(v_same["ok"]) and _has_err(v_same, "不能既是按钮又是门"), "同一格不能既是按钮又是门")
	var v_dup_btn: Dictionary = CustomLevelsScript.validate(good, [], [], [[2, 2], [2, 2]], [])
	_check(not bool(v_dup_btn["ok"]) and _has_err(v_dup_btn, "不止一个按钮"), "同一格重复放按钮：校验报错")
	var v_oob_btn: Dictionary = CustomLevelsScript.validate(good, [], [], [[9, 9]], [])
	_check(not bool(v_oob_btn["ok"]) and _has_err(v_oob_btn, "超出盘面"), "按钮超出盘面：校验报错")
	var v_bad_wire: Dictionary = CustomLevelsScript.validate(good, [], [[0, 0, 3, 1]], [], [])
	_check(not bool(v_bad_wire["ok"]) and _has_err(v_bad_wire, "电线数据格式不对"), "非水平 / 竖直 / 45° 的电线：校验报错")
	var v_oob_wire: Dictionary = CustomLevelsScript.validate(good, [], [[0, 0, 12, 0]], [], [])
	_check(not bool(v_oob_wire["ok"]) and _has_err(v_oob_wire, "电线超出盘面范围"), "电线端点超出盘面格点：校验报错")
	var v_gate_box: Dictionary = CustomLevelsScript.validate(good, [], [], [], [[2, 1]])
	_check(not bool(v_gate_box["ok"]) and _has_err(v_gate_box, "门只能放在空的地板格上"), "门压在箱子上：校验报错")
	var v_gate_goal: Dictionary = CustomLevelsScript.validate(good, [], [], [], [[3, 1]])
	_check(not bool(v_gate_goal["ok"]) and _has_err(v_gate_goal, "门只能放在空的地板格上"), "门压在箱子终点上：校验报错")
	var v_gate_player: Dictionary = CustomLevelsScript.validate(good, [], [], [], [[1, 1]])
	_check(not bool(v_gate_player["ok"]) and _has_err(v_gate_player, "门只能放在空的地板格上"), "门压在玩家起点上：校验报错")
	var v_btn_on_item: Dictionary = CustomLevelsScript.validate(good, [], [], [[1, 1]], [])
	_check(bool(v_btn_on_item["ok"]) and int(v_btn_on_item["buttons"]) == 1, "按钮（地毯类）可以放在玩家起点所在格上")
	var rows_e: Array = ["#####", "#e$ #", "# . #", "#   #", "#####"]
	var v_e: Dictionary = CustomLevelsScript.validate(rows_e)
	_check(bool(v_e["ok"]) and int(v_e["player"]) == 1 and int(v_e["player_goals"]) == 1 and int(v_e["boxes"]) == 1 and int(v_e["goals"]) == 1, "字符 e 校验：玩家在玩家终点上，算 1 个玩家起点 + 1 个玩家终点")
	var rows_b: Array = ["#####", "# b.#", "# @ #", "#   #", "#####"]
	var v_b: Dictionary = CustomLevelsScript.validate(rows_b)
	_check(bool(v_b["ok"]) and int(v_b["player"]) == 1 and int(v_b["player_goals"]) == 1 and int(v_b["boxes"]) == 1 and int(v_b["goals"]) == 1, "字符 b 校验：箱子压在玩家终点上，算 1 个箱子 + 1 个玩家终点")
	var v_ok: Dictionary = CustomLevelsScript.validate(good, [], [[3, 5, 5, 5]], [[2, 2]], [[1, 2]])
	_check(bool(v_ok["ok"]) and int(v_ok["wires"]) == 2 and int(v_ok["buttons"]) == 1 and int(v_ok["gates"]) == 1, "合法机关：validate 通过并统计电线单位段 / 按钮 / 门数量")

	# —— 存储往返：upsert / load_all / 复制文本 ——
	_remove_file(TMP_LEVELS)
	var up: Dictionary = CustomLevelsScript.upsert("机关关", good, [], TMP_LEVELS, [[5, 5, 7, 3]], [[2, 2]], [[3, 1]])
	_check(bool(up["ok"]) and int(up["count"]) == 1, "带机关的关卡可保存")
	var all: Array = CustomLevelsScript.load_all(TMP_LEVELS)
	var item: Dictionary = all[0]
	_check(item["wires"] == ([[5, 5, 6, 4], [6, 4, 7, 3]] as Array), "存档里的斜电线拆成 2 根斜向单位线段")
	_check(item["buttons"] == ([[2, 2]] as Array) and item["gates"] == ([[3, 1]] as Array), "存档保留按钮 (2,2) 与门 (3,1)")
	var txt: String = CustomLevelsScript.rows_to_text(good, [], [[5, 5, 7, 3]], [[2, 2]], [[3, 1]])
	_check(txt.find(CustomLevelsScript.BUTTON_SECTION) != -1 and txt.find(CustomLevelsScript.GATE_SECTION) != -1 and txt.find(CustomLevelsScript.WIRE_SECTION) != -1, "复制文本包含按钮 / 门 / 电线段")
	_check(txt.find("\n2,2\n") != -1 and txt.find("\n3,1\n") != -1, "复制文本写出按钮与门的格子坐标")
	_check(txt.find("5,5 -> 6,4") != -1 and txt.find("6,4 -> 7,3") != -1, "复制文本按单位线段写出电线端点")

	# —— 编辑器：按钮 / 门工具 ——
	EditorStateScript.has_open = false
	EditorStateScript.open_rows = []
	EditorStateScript.open_name = ""
	EditorStateScript.clear_playtest()
	var ed: Node = await _spawn_editor()
	ed._new_board(9, 7)
	ed._recalc_layout()
	var tools: Array = Array(ed.TOOLS)
	_check(tools.has("button") and tools.has("gate") and tools.has("wire"), "工具栏新增按钮 / 门 / 电线三个工具")
	ed._set_tool("button")
	ed._paint(Vector2i(2, 2), "button")
	_check(ed._buttons.has(Vector2i(2, 2)) and not ed._gates.has(Vector2i(2, 2)), "按钮工具：在空地上放下按钮")
	ed._set_tool("gate")
	ed._paint(Vector2i(3, 2), "gate")
	_check(ed._gates.has(Vector2i(3, 2)) and ed._to_gates() == ([[3, 2]] as Array), "门工具：在空地上放下门")
	ed._paint(Vector2i(2, 2), "gate")
	_check(not ed._gates.has(Vector2i(2, 2)) and ed._buttons.has(Vector2i(2, 2)), "门只能放在空地板格上：按钮格上的门被拒绝，按钮保留")
	# 门是阻挡实体：只能放在空地板格上，也不能在门格上再放别的东西
	ed._paint(Vector2i(5, 2), "box")
	ed._paint(Vector2i(5, 2), "gate")
	_check(not ed._gates.has(Vector2i(5, 2)) and ed._cells[2][5] == ed.KIND_BOX, "门不能压在箱子上（箱子保留）")
	ed._paint(Vector2i(5, 2), "box_goal")
	ed._paint(Vector2i(5, 2), "gate")
	_check(not ed._gates.has(Vector2i(5, 2)) and ed._marks[2][5] == ed.MARK_BOX_GOAL, "门不能压在箱子终点上（终点保留）")
	ed._paint(Vector2i(4, 2), "player")
	ed._paint(Vector2i(4, 2), "gate")
	_check(not ed._gates.has(Vector2i(4, 2)) and ed._cells[2][4] == ed.KIND_PLAYER, "门不能压在玩家上（玩家保留）")
	# 门格上也不能再放东西（此时 (3,2) 已有一扇门）
	ed._paint(Vector2i(3, 2), "box")
	ed._paint(Vector2i(3, 2), "box_goal")
	ed._paint(Vector2i(3, 2), "player_goal")
	ed._paint(Vector2i(3, 2), "button")
	_check(ed._gates.has(Vector2i(3, 2)) and ed._cells[2][3] == ed.KIND_EMPTY and ed._marks[2][3] == ed.MARK_NONE and not ed._buttons.has(Vector2i(3, 2)), "门格上不能放箱子 / 终点 / 按钮")
	ed._paint(Vector2i(3, 2), "gate", true)
	_check(not ed._gates.has(Vector2i(3, 2)) and ed._buttons.has(Vector2i(2, 2)), "右键擦掉门，不影响格子本身和别处的按钮")
	ed._paint(Vector2i(4, 2), "", true)
	ed._paint(Vector2i(5, 2), "", true)
	ed._paint(Vector2i(0, 0), "button")
	_check(not ed._buttons.has(Vector2i(0, 0)), "外墙格不能放按钮")
	ed._set_tool("button")
	ed._paint(Vector2i(4, 2), "button")
	ed._paint(Vector2i(4, 2), "button", true)
	_check(not ed._buttons.has(Vector2i(4, 2)), "右键擦掉按钮")
	ed._set_tool("gate")
	ed._paint(Vector2i(3, 2), "gate")
	ed._paint(Vector2i(3, 2), "gate", true)
	_check(not ed._gates.has(Vector2i(3, 2)), "右键擦掉门，不影响格子本身")

	# 地毯 + 物品的叠加：e / b 字符在编辑器里解析 / 导出往返一致，试玩时按规则生效
	var e_rows: Array = ["#####", "#e$ #", "# . #", "#   #", "#####"]
	ed._from_level(e_rows)
	_check(ed._to_rows() == e_rows, "字符 e 解析再导出往返一致")
	_check(ed._cells[1][1] == ed.KIND_PLAYER and ed._marks[1][1] == ed.MARK_PLAYER_GOAL, "字符 e 解析为玩家起点站在玩家终点上")
	var b_rows: Array = ["#####", "# b.#", "# @ #", "#   #", "#####"]
	ed._from_level(b_rows)
	_check(ed._to_rows() == b_rows, "字符 b 解析再导出往返一致")
	_check(ed._cells[1][2] == ed.KIND_BOX and ed._marks[1][2] == ed.MARK_PLAYER_GOAL, "字符 b 解析为箱子压在玩家终点上")
	# 门压在箱子 / 终点上的旧数据：清理时把门挤掉，保留物品与终点
	var gate_bad_rows: Array = ["#####", "#@$.#", "#  E#", "#####"]
	ed._from_level(gate_bad_rows, [], [], [], [[2, 1], [3, 1]])
	_check(ed._gates.is_empty() and ed._to_rows() == gate_bad_rows, "载入时门压在箱子 / 终点上：非法门被清理，格子不变")

	# —— 编辑器：电线拖画、吸附、45° 约束、右键擦除 ——
	ed._new_board(9, 7)
	ed._recalc_layout()
	ed._set_tool("wire")
	var p_from: Vector2 = ed._lat_to_px(Vector2i(5, 5))
	var p_to: Vector2 = ed._lat_to_px(Vector2i(13, 5)) + Vector2(0.0, ed._ts * 0.18)
	var dn := InputEventMouseButton.new()
	dn.button_index = MOUSE_BUTTON_LEFT
	dn.pressed = true
	dn.position = p_from
	ed._unhandled_input(dn)
	_check(ed._wire_drawing and ed._wire_from == Vector2i(5, 5), "电线工具：左键按下从最近格点开始")
	var mm := InputEventMouseMotion.new()
	mm.position = p_to
	ed._unhandled_input(mm)
	_check(ed._wire_to == Vector2i(13, 5), "拖动时吸附成水平格点（忽略 0.18 格偏移）")
	var up_ev := InputEventMouseButton.new()
	up_ev.button_index = MOUSE_BUTTON_LEFT
	up_ev.pressed = false
	up_ev.position = p_to
	ed._unhandled_input(up_ev)
	_check(not ed._wire_drawing and ed._wires.size() == 8, "松开后一条 8 段的水平电线写进 _wires")
	_check(ed._wires.has(Vector4i(6, 5, 7, 5)) and ed._wires.has(Vector4i(12, 5, 13, 5)), "电线单位线段按格点坐标记录")
	_check(ed._wire_snap_end(Vector2i(5, 5), ed._lat_to_px(Vector2i(5, 5))) == Vector2i(5, 5), "几乎没拖动时终点吸附回起点")
	_check(ed._wire_snap_end(Vector2i(5, 5), ed._lat_to_px(Vector2i(9, 8))) == Vector2i(9, 9), "斜向拖动吸附到最近的 45° 格点")
	# 再来一条 45° 斜线：从 (2,2) 中心 (5,5) 到 (4,4) 中心 (9,9)
	var dn2 := InputEventMouseButton.new()
	dn2.button_index = MOUSE_BUTTON_LEFT
	dn2.pressed = true
	dn2.position = ed._lat_to_px(Vector2i(5, 5))
	ed._unhandled_input(dn2)
	var mm2 := InputEventMouseMotion.new()
	mm2.position = ed._lat_to_px(Vector2i(9, 9)) + Vector2(-ed._ts * 0.12, ed._ts * 0.12)
	ed._unhandled_input(mm2)
	_check(ed._wire_to == Vector2i(9, 9), "斜向拖动吸附到 45° 格点 (9,9)")
	var up2 := InputEventMouseButton.new()
	up2.button_index = MOUSE_BUTTON_LEFT
	up2.pressed = false
	up2.position = mm2.position
	ed._unhandled_input(up2)
	_check(ed._wires.size() == 12 and ed._wires.has(Vector4i(5, 5, 6, 6)) and ed._wires.has(Vector4i(8, 8, 9, 9)), "45° 斜线拆成 4 根斜向单位线段（共 12 段）")
	# 右键点线段中点擦掉最近的一根单位线段
	ed._set_tool("wire")
	var seg_mid: Vector2 = ed._lat_to_px(Vector2i(10, 5)) + Vector2(0.5, 0.0) * (ed._ts * 0.5)
	var rb := InputEventMouseButton.new()
	rb.button_index = MOUSE_BUTTON_RIGHT
	rb.pressed = true
	rb.position = seg_mid
	ed._unhandled_input(rb)
	_check(ed._wires.size() == 11 and not ed._wires.has(Vector4i(10, 5, 11, 5)), "右键擦掉离鼠标最近的一根单位电线")
	_check(ed._wires.has(Vector4i(9, 5, 10, 5)) and ed._wires.has(Vector4i(11, 5, 12, 5)), "只擦掉点中的那一段，其余线段保留")
	var rb_up := InputEventMouseButton.new()
	rb_up.button_index = MOUSE_BUTTON_RIGHT
	rb_up.pressed = false
	rb_up.position = seg_mid
	ed._unhandled_input(rb_up)
	_check(not ed._wire_erasing, "松开右键结束电线擦除")

	# —— 编辑器：盘面平移时机关一起跟随（左/上加一列一行） ——
	ed._new_board(9, 7)
	ed._recalc_layout()
	ed._set_tool("button")
	ed._paint(Vector2i(2, 2), "button")
	ed._set_tool("gate")
	ed._paint(Vector2i(3, 2), "gate")
	ed._set_tool("wire")
	var wdn := InputEventMouseButton.new()
	wdn.button_index = MOUSE_BUTTON_LEFT
	wdn.pressed = true
	wdn.position = ed._lat_to_px(Vector2i(5, 5))
	ed._unhandled_input(wdn)
	var wmm := InputEventMouseMotion.new()
	wmm.position = ed._lat_to_px(Vector2i(7, 5))
	ed._unhandled_input(wmm)
	var wup := InputEventMouseButton.new()
	wup.button_index = MOUSE_BUTTON_LEFT
	wup.pressed = false
	wup.position = ed._lat_to_px(Vector2i(7, 5))
	ed._unhandled_input(wup)
	_check(ed._wires.size() == 2, "按钮 (2,2) 到门 (3,2) 之间画了 2 段电线")
	ed._resize(10, 8, true, true)
	_check(ed._buttons.has(Vector2i(3, 3)) and ed._gates.has(Vector2i(4, 3)), "左 / 上加一列一行：按钮与门一起平移 +1 格")
	_check(ed._wires.has(Vector4i(7, 7, 8, 7)) and ed._wires.has(Vector4i(8, 7, 9, 7)), "电线按格点坐标随盘面平移 +2 半格")

	# —— 编辑器试玩：机关列表一起交给主场景，并由 Sokoban 加载 ——
	var mech_rows: Array = ["#######", "#@$ . #", "#  E  #", "#######"]
	var mech_wires: Array = [[7, 5, 8, 5], [8, 5, 9, 5]]
	var mech_buttons: Array = [[3, 2]]
	var mech_gates: Array = [[4, 2]]
	ed._from_level(mech_rows, [], mech_wires, mech_buttons, mech_gates)
	ed._recalc_layout()
	_check(ed._to_wires() == mech_wires and ed._to_buttons() == mech_buttons and ed._to_gates() == mech_gates, "_from_level / _to_* 机关往返一致")
	ed._name_edit.text = "机关试玩关"
	ed._refresh_ui()
	_check(not ed._btn_play.disabled and not ed._btn_save.disabled, "带机关的完整关卡可以试玩 / 保存")
	ed._on_playtest()
	_check(EditorStateScript.playtest_wires == mech_wires and EditorStateScript.playtest_buttons == mech_buttons and EditorStateScript.playtest_gates == mech_gates, "带机关的关卡点试玩：电线 / 按钮 / 门列表与盘面一起交给主场景")
	var test_main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(test_main)
	await process_frame
	await process_frame
	_check(test_main._sok.buttons.has(Vector2i(3, 2)) and test_main._sok.gates.has(Vector2i(4, 2)) and test_main._sok.wires.size() == 2, "试玩进入主场景后 Sokoban 加载了按钮 / 门 / 电线")
	_check(test_main._current_wires == mech_wires and test_main._current_buttons == mech_buttons and test_main._current_gates == mech_gates, "主场景记住当前关卡的电线 / 按钮 / 门列表")
	# 把它带回编辑器（open_* 透传）
	EditorStateScript.set_open_game_level(test_main._current_rows, test_main._current_name, true, 0, test_main._current_doors, test_main._current_wires, test_main._current_buttons, test_main._current_gates)
	_check(EditorStateScript.open_wires == mech_wires and EditorStateScript.open_buttons == mech_buttons and EditorStateScript.open_gates == mech_gates, "返回编辑器时机关列表随 open_* 一起带回")
	EditorStateScript.clear_playtest()
	EditorStateScript.has_open = false
	test_main.queue_free()
	ed.queue_free()
	await process_frame
