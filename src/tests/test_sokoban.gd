extends SceneTree
## 无头自动化测试：godot --headless --path game -s res://tests/test_sokoban.gd
## 覆盖：关卡数据、全部关卡参考解法、基础规则、撤销/重做、重置、主场景冒烟。

const SokobanScript := preload("res://scripts/sokoban.gd")
const LevelsScript := preload("res://scripts/levels.gd")

# 每关参考解法（方向 U/D/L/R）。基础关普通推法可解；
# 需要时间回溯 / 单向门的关卡这里留空（标准走法由设计者确定）。
const SOLUTIONS: Array[String] = [
	"URDL",
	"RDRRDDLURD",
	"RRRRLL",
	"",
	"",
	"",
	"",
	"",
	"",
	"",
	"",
	"",
]

# 纯逻辑测试用的临时地图（和正式关卡无关）
const UNDO_TEST_ROWS: Array = [
	"#########",
	"#       #",
	"#  @    #",
	"#       #",
	"#########",
]
const UNDO_TEST_MOVES := "RRRULLLDRRRU"

# 时间回溯机制测试用的固定地图（8×6，玩家(2,2)、箱子(3,2)(3,3)、终点(4,2)(4,3)、E(6,4)）。
# 独立于正式关卡，保证 _test_time_flow 的坐标断言不随关卡表改动而失效。
const TIMEFLOW_TEST_ROWS: Array = [
	"########",
	"#      #",
	"# @$.  #",
	"#  $.  #",
	"#     E#",
	"########",
]

# 旧版第 1 关盘面（7×5，玩家 (2,2)、箱子 (3,2)、箱子终点 (4,2)、玩家终点 E (6,2)）。
# 主场景的时间回溯 / 旧我测试依赖这张固定地图的坐标，独立于正式关卡表，避免关卡改版时连带失效。
const LEGACY_L1_ROWS: Array = [
	"#######",
	"#    E#",
	"# @$. #",
	"#     #",
	"#######",
]

var _fails: int = 0
var _checks: int = 0


func _initialize() -> void:
	_run()


func _check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		push_error("FAIL: " + msg)
		print("  FAIL: " + msg)


func _dir_from_char(ch: String) -> Vector2i:
	match ch:
		"U":
			return Vector2i(0, -1)
		"D":
			return Vector2i(0, 1)
		"L":
			return Vector2i(-1, 0)
		"R":
			return Vector2i(1, 0)
	return Vector2i.ZERO


## 比较两组格子是否相同（忽略顺序，箱子数组的顺序取决于地图解析顺序）。
func _cells_eq(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	var sa: Array = []
	for v in a:
		sa.append("%d,%d" % [v.x, v.y])
	var sb: Array = []
	for v in b:
		sb.append("%d,%d" % [v.x, v.y])
	sa.sort()
	sb.sort()
	return str(sa) == str(sb)


func _has_err(v: Dictionary, sub: String) -> bool:
	for e in (v["errors"] as Array):
		if String(e).find(sub) != -1:
			return true
	return false


func _run() -> void:
	print("== 1. 关卡数据 ==")
	_test_level_data()
	print("== 2. 参考解法通关 ==")
	_test_solutions()
	print("== 3. 基础规则 ==")
	_test_rules()
	print("== 4. 撤销 / 重做 ==")
	_test_undo()
	print("== 5. 重置 ==")
	_test_restart()
	print("== 6. 主场景冒烟 ==")
	await _test_scene()
	print("== 7. 推箱动画状态 ==")
	await _test_box_anim_reset()
	print("== 8. 历史树 ==")
	_test_history_tree()
	print("== 9. 强制推动规则 ==")
	_test_push_chain()
	print("== 10. 时间回溯与旧我（落后的影子 / 到回溯点分叉）流程 ==")
	await _test_time_flow()
	print("== 11. 教学悬浮窗：关卡下面不显示提示，教学关弹出悬浮窗 ==")
	await _test_tutorial_hints()
	print("== 12. 存档版本：关卡结构调整后旧进度作废 ==")
	await _test_save_migration()
	print("== 13. 空格键确认：回溯确认 / 胜利面板 / 教学悬浮窗 ==")
	await _test_space_confirm()
	print("== 14. 单向门（格子边界上的边门）：只能顺着箭头方向跨过那条边，反向相当于墙 ==")
	_test_one_way_door()
	print("== 15. 时间之树视图：X 进入 / 拖动缩放 / 点击选光标 / 确认后自动回主视角 ==")
	await _test_tree_view()
	print("== 16. 连续回溯 + 分叉堆叠：旧我落后 lag 步、出生门控、越走越多 ==")
	await _test_ghost_birth_gate()
	print("== 17. 关卡回归：第 7 关 / 第 9 关的解在分叉旧我模型下仍能通关 ==")
	await _test_level_flow_regression()
	print("== 18. 机关：按钮 / 电线 / 门 ==")
	await _test_mechanisms()
	print("---- 共 %d 项检查，失败 %d 项 ----" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)


func _test_level_data() -> void:
	_check(LevelsScript.LIST.size() == 12, "应有 12 关")
	_check(SOLUTIONS.size() == LevelsScript.LIST.size(), "参考解法数量应与关卡数一致")
	_check(LevelsScript.LIST[0]["name"] == "上右下左" and LevelsScript.LIST[1]["name"] == "以下犯上" and LevelsScript.LIST[2]["name"] == "一推到底", "前三关是基础教学：上右下左、以下犯上、一推到底")
	_check(LevelsScript.LIST[3]["name"] == "无解谜题", "第 4 关是“无解谜题”")
	_check(LevelsScript.LIST[4]["name"] == "因果效应" and LevelsScript.LIST[5]["name"] == "不早不晚", "第 5、6 关：因果效应、不早不晚")
	_check(LevelsScript.LIST[6]["name"] == "有去无回", "第 7 关是“有去无回”")
	_check(LevelsScript.LIST[7]["name"] == "脉冲星阵", "第 8 关是“脉冲星阵”")
	_check(LevelsScript.LIST[8]["name"] == "同步执行", "第 9 关是“同步执行”")
	_check(LevelsScript.LIST[9]["name"] == "按钮与门", "第 10 关是“按钮与门”")
	_check(LevelsScript.LIST[10]["name"] == "似曾相识", "第 11 关是“似曾相识”")
	_check(LevelsScript.LIST[11]["name"] == "双人舞会", "第 12 关是“双人舞会”")
	for i in LevelsScript.LIST.size():
		var rows: Array = LevelsScript.LIST[i]["rows"]
		var doors: Array = LevelsScript.LIST[i].get("doors", [])
		var wires: Array = LevelsScript.LIST[i].get("wires", [])
		var buttons: Array = LevelsScript.LIST[i].get("buttons", [])
		var gates: Array = LevelsScript.LIST[i].get("gates", [])
		var s: Sokoban = SokobanScript.new()
		s.load_level(rows, doors, wires, buttons, gates)
		var tag := "L%d(%s)" % [i + 1, LevelsScript.LIST[i]["name"]]
		_check(s.width > 0 and s.height == rows.size(), tag + " 尺寸解析")
		_check(s.box_count() >= 1, tag + " 至少一个箱子")
		_check(s.box_count() == s.goal_count(), tag + " 箱子数=目标点数 (%d vs %d)" % [s.box_count(), s.goal_count()])
		_check(s.player_goal_count() == 1, tag + " 恰有一个玩家终点")
		_check(not s.is_wall(s.player), tag + " 玩家不在墙里")
		_check(s.box_index_at(s.player) == -1, tag + " 玩家不与箱子重叠")
		_check(not s.won, tag + " 初始不应通关")
		_check(s.doors.size() == doors.size(), tag + " 单向门全部有效 (%d/%d)" % [s.doors.size(), doors.size()])
		for b in s.boxes:
			_check(not s.is_wall(b), tag + " 箱子不在墙里")
		for g in s.goals.keys():
			_check(not s.is_wall(g), tag + " 目标点不在墙里")
		for pg in s.player_goals.keys():
			# 玩家终点是地毯类：上面可以是空地、玩家起点（e），也可以是箱子（b）
			_check(not s.is_wall(pg), tag + " 玩家终点不在墙里")
	# 第 7 关：11×5，玩家在左侧 (1,2)，两扇朝右的单向门把中行隔成三段，箱子夹在门与柱子之间
	var l7: Array = LevelsScript.LIST[6]["rows"]
	_check(l7.size() == 5 and String(l7[0]).length() == 11, "第 7 关是 11 列 × 5 行盘面")
	var l7s: Sokoban = SokobanScript.new()
	l7s.load_level(l7, LevelsScript.LIST[6]["doors"])
	_check(l7s.doors.size() == 2 and l7s.player == Vector2i(1, 2), "第 7 关：玩家在 (1,2)，两扇朝右的单向门")
	_check(l7s.is_player_goal(Vector2i(8, 2)), "第 7 关：玩家终点 E 在 (8,2)")
	_check(l7s.box_count() == 2 and l7s.goal_count() == 2, "第 7 关：两只箱子、两个箱子终点")
	_check(l7s.door_dir_on_edge(Vector3i(3, 2, 0)) == Vector2i(1, 0) and l7s.door_dir_on_edge(Vector3i(6, 2, 0)) == Vector2i(1, 0), "第 7 关：两扇门分别在 (3,2)-(4,2)、(6,2)-(7,2) 竖边、朝右")
	# 第 8 关：6×6，中心对称，无门
	var l8: Array = LevelsScript.LIST[7]["rows"]
	_check(l8.size() == 6 and String(l8[0]).length() == 6, "第 8 关是 6×6 盘面")
	var l8s: Sokoban = SokobanScript.new()
	l8s.load_level(l8, LevelsScript.LIST[7].get("doors", []))
	_check(l8s.box_count() == l8s.goal_count() and l8s.box_count() >= 1, "第 8 关：箱子数与箱子终点数一致")
	_check(l8s.doors.is_empty(), "第 8 关：没有单向门")
	# 第 9 关：7×7，中间 3×3 的四条边中点各一只箱子、四角各一个终点，八扇朝内单向门
	var l9: Array = LevelsScript.LIST[8]["rows"]
	_check(l9.size() == 7 and String(l9[0]).length() == 7, "第 9 关是 7×7 盘面")
	var l9s: Sokoban = SokobanScript.new()
	l9s.load_level(l9, LevelsScript.LIST[8]["doors"])
	_check(l9s.box_count() == 4 and l9s.goal_count() == 4, "第 9 关：四只箱子、四个箱子终点")
	_check(l9s.doors.size() == 8, "第 9 关：八扇朝内的单向门")
	_check(l9s.player == Vector2i(3, 1) and l9s.is_player_goal(Vector2i(3, 5)), "第 9 关：玩家在顶部中间 (3,1)，玩家终点 E 在底部中间 (3,5)")
	# 第 10、11 关：同一个 9×5 盘面与按钮 / 电线 / 门机关，只有 (3,2) 的箱子 *(10) 与空地(11) 不同
	for li in [9, 10]:
		var lv: Dictionary = LevelsScript.LIST[li]
		var tag := "第 %d 关" % (li + 1)
		var lr: Array = lv["rows"]
		_check(lr.size() == 5 and String(lr[0]).length() == 9, tag + "是 9 列 × 5 行盘面")
		var ls: Sokoban = SokobanScript.new()
		ls.load_level(lr, lv.get("doors", []), lv["wires"], lv["buttons"], lv["gates"])
		_check(ls.buttons.size() == 1 and ls.buttons.has(Vector2i(2, 2)), tag + "：按钮在 (2,2)")
		_check(ls.gates.size() == 2 and ls.gates.has(Vector2i(5, 1)) and ls.gates.has(Vector2i(5, 3)), tag + "：门在 (5,1) 与 (5,3)")
		_check(ls.wires.size() == 8, tag + "：8 根单位电线")
		_check(ls.player == Vector2i(2, 2) and ls.is_player_goal(Vector2i(7, 3)), tag + "：玩家起点 (2,2) 正踩按钮，玩家终点 E 在 (7,3)")
		_check(ls.box_count() == ls.goal_count() and ls.boxes.has(Vector2i(6, 1)) and ls.goals.has(Vector2i(7, 1)), tag + "：箱子 (6,1)、箱子终点 (7,1)")
		if li == 9:
			_check(ls.box_count() == 2 and ls.boxes.has(Vector2i(3, 2)) and ls.is_goal(Vector2i(3, 2)), tag + "：(3,2) 是压在箱子终点上的箱子（共 2 箱 2 终点）")
		else:
			_check(ls.box_count() == 1 and ls.box_index_at(Vector2i(3, 2)) == -1, tag + "：(3,2) 是空地（只有 1 箱 1 终点）")
		_check(bool(ls.button_down.get(Vector2i(2, 2), false)), tag + "：开局玩家站在按钮上，按钮被踩下")
		_check(bool(ls.gate_open.get(Vector2i(5, 1), false)) and bool(ls.gate_open.get(Vector2i(5, 3), false)), tag + "：两扇门都通过电线连到按钮，开局打开")
		_check(ls.supply_path(Vector2i(5, 1)).size() == 7 and ls.supply_path(Vector2i(5, 3)).size() == 7, tag + "：两扇门到按钮的供电路径各经过 7 个格点")
	# 第 12 关：8×6，玩家 (3,2) 与箱子 (5,2)，按钮 (2,2)，三扇门 (2,4)(3,4)(4,4) 堵住右侧
	var l12: Dictionary = LevelsScript.LIST[11]
	var l12r: Array = l12["rows"]
	_check(l12r.size() == 6 and String(l12r[0]).length() == 8, "第 12 关是 8 列 × 6 行盘面")
	var l12s: Sokoban = SokobanScript.new()
	l12s.load_level(l12r, l12.get("doors", []), l12["wires"], l12["buttons"], l12["gates"])
	_check(l12s.buttons.size() == 1 and l12s.buttons.has(Vector2i(2, 2)), "第 12 关：按钮在 (2,2)")
	_check(l12s.gates.size() == 3 and l12s.gates.has(Vector2i(2, 4)) and l12s.gates.has(Vector2i(3, 4)) and l12s.gates.has(Vector2i(4, 4)), "第 12 关：门在 (2,4)、(3,4)、(4,4)")
	_check(l12s.wires.size() == 8, "第 12 关：8 根单位电线")
	_check(l12s.player == Vector2i(3, 2) and l12s.boxes == ([Vector2i(5, 2)] as Array[Vector2i]), "第 12 关：玩家起点 (3,2)，箱子在 (5,2)")
	_check(l12s.is_player_goal(Vector2i(5, 4)) and l12s.is_goal(Vector2i(6, 4)) and l12s.goal_count() == 1, "第 12 关：玩家终点 E 在 (5,4)，箱子终点在 (6,4)")
	_check(not bool(l12s.button_down.get(Vector2i(2, 2), false)), "第 12 关：开局按钮无人踩下")
	_check(not bool(l12s.gate_open.get(Vector2i(2, 4), false)) and not bool(l12s.gate_open.get(Vector2i(3, 4), false)) and not bool(l12s.gate_open.get(Vector2i(4, 4), false)), "第 12 关：三扇门开局都关着")
	var l12_pressed: Dictionary = {Vector2i(2, 2): true}
	_check(l12s.supply_path(Vector2i(2, 4), l12_pressed).size() == 5 and l12s.supply_path(Vector2i(3, 4), l12_pressed).size() == 7 and l12s.supply_path(Vector2i(4, 4), l12_pressed).size() == 9, "第 12 关：按钮被踩下时，三扇门到按钮的供电路径分别经过 5 / 7 / 9 个格点")


func _test_solutions() -> void:
	for i in LevelsScript.LIST.size():
		var rows: Array = LevelsScript.LIST[i]["rows"]
		var doors: Array = LevelsScript.LIST[i].get("doors", [])
		var s: Sokoban = SokobanScript.new()
		s.load_level(rows, doors)
		var solution: String = SOLUTIONS[i]
		if solution == "":
			print("  L%d %s: 未提供参考解法（跳过解法校验）" % [i + 1, LevelsScript.LIST[i]["name"]])
			continue
		var ok := true
		for step in solution.length():
			var res: Dictionary = s.try_move(_dir_from_char(solution[step]))
			if not res["moved"]:
				ok = false
				_check(false, "L%d 解法第 %d 步(%s)被挡住" % [i + 1, step + 1, solution[step]])
				break
		_check(ok, "L%d 参考解法全程合法" % (i + 1))
		_check(s.won, "L%d 按解法走完应通关" % (i + 1))
		_check(s.moves == solution.length(), "L%d 步数统计正确 (%d)" % [i + 1, s.moves])
		_check(s.is_player_goal(s.player), "L%d 通关时玩家站在自己的终点上" % (i + 1))
		for b in s.boxes:
			_check(s.is_goal(b), "L%d 通关时所有箱子在目标点" % (i + 1))
		print("  L%d %s: %d 步 / %d 推" % [i + 1, LevelsScript.LIST[i]["name"], s.moves, s.pushes])


func _test_rules() -> void:
	# 墙挡住
	var s: Sokoban = SokobanScript.new()
	s.load_level(["#####", "#@$##", "#####"])
	var r: Dictionary = s.try_move(Sokoban.RIGHT)
	_check(not r["moved"], "箱子后面是墙时推不动")
	_check(s.moves == 0 and s.pushes == 0, "被挡住不计步数")
	_check(s.player == Vector2i(1, 1), "被挡住玩家不动")
	var r2: Dictionary = s.try_move(Sokoban.LEFT)
	_check(not r2["moved"] and s.moves == 0, "撞墙不计步数")

	# 两个箱子相连推不动
	s.load_level(["######", "#@$$ #", "######"])
	r = s.try_move(Sokoban.RIGHT)
	_check(not r["moved"], "箱子后面还是箱子时推不动")
	_check(s.box_count() == 2 and s.box_index_at(Vector2i(2, 1)) != -1, "箱子位置不变")

	# 正常推箱与计步
	s.load_level(["#######", "#@$ . #", "#  #  #", "#  $  #", "#  .  #", "#######"])
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and r["pushed"], "正常推箱")
	_check(r["box_from"] == Vector2i(2, 1) and r["box_to"] == Vector2i(3, 1), "返回推箱起止位置")
	_check(s.moves == 1 and s.pushes == 1, "推箱计步")
	_check(s.player == Vector2i(2, 1), "玩家跟进")
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and r["pushed"] and s.box_index_at(Vector2i(4, 1)) != -1, "把箱子推上目标点")
	_check(not r["won"], "只剩一个箱子未到位，不应通关")
	r = s.try_move(Sokoban.DOWN)
	_check(not r["moved"], "下方是墙走不动")
	_check(s.moves == 2 and s.pushes == 2, "步数不受被挡住影响")

	# 特殊字符解析：* 箱子在目标点，+ 玩家在目标点，E 玩家终点
	s.load_level(["######", "#+*E #", "######"])
	_check(s.player == Vector2i(1, 1), "+ 解析为玩家")
	_check(s.is_goal(Vector2i(1, 1)), "+ 所在格是目标点")
	_check(s.box_index_at(Vector2i(2, 1)) != -1 and s.is_goal(Vector2i(2, 1)), "* 解析为箱子且在目标点")
	_check(s.box_count() == 1 and s.goal_count() == 2, "* 与 + 的计数")
	_check(s.is_player_goal(Vector2i(3, 1)) and s.player_goal_count() == 1 and not s.is_goal(Vector2i(3, 1)), "E 解析为玩家终点（不是箱子终点）")
	# 地毯 + 物品叠放：e 玩家起点在玩家终点上，b 箱子在玩家终点上
	s.load_level(["#####", "#e  #", "# b #", "#  E#", "#####"])
	_check(s.player == Vector2i(1, 1) and s.is_player_goal(Vector2i(1, 1)), "e 解析为玩家起点站在玩家终点上")
	_check(s.box_index_at(Vector2i(2, 2)) != -1 and s.is_player_goal(Vector2i(2, 2)) and s.player_goal_count() == 3, "b 解析为箱子压在玩家终点上")
	# 门（阻挡实体）只能放在空地板格上：压在箱子 / 玩家 / 终点上的门载入时被忽略
	s.load_level(["#######", "#@$ . #", "#  E  #", "#######"], [], [], [], [[1, 1], [2, 1], [3, 1], [4, 1], [5, 1]])
	_check(s.gates.size() == 2 and s.gates.has(Vector2i(3, 1)) and s.gates.has(Vector2i(5, 1)), "门压在玩家 / 箱子 / 终点上会被忽略，只保留空地板上的门")

	# 普通行走不推箱
	s.load_level(["#####", "#@  #", "#####"])
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and not r["pushed"] and s.pushes == 0 and s.moves == 1, "空走一步")

	# 通关必须同时满足：所有箱子在箱子终点 + 玩家操控的角色站在玩家终点
	s.load_level(["#######", "#E@$.#", "#######"])
	r = s.try_move(Sokoban.LEFT)
	_check(r["moved"] and s.player == Vector2i(1, 1) and s.is_player_goal(s.player) and not s.won, "玩家站在玩家终点、但箱子不在箱子终点：不通关")
	s.load_level(["#######", "#    E#", "# @$. #", "#######"])
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and r["pushed"] and s.is_goal(Vector2i(4, 2)) and not s.won, "箱子在箱子终点、但玩家不在玩家终点：不通关")
	s.try_move(Sokoban.UP)
	s.try_move(Sokoban.RIGHT)
	r = s.try_move(Sokoban.RIGHT)
	_check(r["won"] and s.won and s.is_player_goal(s.player) and s.player == Vector2i(5, 1), "箱子和玩家都在终点：通关")
	r = s.try_move(Sokoban.LEFT)
	_check(not r["moved"], "通关后不再响应移动")


func _test_undo() -> void:
	var s: Sokoban = SokobanScript.new()
	s.load_level(UNDO_TEST_ROWS)
	var solution: String = UNDO_TEST_MOVES
	var trail: Array = []
	for step in 12:
		trail.append({"player": s.player, "boxes": s.boxes.duplicate(), "moves": s.moves, "pushes": s.pushes})
		var res: Dictionary = s.try_move(_dir_from_char(solution[step]))
		_check(res["moved"], "撤销测试第 %d 步可走" % (step + 1))
	_check(s.moves == 12, "走 12 步后步数为 12")
	# 撤销全部
	for step in range(trail.size() - 1, -1, -1):
		_check(s.can_undo(), "第 %d 步应可撤销" % (step + 1))
		_check(s.undo(), "undo() 返回 true")
		var t: Dictionary = trail[step]
		_check(s.player == t["player"], "撤销后玩家位置还原 (step %d)" % step)
		_check(s.boxes == t["boxes"], "撤销后箱子还原 (step %d)" % step)
		_check(s.moves == t["moves"] and s.pushes == t["pushes"], "撤销后计数还原 (step %d)" % step)
	_check(not s.can_undo(), "撤销到底后不可再撤销")
	_check(not s.undo(), "无步可撤时 undo() 返回 false")

	# 通关后撤销
	s.load_level(LevelsScript.LIST[0]["rows"])
	var res2: Dictionary = s.try_move(Sokoban.UP)
	_check(res2["moved"] and res2["pushed"] and not res2["won"] and not s.won, "L1 只把箱子推上箱子终点（人还没到玩家终点）不算通关")
	_check(s.try_move(Sokoban.RIGHT)["moved"] and s.try_move(Sokoban.DOWN)["moved"], "L1 继续推箱两步合法")
	var res3: Dictionary = s.try_move(Sokoban.LEFT)
	_check(res3["won"] and s.won, "L1 走回玩家终点才通关")
	_check(s.undo(), "通关后可撤销")
	_check(not s.won, "撤销后回到未通关状态")
	_check(s.moves == 3 and s.pushes == 3 and s.player == Vector2i(3, 3), "撤销一步后计数与站位还原（步数 3、推 3 次，站在玩家终点前一格 (3,3)）")
	_check(s.undo() and s.undo() and s.undo(), "继续撤销回起点")
	_check(s.moves == 0 and s.pushes == 0, "撤销后计数清零")
	_check(s.box_index_at(Vector2i(3, 2)) != -1 and s.player == Vector2i(2, 3), "撤销后箱子与玩家归位")


func _test_restart() -> void:
	var s: Sokoban = SokobanScript.new()
	s.load_level(LevelsScript.LIST[0]["rows"])
	var start_player: Vector2i = s.player
	var start_boxes: Array[Vector2i] = s.boxes.duplicate()
	for step in 3:
		var d: Vector2i = _dir_from_char("RUR"[step])
		if not s.try_move(d)["moved"]:
			break
	_check(s.moves > 0 and s.can_undo(), "重来测试前已走若干步")
	s.reset()
	_check(s.player == start_player, "reset 后玩家回到起点")
	_check(s.boxes == start_boxes, "reset 后箱子回到初始位置")
	_check(s.moves == 0 and s.pushes == 0 and not s.won, "reset 后计数清零")
	_check(not s.can_undo(), "reset 后不可撤销")
	# set_state：时间跳转确认“移动到这里”时直接写入盘面
	s.set_state(Vector2i(2, 2), [Vector2i(4, 2), Vector2i(3, 3)], 2, 1)
	_check(s.player == Vector2i(2, 2) and s.boxes == ([Vector2i(4, 2), Vector2i(3, 3)] as Array[Vector2i]), "set_state 写入玩家与箱子位置")
	_check(s.moves == 2 and s.pushes == 1 and not s.won and not s.can_undo(), "set_state 继承计数并清空撤销栈")
	_check(s.try_move(Sokoban.LEFT)["moved"] and s.player == Vector2i(1, 2) and s.moves == 3, "set_state 之后可以继续正常移动")


func _test_scene() -> void:
	# 清掉测试期间产生的存档，保证初始状态干净
	var save_abs: String = ProjectSettings.globalize_path("user://redivider_save.cfg")
	if FileAccess.file_exists(save_abs):
		DirAccess.remove_absolute(save_abs)

	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "main.tscn 可加载")
	if packed == null:
		return
	var main: Node = packed.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main._level_index == 0, "初始为第 1 关")
	_check(main._moves_value.text == "0" and main._pushes_value.text == "0", "初始统计显示 0")
	_check(not main._moves_pill.visible and not main._pushes_pill.visible, "正常模式不显示步数 / 推箱统计胶囊")
	_check(main._undo_btn.disabled, "无历史时撤销按钮禁用")

	# 推一步（上）：(2,2) 的箱子被推进箱子终点 (2,1)，但玩家还没到玩家终点 → 不算通关
	main._do_move(Sokoban.UP)
	await create_timer(0.25).timeout
	_check(not main._sok.won and not main._cleared[0], "场景内只把箱子推上箱子终点不算通关")
	_check(main._moves_value.text == "1" and main._pushes_value.text == "1", "HUD 步数/推数刷新")
	_check(not main._pushes_pill.visible, "正常模式走完一步仍不显示推箱统计胶囊")
	_check(main._overlay_mode == "", "未通关不弹胜利面板")

	# 上右下左：右推、下推，最后向左走回开局的玩家终点 E (2,3)
	main._do_move(Sokoban.RIGHT)
	await create_timer(0.2).timeout
	main._do_move(Sokoban.DOWN)
	await create_timer(0.2).timeout
	main._do_move(Sokoban.LEFT)
	await create_timer(0.25).timeout
	_check(main._sok.won and main._sok.is_player_goal(main._sok.player), "箱子到位且玩家走到玩家终点：场景内通关")
	_check(main._moves_value.text == "4" and main._pushes_value.text == "3", "HUD 步数/推数刷新为 4 / 3")
	_check(not main._pushes_pill.visible, "通关后正常模式也不显示推箱统计胶囊")
	_check(main._cleared[0] and main._best_moves[0] == 4, "进度记录已通关与最佳步数")

	# 等待胜利浮层
	await create_timer(0.8).timeout
	_check(main._overlay_mode == "win", "通关后弹出胜利面板")
	_check(main._win_panel.visible, "胜利面板可见")
	_check(main._win_title.text == "关卡完成！", "胜利标题正确")

	# 胜利面板打开时禁止移动
	main._input_dir(Sokoban.LEFT)
	await create_timer(0.15).timeout
	_check(main._moves_value.text == "4", "浮层打开时方向键无效")

	# 撤销：退回上一步（离开玩家终点，箱子仍在箱子终点）→ 未通关、浮层关闭
	main._on_undo()
	await process_frame
	_check(main._overlay_mode == "", "撤销后关闭胜利面板")
	_check(not main._sok.won and main._sok.moves == 3 and main._sok.player == Vector2i(3, 3), "撤销一步：回到玩家终点前一格 (3,3)，未通关")
	_check(main._moves_value.text == "3", "撤销一步后 HUD 显示 3")

	# 重新通关 → 下一关
	main._do_move(Sokoban.LEFT)
	await create_timer(1.1).timeout
	_check(main._overlay_mode == "win", "再次通关弹层")
	main._on_win_primary()
	await process_frame
	await process_frame
	_check(main._level_index == 1, "下一关进入第 2 关")
	_check(main._overlay_mode == "" and not main._win_panel.visible, "切关后浮层关闭")
	_check(main._sok.width == 6 and main._moves_value.text == "0", "第 2 关已加载且计数清零")

	# 走两步再重来
	main._do_move(Sokoban.RIGHT)
	await create_timer(0.15).timeout
	main._do_move(Sokoban.LEFT)
	await create_timer(0.15).timeout
	_check(main._moves_value.text == "2", "第 2 关走两步")
	main._on_restart()
	await process_frame
	_check(main._moves_value.text == "0" and not main._sok.can_undo(), "重来后局面复原")
	_check(main._undo_btn.disabled, "重来后撤销按钮禁用")

	# 选关面板
	main._open_level_select()
	await process_frame
	await process_frame
	_check(main._overlay_mode == "select" and main._select_panel.visible, "打开选关面板")
	_check(main._level_grid.get_child_count() == 12, "选关面板有 12 个关卡按钮")
	main._on_level_selected(2)
	await process_frame
	await process_frame
	_check(main._level_index == 2 and main._overlay_mode == "", "选关跳到第 3 关“一推到底”并关闭面板")
	_check(main._level_label.text.find("一推到底") != -1, "关卡标题刷新")
	_check(main._ts >= 20.0, "棋盘尺寸已计算")

	# Esc 关闭浮层
	main._open_level_select()
	await process_frame
	main._close_overlay()
	await process_frame
	_check(main._overlay_mode == "", "关闭选关面板")

	main.queue_free()
	await process_frame


func _test_box_anim_reset() -> void:
	# 回归：推完一个箱子后再空走，不能把上一下被推的箱子当成“正在被推”而去插值
	const NO_CELL := Vector2i(-999, -999)
	# 固定测试地图（旧版第 1 关盘面）：向右推箱，(3,2) -> (4,2)
	var main: Node = await _spawn_custom(LEGACY_L1_ROWS)
	main._do_move(Sokoban.RIGHT)
	_check(main._anim_active and main._anim_box_to == Vector2i(4, 2), "推箱时动画终点为箱子新位置")
	await create_timer(0.25).timeout
	_check(not main._anim_active, "推箱动画已结束")
	_check(main._anim_box_from == NO_CELL and main._anim_box_to == NO_CELL, "推箱动画结束后清空箱子起止点")

	# 空走一步（向上，不推箱）
	main._do_move(Sokoban.UP)
	_check(main._anim_active, "空走一步进入移动动画")
	_check(main._anim_box_from == NO_CELL and main._anim_box_to == NO_CELL, "空走时不残留上一次推箱的动画终点")
	var stale := false
	for i in 12:
		await process_frame
		if main._anim_active and main._anim_box_to != NO_CELL:
			stale = true
	_check(not stale, "空走动画期间不应把别的箱子当作被推箱子")
	await create_timer(0.2).timeout
	_check(main._sok.player == Vector2i(3, 1) and main._sok.box_index_at(Vector2i(4, 2)) != -1, "空走后玩家与箱子位置正确")

	main.queue_free()
	await process_frame


func _test_history_tree() -> void:
	var rows: Array = ["#######", "# @$ .#", "#     #", "#######"]
	var s := SokobanScript.new()
	s.load_level(rows)
	var t := HistoryTree.new()
	t.reset(s.player, s.boxes)
	_check(t.nodes.size() == 1 and t.current == 0, "历史树初始化只有根节点")
	_check(t.path_to(0).size() == 1 and t.branch_count() == 0, "初始路径只有根，分支数为 0")

	var r1: Dictionary = s.try_move(SokobanScript.RIGHT)
	var n1: int = t.record_move(SokobanScript.RIGHT, r1["pushed"], s.player, s.boxes, s.moves, s.pushes)
	_check(n1 == 1 and t.current == 1 and t.nodes.size() == 2, "记录一步生成节点 1")
	_check(t.nodes[0]["children"] == ([1] as Array[int]) and int(t.nodes[1]["parent"]) == 0, "父子关系正确")
	_check(bool(t.nodes[1]["pushed"]) and t.depth_of(1) == 1 and int(t.nodes[1]["moves"]) == 1, "推箱标记、深度、步数正确")
	var p1: Array[int] = t.path_to(1)
	_check(p1.size() == 2 and p1[0] == 0 and p1[1] == 1, "path_to 返回根到节点的路径")
	_check(t.is_ancestor(0, 1) and not t.is_ancestor(1, 0), "is_ancestor 方向性正确")
	_check(t.branch_count() == 1, "走了一步后有 1 条分支")

	# 撤销回根节点，再走同一方向：复用旧分支
	_check(t.undo() and t.current == 0, "undo 回到父节点")
	_check(s.undo(), "Sokoban 同步撤销")
	var r2: Dictionary = s.try_move(SokobanScript.RIGHT)
	var n2: int = t.record_move(SokobanScript.RIGHT, r2["pushed"], s.player, s.boxes, s.moves, s.pushes)
	_check(n2 == 1 and t.nodes.size() == 2, "同方向旧分支被复用（重做不产生新节点）")

	# 回到根，改走别的方向：长出新分支
	_check(t.undo() and t.current == 0 and s.undo(), "再次撤销到根")
	var r3: Dictionary = s.try_move(SokobanScript.LEFT)
	var n3: int = t.record_move(SokobanScript.LEFT, r3["pushed"], s.player, s.boxes, s.moves, s.pushes)
	_check(n3 == 2 and t.current == 2 and t.nodes.size() == 3, "改走别的方向长出新分支节点 2")
	_check(t.nodes[0]["children"].size() == 2 and int(t.nodes[2]["parent"]) == 0, "根节点下有两个子分支")
	_check(t.branch_count() == 2, "两条分支（两个叶子）")
	_check(not t.is_ancestor(1, 2) and not t.is_ancestor(2, 1), "不同分支互不为祖先")
	_check(t.segment(1, 3).is_empty() and t.segment_ids(1, 2).is_empty(), "跨分支选时间段返回空")

	# 在新分支上继续生长
	var r4: Dictionary = s.try_move(SokobanScript.DOWN)
	var n4: int = t.record_move(SokobanScript.DOWN, r4["pushed"], s.player, s.boxes, s.moves, s.pushes)
	_check(n4 == 3 and int(t.nodes[3]["parent"]) == 2 and t.depth_of(3) == 2, "新分支继续生长")
	var seg: Array[Dictionary] = t.segment(2, 3)
	_check(seg.size() == 2 and int(seg[0]["id"]) == 2 and int(seg[1]["id"]) == 3, "segment 返回连续时间段（含两端）")
	_check(t.segment_ids(0, 3).size() == 3, "segment_ids 根到节点 3 含 3 个节点")
	_check(t.segment(3, 3).size() == 1, "起点=终点时时间段只有一个节点")
	_check(t.undo() and t.current == 2 and t.undo() and t.current == 0, "连续撤销回到根")
	_check(not t.undo() and t.current == 0, "根节点不可再撤销")


func _test_push_chain() -> void:
	# 空位：副本走进空格，什么也不推
	var s: Sokoban = SokobanScript.new()
	s.load_level(["#####", "#   #", "#####"])
	var r0: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(r0["ok"] and not r0["crush"] and not r0["blocked"], "前方是空格：正常通过")
	_check(r0["exploded"].is_empty() and int(r0["pushed_boxes"]) == 0 and not r0["pushed_player"], "空格：没有推任何东西")

	# 前方直接是墙：安全地拒绝（副本路径理论上不会出现）
	var rw: Dictionary = s.push_chain(Vector2i(3, 1), Sokoban.RIGHT)
	_check(not rw["ok"] and rw["blocked"], "起点前方直接是墙：拒绝移动")

	# 推动当前自己一格
	s.load_level(["######", "# @  #", "######"])
	var rp: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(rp["ok"] and rp["pushed_player"] and s.player == Vector2i(3, 1), "当前的自己被推动一格")
	_check(int(rp["pushed_boxes"]) == 0 and not rp["crush"], "推玩家时不算推箱，也不会挤爆")

	# 两个箱子相连也能推动
	s.load_level(["########", "#@$$   #", "#      #", "########"])
	var r2: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(r2["ok"] and int(r2["pushed_boxes"]) == 2, "相连的两个箱子一起被推动")
	_check(s.box_index_at(Vector2i(3, 1)) != -1 and s.box_index_at(Vector2i(4, 1)) != -1, "两个箱子各前移一格到 (3,1)、(4,1)")
	_check(s.box_count() == 2 and (r2["exploded"] as Array).is_empty(), "有空格承接时箱子不爆炸")

	# 玩家 + 箱子 + 空格：玩家推着箱子一起前移
	s.load_level(["#######", "# @$  #", "#######"])
	var rpb: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(rpb["ok"] and rpb["pushed_player"] and int(rpb["pushed_boxes"]) == 1, "推动玩家，玩家再推着箱子走")
	_check(s.player == Vector2i(3, 1) and s.box_index_at(Vector2i(4, 1)) != -1, "玩家到 (3,1)、箱子到 (4,1)")

	# 箱子贴着墙：单个箱子爆炸
	s.load_level(["####", "#@$#", "####"])
	var re1: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(re1["ok"] and re1["exploded"] == ([Vector2i(2, 1)] as Array[Vector2i]), "单个箱子贴着墙被推：箱子爆炸")
	_check(s.box_count() == 0 and s.box_index_at(Vector2i(2, 1)) == -1, "爆炸的箱子从盘面消失")

	# 两个箱子连着一起顶到墙：靠墙的那个爆炸，另一个前移
	s.load_level(["#####", "#@$$#", "#####"])
	var re2: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(re2["ok"] and re2["exploded"] == ([Vector2i(3, 1)] as Array[Vector2i]), "两个箱子顶墙：最靠墙的箱子爆炸")
	_check(s.box_count() == 1 and s.box_index_at(Vector2i(3, 1)) != -1, "另一个箱子前移一格补位到 (3,1)")

	# 当前自己 + 箱子贴墙：箱子爆炸，当前自己被推着前移一格
	s.load_level(["######", "# @$##", "######"])
	var rcp: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(rcp["ok"] and rcp["pushed_player"] and rcp["exploded"] == ([Vector2i(3, 1)] as Array[Vector2i]), "玩家挡在贴墙箱子前：箱子爆炸、玩家前移")
	_check(s.player == Vector2i(3, 1) and s.box_count() == 0, "爆炸后玩家占住箱子原来的格 (3,1)")

	# 当前自己贴着墙被推：挤爆
	s.load_level(["####", "# @#", "####"])
	var rc: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(rc["crush"] and not rc["ok"], "当前自己被顶到墙上：crush = true 且不执行移动")
	_check(s.player == Vector2i(2, 1), "crush 时玩家保持原位（由主场景负责重来）")

	# 强制推动把玩家和最后一个箱子一起送进各自的终点：通关判定会刷新（+ = 玩家站在箱子终点上）
	s.load_level(["######", "# $+E#", "######"])
	var rwin: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(rwin["ok"] and rwin["pushed_player"] and int(rwin["pushed_boxes"]) == 1, "推动链条把箱子和玩家一起送到终点")
	_check(s.won and s.box_index_at(Vector2i(3, 1)) != -1 and s.is_goal(Vector2i(3, 1)) and s.player == Vector2i(4, 1) and s.is_player_goal(s.player), "强制推动后箱子进箱子终点、玩家进玩家终点，won 被刷新为 true")

	# 炸掉目标点上的箱子后不会误判通关
	s.load_level(["####", "#@*#", "####"])
	s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(s.box_count() == 0 and not s.won, "炸掉目标点上的唯一箱子后 won 仍为 false")

	# 必须所有初始箱子都在箱子终点上：爆炸掉的箱子不算（少一个箱子就不通关）
	var two_rows := ["#######", "#@$#. #", "# $ .E#", "#######"]
	s.load_level(two_rows)
	s.set_state(Vector2i(5, 2), [Vector2i(4, 1), Vector2i(4, 2)], 0, 0)
	_check(s.won, "对照：两个箱子都在箱子终点、玩家站在玩家终点 → 通关")
	s.set_state(Vector2i(5, 2), [Vector2i(4, 2)], 0, 0)
	_check(not s.won, "少一个箱子（爆炸掉的箱子不算）：剩下的箱子在终点也不算通关")
	s.load_level(two_rows)
	var rboom: Dictionary = s.push_chain(Vector2i(1, 1), Sokoban.RIGHT)
	_check(rboom["exploded"] == ([Vector2i(2, 1)] as Array[Vector2i]) and s.box_count() == 1, "准备：把 (2,1) 的箱子顶墙炸掉，盘面只剩 1 个箱子")
	s.set_state(Vector2i(5, 2), [Vector2i(4, 2)], 0, 0)
	_check(s.is_goal(Vector2i(4, 2)) and s.is_player_goal(s.player) and not s.won, "爆炸掉一个箱子后，即使剩下的箱子都在终点、玩家在玩家终点，也不算通关")

	# clear_history：副本改动棋盘后清掉玩家步数的撤销快照
	s.load_level(LevelsScript.LIST[0]["rows"])
	s.try_move(Sokoban.RIGHT)
	_check(s.can_undo(), "清空撤销栈之前可以撤销")
	s.clear_history()
	_check(not s.can_undo() and not s.undo(), "clear_history 后不能再撤销")


func _key(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	return ev


func _wheel(button: int, factor: float = 1.0) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.factor = factor
	return ev


func _spawn_main(level: int) -> Node:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._on_level_selected(level)
	await process_frame
	return main


## 以自定义关卡身份载入一张固定测试地图（不弹教学窗、不写进度）。
func _spawn_custom(rows: Array) -> Node:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._load_custom(rows, "测试地图", [])
	await process_frame
	return main


func _walk(main: Node, dirs: Array) -> void:
	for d in dirs:
		main._do_move(d)
		# 等这一步的回放演完（玩家走完 → 停顿 GHOST_DELAY → 旧我跟步），再走下一步
		var guard := 0
		while main._anim_active and guard < 3000:
			await process_frame
			guard += 1
		await process_frame


func _test_time_flow() -> void:
	var save_abs: String = ProjectSettings.globalize_path("user://redivider_save.cfg")
	if FileAccess.file_exists(save_abs):
		DirAccess.remove_absolute(save_abs)

	# =====================================================================
	# 1) 正常移动必定写入历史与路径日志 _log；Tab 后 E/Q 只挪回溯光标（预览）；Enter 确认回溯
	#    → 被跳过的那段路留下 1 号旧我：它落后 lag 步沿 _log 重走；走到回溯点时复刻回溯、再分出一个副本
	# =====================================================================
	var main: Node = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN, Sokoban.DOWN, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.UP])
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10 and main._sok.pushes == 0, "准备：A 在测试地图走 10 步到 (5,3)")
	_check(main._history.nodes.size() == 11 and main._history.current == 10 and main._history.depth_of(10) == 10, "正常移动每步都写入历史：10 步 = 11 个节点")
	_check(main._history.path_to(10) == ([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10] as Array[int]), "A 的时间线是从根到第 10 步的 11 个节点")
	_check(main._history.nodes[4]["player"] == Vector2i(1, 3), "A 第 4 步站在 (1,3)")
	_check(main._log == ([Vector2i(2, 2), Vector2i(2, 1), Vector2i(1, 1), Vector2i(1, 2), Vector2i(1, 3), Vector2i(1, 4), Vector2i(2, 4), Vector2i(3, 4), Vector2i(4, 4), Vector2i(5, 4), Vector2i(5, 3)] as Array[Vector2i]), "A 的路径日志 _log = 开局站位 + 10 步落点")
	_check(int(main._history.nodes[4]["log_idx"]) == 4 and int(main._history.nodes[10]["log_idx"]) == 10, "历史节点的 log_idx 对应 _log 下标")
	_check(main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "A 走 10 步没有碰箱子")
	_check(main._remnants.is_empty() and main._remnant_counter == 0 and main._rewind_events.is_empty(), "没有回溯过就没有旧我、没有回溯事件")

	main._on_tab_pressed()
	await process_frame
	_check(main._view == 1 and main._scrub_idx == 10 and main._time_path.size() == 11, "Tab 进入时间模式，光标停在现在（第 10 步）")
	_check(main._moves_title.text == "回溯" and main._moves_value.text == "11/11" and main._pushes_title.text == "旧我" and main._pushes_value.text == "0", "时间模式 HUD 显示回溯 11/11、旧我 0")
	_check(main._moves_pill.visible and main._pushes_pill.visible, "时间模式两个胶囊都显示（回溯 / 旧我）")
	_check(not main._preview_active(), "光标在现在时不是预览")
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 2 关：进入时间模式不弹教学悬浮窗")
	_check(main._remnants.is_empty() and main._history.nodes.size() == 11, "进入时间模式不产生任何旧我或节点")

	# 方向键不能走动
	main._handle_time_key(_key(KEY_LEFT))
	await process_frame
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10, "时间模式按方向键不会移动")
	_check(main._toast_text.find("不能走动") != -1, "方向键提示时间模式不能走动")
	main._handle_time_key(_key(KEY_W))
	await process_frame
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10, "时间模式按 WASD 也不会移动")

	# 光标在现在时：E 不能往后，Enter 不能分叉
	main._handle_time_key(_key(KEY_E))
	await process_frame
	_check(main._scrub_idx == 10 and main._toast_text.find("已经是现在") != -1, "光标在现在时按 E 只提示")
	# 滚轮：向上回到更早、向下往后；离开时间模式后滚轮不生效
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
	await process_frame
	_check(main._scrub_idx == 9 and main._preview_active() and main._moves_value.text == "10/11", "时间模式：滚轮向上回到更早一步（光标 10/11）")
	main._input(_wheel(MOUSE_BUTTON_WHEEL_DOWN))
	await process_frame
	_check(main._scrub_idx == 10 and not main._preview_active(), "时间模式：滚轮向下往后一步（回到现在）")
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10, "滚轮只挪光标预览，不改真实盘面")
	# 触摸板平滑滚动：两个 0.5 累计成一步
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP, 0.5))
	await process_frame
	_check(main._scrub_idx == 10, "触摸板半个滚轮刻度不立刻走步")
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP, 0.5))
	await process_frame
	_check(main._scrub_idx == 9, "触摸板累计满 1 个刻度走一步")
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP, 1.0))
	await process_frame
	_check(main._scrub_idx == 8, "混用整刻度滚轮继续向更早")
	main._input(_wheel(MOUSE_BUTTON_WHEEL_DOWN))
	await process_frame
	main._input(_wheel(MOUSE_BUTTON_WHEEL_DOWN))
	await process_frame
	_check(main._scrub_idx == 10 and main._moves_value.text == "11/11", "滚轮向下两次回到现在")
	# 滚轮的边界：现在时再向下滚只提示；最早时再向上滚只提示
	main._input(_wheel(MOUSE_BUTTON_WHEEL_DOWN))
	await process_frame
	_check(main._scrub_idx == 10 and main._toast_text.find("已经是现在") != -1, "光标在现在时滚轮向下只提示")
	for i in 10:
		main._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
		await process_frame
	_check(main._scrub_idx == 0 and main._moves_value.text == "1/11", "连续滚轮向上 10 次回到第 0 步")
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
	await process_frame
	_check(main._scrub_idx == 0 and main._toast_text.find("第 0 步") != -1, "光标在第 0 步时滚轮向上只提示")
	for i in 10:
		main._input(_wheel(MOUSE_BUTTON_WHEEL_DOWN))
		await process_frame
	_check(main._scrub_idx == 10, "滚轮向下 10 次回到现在")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.is_empty() and main._history.nodes.size() == 11 and main._view == 1, "光标在现在时按 Enter 不创建任何时间线或旧我")
	_check(main._toast_text.find("先按 Q") != -1, "光标在现在时 Enter 提示先回到更早")
	# 退出时间模式后滚轮不再影响回溯状态
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 9, "Q 回到第 9 步")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._view == 0 and main._scrub_idx == 0, "Esc 取消回溯")
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
	await process_frame
	_check(main._view == 0 and main._scrub_idx == 0 and main._sok.moves == 10, "普通盘面滚轮不会进入回溯或改变光标")
	main._on_tab_pressed()
	await process_frame
	_check(main._view == 1 and main._scrub_idx == 10, "重新进入时间模式，滚轮不残留旧累计量")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._view == 0, "再次退出时间模式")
	main._on_tab_pressed()
	await process_frame
	_check(main._view == 1 and main._scrub_idx == 10 and main._time_path.size() == 11, "第三次进入时间模式：光标回到现在")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.is_empty() and main._history.nodes.size() == 11 and main._view == 1, "光标在现在时按 Enter 不创建任何时间线或旧我")
	_check(main._toast_text.find("先按 Q") != -1, "光标在现在时 Enter 提示先回到更早")

	# Q 两步后用 Esc 取消：什么都不留下
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 8 and main._moves_value.text == "9/11", "按两次 Q 回到第 8 步（光标 9/11）")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._view == 0 and main._remnants.is_empty() and main._history.nodes.size() == 11, "Esc 取消回溯：不产生旧我、不建节点")
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10 and main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "Esc 取消回溯：盘面仍是最新的第 10 步")
	_check(main._moves_title.text == "步数" and main._moves_value.text == "10", "Esc 后 HUD 恢复步数")
	main._on_tab_pressed()
	await process_frame
	_check(main._view == 1 and main._scrub_idx == 10 and main._time_path.size() == 11, "再次进入时间模式，光标重新从“现在”开始")

	# Q 六次回到 A 的第 4 步：只挪光标 + 预览
	for i in 6:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 4 and main._moves_value.text == "5/11", "按 6 次 Q 回到第 4 步（光标 5/11）")
	_check(main._preview_active() and main._preview_node()["player"] == Vector2i(1, 3), "预览节点是 A 第 4 步的盘面 (1,3)")
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10, "挪动光标只预览：真实盘面仍是第 10 步")
	_check(main._history.nodes.size() == 11 and main._remnants.is_empty(), "挪动光标不建节点、不产生旧我")
	main._handle_time_key(_key(KEY_E))
	await process_frame
	_check(main._scrub_idx == 5 and main._preview_node()["player"] == Vector2i(1, 4), "E 往后一步：预览第 5 步 (1,4)")
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 4 and main._preview_node()["player"] == Vector2i(1, 3), "再按 Q 回到第 4 步")

	# Enter 确认回溯到第 4 步 → B 从第 4 步分叉；1 号旧我落后 6 步，从第 4 步的 (1,3) 出发重走第 5~10 步
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._view == 0, "确认回溯后回到普通盘面")
	_check(main._remnants.size() == 1 and main._remnant_counter == 1, "确认回溯：当场生成恰好 1 个旧我 #1")
	var ga: Dictionary = main._remnants[0]
	_check(int(ga["num"]) == 1 and int(ga["lag"]) == 6 and int(ga["start"]) == 4 and ga.size() == 3, "1 号旧我只存 num=1 / lag=6 / start=4（位置由 _log 推出）")
	_check(main._remnant_log_idx(ga) == 4 and main._remnant_cell(ga) == Vector2i(1, 3), "1 号旧我此刻站在 _log[4] = (1,3)")
	_check(main._rewind_events.size() == 1 and int(main._rewind_events[0]["t"]) == 10 and int(main._rewind_events[0]["x"]) == 4, "记下回溯事件：回溯点 _log[10]、目标 _log[4]")
	_check(main._log.size() == 11, "回溯不改写 _log（只增不减，仍是 11 项）")
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 4 and main._sok.pushes == 0, "回溯完成：玩家操控的角色留在原地 (5,3)，步数回到第 4 步的 4")
	_check(main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "回溯后的盘面是第 4 步的箱子分布")
	_check(main._history.nodes[11]["player"] == Vector2i(5, 3) and main._history.nodes[11]["boxes"] == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "分叉节点记的是“留在原地的你 + 第 4 步的箱子”")
	_check(int(main._history.nodes[11]["log_idx"]) == 10, "分叉节点的 log_idx = 回溯点 _log[10]")
	_check(main._history.nodes.size() == 12 and main._history.current == 11, "历史树新增 1 个分叉节点（共 12 个节点）")
	_check(int(main._history.nodes[11]["parent"]) == 4 and main._history.nodes[11]["kind"] == "jump", "B 的分叉节点挂在第 4 步下")
	_check(main._history.nodes[4]["children"] == ([11] as Array[int]), "第 4 步下的旧分支被摘下，只剩 B 的新分支")
	_check(main._history.path_to(11) == ([0, 1, 2, 3, 4, 11] as Array[int]), "B 的时间线是 A 的前 4 步 + 分叉点")
	_check(main._history.nodes[5]["parent"] == 4 and main._history.nodes.size() == 12, "A 的旧节点仍保留在历史树里")
	_check(main._moves_title.text == "步数" and main._moves_value.text == "4", "回溯后 HUD 显示步数 4")
	_check(main._toast_text.find("留在原地") != -1 and main._toast_text.find("1 号旧我从那时出发") != -1 and main._toast_text.find("落后你 6 步") != -1 and main._toast_text.find("走到回溯点时会再分出一个副本") != -1, "提示已回溯、你留在原地，并说明 1 号旧我落后 6 步重走、到回溯点再分出一个副本")
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 2 关：回溯后不弹教学悬浮窗")
	_check(main._can_undo() and not main._undo_btn.disabled, "回溯后撤销依然可用（撤销按钮不禁用）")

	# B 走 6 步：1 号旧我沿 _log[5..10] 跟 6 步；第 6 步落脚在回溯点（_log 下标 10 = 事件 t）→ 复刻回溯、分叉出 2 号
	var bdirs: Array = [Sokoban.RIGHT, Sokoban.UP, Sokoban.UP, Sokoban.LEFT, Sokoban.LEFT, Sokoban.LEFT]
	var gcells: Array = [Vector2i(1, 4), Vector2i(2, 4), Vector2i(3, 4), Vector2i(4, 4), Vector2i(5, 4), Vector2i(5, 3)]
	var bcells: Array = [Vector2i(6, 3), Vector2i(6, 2), Vector2i(6, 1), Vector2i(5, 1), Vector2i(4, 1), Vector2i(3, 1)]
	for k in 6:
		await _walk(main, [bdirs[k]])
		var gk: Dictionary = main._remnants[0]
		_check(main._remnant_log_idx(gk) == 5 + k and main._remnant_cell(gk) == gcells[k], "B 第 %d 步：1 号旧我跟到 _log[%d] = %s" % [k + 1, 5 + k, str(gcells[k])])
		_check(main._sok.player == bcells[k], "B 第 %d 步：当前自己走到目标格" % (k + 1))
		if k < 5:
			_check(main._remnants.size() == 1, "B 第 %d 步：还没到回溯点，旧我数量仍为 1" % (k + 1))
	_check(main._sok.moves == 10, "B 走 6 步后步数 4+6=10")
	_check(main._remnants.size() == 2 and main._remnant_counter == 2, "第 6 步旧我落脚在回溯点 _log[10] → 复刻回溯，生出 2 号旧我")
	var gb0: Dictionary = main._remnants[1]
	_check(int(gb0["num"]) == 2 and int(gb0["lag"]) == 12 and int(gb0["start"]) == 4, "2 号旧我：从目标 _log[4] 出发，落后 12 步")
	_check(main._remnant_cell(ga) == Vector2i(5, 3) and main._remnant_cell(gb0) == Vector2i(1, 3), "分叉后：1 号停在回溯点 (5,3) 沿新路继续走，2 号从原点 (1,3) 重新出发（不是 1 号瞬移回起点）")
	_check(main._history.nodes.size() == 18 and main._history.path_to(17) == ([0, 1, 2, 3, 4, 11, 12, 13, 14, 15, 16, 17] as Array[int]), "B 的 6 步都记在 B 的分支下（共 18 个节点）")
	_check(main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "B 走 6 步没有碰箱子")
	_check(main._fork_fx.size() == 1 and main._fork_fx[0]["cell"] == Vector2i(1, 3) and float(main._fork_fx[0]["t"]) >= 0.0, "分叉时生成落点 (1,3) 处的扩散光环特效，回放到位后已点燃")
	# 再走一步：1 号沿我的新路走（_log[11]），2 号沿旧路走（_log[5]）
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.player == Vector2i(2, 1) and main._sok.moves == 11, "B 再走一步到 (2,1)，步数 11")
	_check(main._remnant_cell(ga) == Vector2i(6, 3) and main._remnant_cell(gb0) == Vector2i(1, 4), "分叉后各走各的：1 号跟到 (6,3)（我的新路），2 号跟到 (1,4)（旧路）")
	_check(main._remnants.size() == 2, "这一步没有新分叉")
	# 撤销这一步：两个旧我连同分叉一起退回上一步的原样
	main._on_undo()
	await process_frame
	_check(main._sok.player == Vector2i(3, 1) and main._sok.moves == 10, "撤销一步：B 退回 (3,1)，步数 10")
	_check(main._remnants.size() == 2 and main._remnant_cell(main._remnants[0]) == Vector2i(5, 3) and main._remnant_cell(main._remnants[1]) == Vector2i(1, 3), "撤销一步：分叉出的 2 号旧我也一并撤回，两个旧我退回上一步位置")
	_check(main._log.size() == 17 and main._history.nodes.size() == 18 and main._history.current == 17, "撤销一步：_log 与历史指针同步退回")
	_check(main._fork_fx.is_empty(), "撤销一步：分叉特效一并清空")
	# 重走一步，状态与撤销前一致
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.player == Vector2i(2, 1) and main._sok.moves == 11, "重走一步回到 (2,1)，步数 11")
	_check(main._remnants.size() == 2 and main._remnant_cell(main._remnants[0]) == Vector2i(6, 3) and main._remnant_cell(main._remnants[1]) == Vector2i(1, 4), "重走一步：旧我位置与撤销前一致")
	_check(main._history.nodes.size() == 19 and main._history.current == 18, "重走一步生成新节点（共 19 个节点，指针 18）")

	# ---------- 再走两步后第二次回溯：回溯到 B 的第 2 步，新增 3 号旧我；所有旧我位置由 _log 重算 ----------
	await _walk(main, [Sokoban.LEFT, Sokoban.DOWN])
	_check(main._sok.player == Vector2i(1, 2) and main._sok.moves == 13, "B 再走 2 步到 (1,2)，步数 13")
	_check(main._remnant_cell(main._remnants[0]) == Vector2i(6, 1) and main._remnant_cell(main._remnants[1]) == Vector2i(3, 4), "旧我跟到 _log[13]=(6,1)、_log[7]=(3,4)")
	_check(main._history.nodes.size() == 21 and main._history.current == 20, "历史树共 21 个节点，指针指向第 20 个")
	main._on_tab_pressed()
	await process_frame
	for i in 7:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 7 and main._preview_node()["player"] == Vector2i(6, 2) and int(main._preview_node()["log_idx"]) == 12 and main._time_path.size() == 15, "光标退回 B 第 2 步 (6,2)（路径 15 个节点，光标第 8 个，log_idx=12）")
	_check(main._sok.player == Vector2i(1, 2) and main._sok.moves == 13, "第二次回溯预览时 B 也仍留在原地 (1,2)")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 3 and main._remnant_counter == 3, "第二次确认回溯：新增 3 号旧我，前两个旧我保留")
	var gb: Dictionary = main._remnants[2]
	_check(int(gb["num"]) == 3 and int(gb["lag"]) == 7 and int(gb["start"]) == 12, "3 号旧我：从第 2 步的 _log[12] 出发，落后 19-12=7 步")
	_check(main._rewind_events.size() == 2 and int(main._rewind_events[1]["t"]) == 19 and int(main._rewind_events[1]["x"]) == 12, "第 2 次回溯事件：回溯点 _log[19]、目标 _log[12]")
	_check(main._remnant_cell(gb) == Vector2i(6, 2), "3 号旧我站在 (6,2)")
	_check(main._sok.player == Vector2i(1, 2) and main._sok.moves == 6, "第二次回溯完成：B 仍留在原地 (1,2)，步数回到 6")
	_check(main._history.nodes[21]["player"] == Vector2i(1, 2) and int(main._history.nodes[21]["log_idx"]) == 19, "3 号分叉节点记的是留在原地的 B，log_idx=19")
	_check(main._history.nodes.size() == 22 and main._history.path_to(21) == ([0, 1, 2, 3, 4, 11, 12, 13, 21] as Array[int]), "分叉节点 21 挂在 B 第 2 步（节点 13）下")
	_check(main._history.nodes[13]["children"] == ([21] as Array[int]), "B 第 2 步下的旧分支同样被摘下")
	# 回溯后所有旧我位置都由 _log[cur - lag] 重算：等价于“退回到那一刻它们各自在哪”
	_check(main._remnant_log_idx(main._remnants[0]) == 13 and main._remnant_cell(main._remnants[0]) == Vector2i(6, 1), "回溯到第 6 步：1 号旧我位置重算为 _log[19-6]=_log[13]=(6,1)")
	_check(main._remnant_log_idx(main._remnants[1]) == 7 and main._remnant_cell(main._remnants[1]) == Vector2i(3, 4), "回溯到第 6 步：2 号旧我位置重算为 _log[19-12]=_log[7]=(3,4)")
	# B 走一步：三个旧我各自沿 _log 前进一步
	await _walk(main, [Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(2, 2) and main._sok.moves == 7, "B 走到 (2,2)，步数 7")
	_check(main._remnant_cell(main._remnants[0]) == Vector2i(5, 1) and main._remnant_log_idx(main._remnants[0]) == 14, "1 号旧我跟到 _log[14]=(5,1)")
	_check(main._remnant_cell(main._remnants[1]) == Vector2i(4, 4) and main._remnant_log_idx(main._remnants[1]) == 8, "2 号旧我跟到 _log[8]=(4,4)")
	_check(main._remnant_cell(main._remnants[2]) == Vector2i(6, 1) and main._remnant_log_idx(main._remnants[2]) == 13, "3 号旧我跟到 _log[13]=(6,1)")
	_check(main._remnants.size() == 3, "这一步没有新分叉")
	# 重来：全部清空
	main._on_restart()
	await process_frame
	_check(main._remnants.is_empty() and main._remnant_counter == 0 and main._rewind_events.is_empty() and main._fork_fx.is_empty(), "重来清空所有旧我、回溯事件与分叉特效")
	_check(main._log == ([Vector2i(2, 2)] as Array[Vector2i]), "重来后 _log 只剩开局站位")
	_check(main._history.nodes.size() == 1 and main._history.current == 0, "重来清空历史树")
	_check(main._sok.moves == 0 and main._sok.player == Vector2i(2, 2), "重来后棋盘复位")
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "重来后不弹浮层")
	main.queue_free()
	await process_frame

	# =====================================================================
	# 2) 旧我推动当前的自己（被推后 _log 回写最终站位）；到回溯点分叉；回溯让所有旧我位置重算
	# =====================================================================
	main = await _spawn_custom(LEGACY_L1_ROWS)
	await _walk(main, [Sokoban.LEFT, Sokoban.UP, Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(2, 1) and main._sok.moves == 3, "准备：测试地图 A 走 L-U-R 到 (2,1)")
	_check(main._history.nodes[1]["player"] == Vector2i(1, 2) and main._history.nodes[3]["player"] == Vector2i(2, 1), "准备：第 1 步 (1,2)、第 3 步 (2,1)")
	_check(main._log == ([Vector2i(2, 2), Vector2i(1, 2), Vector2i(1, 1), Vector2i(2, 1)] as Array[Vector2i]), "准备：_log = (2,2)→(1,2)→(1,1)→(2,1)")
	main._on_tab_pressed()
	await process_frame
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 1 and main._preview_node()["player"] == Vector2i(1, 2), "回溯光标停在 A 第 1 步 (1,2)")
	_check(main._sok.player == Vector2i(2, 1) and main._sok.moves == 3, "回溯预览时玩家仍留在原地 (2,1)")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and main._sok.player == Vector2i(2, 1) and main._sok.moves == 1, "回溯到第 1 步：B 留在原地 (2,1)，步数 1")
	var gp: Dictionary = main._remnants[0]
	_check(int(gp["num"]) == 1 and int(gp["lag"]) == 2 and int(gp["start"]) == 1, "推动测试：1 号旧我落后 2 步、从 _log[1] 出发")
	_check(main._remnant_cell(gp) == Vector2i(1, 2), "推动测试：1 号旧我从第 1 步的 (1,2) 出发")
	_check(main._rewind_events.size() == 1 and int(main._rewind_events[0]["t"]) == 3 and int(main._rewind_events[0]["x"]) == 1, "推动测试：回溯事件 = 回溯点 _log[3]、目标 _log[1]")
	await _walk(main, [Sokoban.DOWN])
	_check(main._sok.player == Vector2i(2, 2) and main._sok.moves == 2 and main._remnant_log_idx(gp) == 2 and main._remnant_cell(gp) == Vector2i(1, 1), "推动测试：B 走到 (2,2)；旧我跟到 _log[2]=(1,1)")
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(3, 1) and main._sok.moves == 3, "推动测试：B 回到 (2,1) 时被旧我向右推到 (3,1)")
	_check(main._remnant_cell(gp) == Vector2i(2, 1) and main._remnant_log_idx(gp) == 3, "推动测试：旧我落到回溯点 _log[3]=(2,1)")
	_check(main._log == ([Vector2i(2, 2), Vector2i(1, 2), Vector2i(1, 1), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 1)] as Array[Vector2i]), "推动测试：_log 第 6 项回写为被推后的最终站位 (3,1)")
	_check(main._remnants.size() == 2 and main._remnant_counter == 2, "推动测试：落脚在回溯点 _log[3] → 立刻分叉出 2 号旧我")
	var gp2: Dictionary = main._remnants[1]
	_check(int(gp2["num"]) == 2 and int(gp2["lag"]) == 4 and int(gp2["start"]) == 1 and main._remnant_cell(gp2) == Vector2i(1, 2), "推动测试：2 号旧我从 _log[1]=(1,2) 出发，落后 4 步")
	_check(main._sok.boxes == ([Vector2i(3, 2)] as Array[Vector2i]) and not main._sok.won, "推动测试：箱子没被碰到、未通关")
	_check(main._history.nodes[5]["player"] == Vector2i(2, 2) and main._history.nodes[6]["player"] == Vector2i(3, 1), "推动测试：历史节点记录的是旧我推完后的最终站位")
	_check(main._can_undo() and not main._undo_btn.disabled, "推动测试：旧我推动后撤销仍可用")
	main._on_undo()
	await process_frame
	_check(main._sok.player == Vector2i(2, 2) and main._sok.moves == 2, "推动测试：撤销后退回被推之前 (2,2)，步数 2")
	_check(main._remnants.size() == 1 and main._remnant_log_idx(main._remnants[0]) == 2 and main._remnant_cell(main._remnants[0]) == Vector2i(1, 1), "推动测试：撤销后 1 号旧我退回 _log[2]=(1,1)，分叉出的 2 号一并撤回")
	_check(main._history.nodes.size() == 6 and main._history.current == 5 and main._log.size() == 5, "推动测试：撤销后历史退回 6 个节点、指针指向第 5 个、_log 回到 5 项")
	_check(not main._sok.can_undo(), "推动测试：撤销后玩家自身的撤销栈已清空（主场景撤销栈接管）")
	# 再走回来：重走，旧我再次把 B 推到 (3,1) 并再次分叉
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(3, 1) and main._sok.moves == 3, "推动测试：重走后再次被旧我推到 (3,1)")
	_check(main._history.nodes.size() == 7 and main._history.current == 6 and main._history.nodes[6]["player"] == Vector2i(3, 1), "推动测试：重走后复用被撤销的节点（共 7 个节点，记的是被推后的站位）")
	_check(main._remnants.size() == 2 and main._remnant_counter == 2 and main._remnant_cell(main._remnants[0]) == Vector2i(2, 1) and main._remnant_cell(main._remnants[1]) == Vector2i(1, 2), "推动测试：重走后 1 号落在回溯点 (2,1)、2 号在 (1,2)")

	# 回溯到被推之前（B 第 1 步，_log[4]=(2,2)）：3 号旧我从 (2,2) 出发、只落后 1 步
	main._on_tab_pressed()
	await process_frame
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 3 and main._time_path.size() == 5 and main._preview_node()["player"] == Vector2i(2, 2) and int(main._preview_node()["log_idx"]) == 4, "推动测试：光标停在 B 第 1 步 (2,2)（时间线 5 个节点：0,1,4,5,6）")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 3 and main._remnant_counter == 3, "推动测试：再回溯得到 3 号旧我")
	var gp3: Dictionary = main._remnants[2]
	_check(int(gp3["num"]) == 3 and int(gp3["lag"]) == 1 and int(gp3["start"]) == 4 and main._remnant_cell(gp3) == Vector2i(2, 2), "推动测试：3 号旧我从 _log[4]=(2,2) 出发，落后 1 步")
	_check(main._sok.player == Vector2i(3, 1) and main._sok.moves == 2, "推动测试：B 仍留在原地 (3,1)，步数 2")
	_check(main._remnant_cell(gp) == Vector2i(2, 1) and main._remnant_cell(gp2) == Vector2i(1, 2), "推动测试：回溯让 1 号重算到 _log[3]=(2,1)、2 号到 _log[1]=(1,2)")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.player == Vector2i(2, 1) and main._sok.moves == 3, "推动测试：B 向左走到 (2,1)，步数 3")
	_check(main._remnant_cell(main._remnants[0]) == Vector2i(2, 2), "推动测试：1 号旧我跟到 _log[4]=(2,2)")
	_check(main._remnant_cell(main._remnants[1]) == Vector2i(1, 1), "推动测试：2 号旧我跟到 _log[2]=(1,1)")
	_check(main._remnant_cell(main._remnants[2]) == Vector2i(3, 1), "推动测试：3 号旧我跟到 _log[5]=(3,1)（不相邻的斜向跳动直接落到落点）")
	_check(main._remnants.size() == 4 and main._remnant_counter == 4, "推动测试：3 号落脚在回溯点 _log[5]=(3,1) → 立刻分叉出 4 号")
	var gp4: Dictionary = main._remnants[3]
	_check(int(gp4["num"]) == 4 and int(gp4["lag"]) == 2 and int(gp4["start"]) == 4 and main._remnant_cell(gp4) == Vector2i(2, 2), "推动测试：4 号旧我从目标 _log[4]=(2,2) 出发，落后 2 步")
	_check(main._history.nodes.size() == 9 and main._history.nodes[main._history.current]["player"] == Vector2i(2, 1), "推动测试：历史照常记下这一步的最终站位 (2,1)（新分叉节点 7 之后是移动节点 8）")
	_check(main._log.size() == 7, "推动测试：_log 增至 7 项")
	main.queue_free()
	await process_frame

	# =====================================================================
	# 3) 旧我把箱子顶到墙上 → 箱子爆炸；分叉 + 强制推动链（回溯到第 0 步，旧我沿 _log 重走 A 的推箱路线）
	# =====================================================================
	main = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(5, 2) and main._sok.moves == 3 and main._sok.pushes == 3 and main._sok.boxes == ([Vector2i(6, 2), Vector2i(3, 3)] as Array[Vector2i]), "准备：A 把上方箱子一路推到贴墙的 (6,2)")
	main._on_tab_pressed()
	await process_frame
	for i in 3:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 0 and main._preview_node()["player"] == Vector2i(2, 2), "爆炸测试：光标退到第 0 步")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and main._sok.moves == 0 and main._sok.pushes == 0, "爆炸测试：回溯到第 0 步，步数/推数归 0")
	var ge: Dictionary = main._remnants[0]
	_check(int(ge["lag"]) == 3 and int(ge["start"]) == 0 and main._remnant_cell(ge) == Vector2i(2, 2), "爆炸测试：1 号旧我落后 3 步，从开局 (2,2) 出发")
	_check(main._sok.player == Vector2i(5, 2) and main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "爆炸测试：世界回到开局箱子分布，B 留在原地 (5,2)")
	# B 走到 (6,2)（此刻那里没有箱子）→ 之后让旧我在这一步落脚前把箱子推过来，再由旧我顶到墙上
	await _walk(main, [Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(6, 2) and main._sok.boxes == ([Vector2i(4, 2), Vector2i(3, 3)] as Array[Vector2i]), "爆炸测试：B 走到 (6,2)；1 号旧我把箱子 (3,2)→(4,2)")
	_check(main._remnant_cell(ge) == Vector2i(3, 2) and main._remnant_log_idx(ge) == 1, "爆炸测试：旧我落在 _log[1]=(3,2)")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.player == Vector2i(6, 2) and main._sok.boxes == ([Vector2i(5, 2), Vector2i(3, 3)] as Array[Vector2i]), "爆炸测试：旧我把箱子推到 (5,2)，顺手把站在 (5,2) 的 B 顶到 (6,2)")
	_check(main._log[5] == Vector2i(6, 2) and main._remnant_cell(ge) == Vector2i(4, 2), "爆炸测试：_log[5] 回写为被推后的站位 (6,2)；旧我到 (4,2)")
	_check(main._remnants.size() == 1 and main._sok.moves == 2, "爆炸测试：还没到回溯点，旧我仍只有 1 个")
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(6, 1) and main._sok.moves == 3 and main._sok.boxes == ([Vector2i(6, 2), Vector2i(3, 3)] as Array[Vector2i]), "爆炸测试：B 上走到 (6,1)；旧我把箱子推到 (6,2)")
	_check(main._remnants.size() == 2 and main._remnant_counter == 2, "爆炸测试：旧我落脚在回溯点 _log[3] → 分叉出 2 号旧我")
	var ge2: Dictionary = main._remnants[1]
	_check(int(ge2["lag"]) == 6 and int(ge2["start"]) == 0 and main._remnant_cell(ge2) == Vector2i(2, 2), "爆炸测试：2 号旧我落后 6 步，从开局 (2,2) 出发")
	await _walk(main, [Sokoban.LEFT])
	# 箱子爆炸当什么都没发生：那只箱子从盘面消失，玩家照常自由移动，不判负、不重开。
	_check(main._sok.moves == 4 and main._sok.player == Vector2i(5, 1), "爆炸测试：旧我把 (6,2) 的箱子顶到墙上爆炸，玩家照常走完这步到 (5,1)，步数 4 不清零")
	_check(main._sok.boxes == ([Vector2i(3, 3)] as Array[Vector2i]) and main._sok.box_count() == 1, "爆炸测试：被顶到墙的箱子爆炸消失，只剩一只箱子 (3,3)")
	_check(not main._sok.won, "爆炸测试：箱子数少于终点数但不再判负，玩家仍可继续")
	_check(main._remnant_cell(ge) == Vector2i(6, 2) and main._remnant_cell(ge2) == Vector2i(3, 2), "爆炸测试：1 号旧我走到 (6,2)（就是这一步把箱子顶爆的），2 号跟到 (3,2)")
	_check(main._toast_text.find("箱子爆炸") != -1 and main._toast_text.find("过去的自己") != -1, "爆炸测试：提示过去的自己把箱子顶到了墙上：箱子爆炸")
	main.queue_free()
	await process_frame

	# =====================================================================
	# 4) 旧我把当前的自己顶到墙上 → 挤爆：不重开、不弹窗，玩家定住（死亡），只能 Z 撤回或 R 重开
	# =====================================================================
	main = await _spawn_custom(LEGACY_L1_ROWS)
	await _walk(main, [Sokoban.LEFT, Sokoban.UP, Sokoban.RIGHT, Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(3, 1) and main._sok.moves == 4, "准备：测试地图 A 走 L-U-R-R 到 (3,1)")
	main._on_tab_pressed()
	await process_frame
	for i in 4:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 0 and main._moves_value.text == "1/5", "挤爆测试：光标能一直退到第 0 步（1/5）")
	_check(main._preview_active() and main._preview_node()["player"] == Vector2i(2, 2) and int(main._preview_node()["moves"]) == 0, "挤爆测试：第 0 步预览是开局盘面")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and main._sok.player == Vector2i(3, 1) and main._sok.moves == 0, "挤爆测试：回溯到第 0 步，世界回到开局，B 留在原地 (3,1)，步数归 0")
	var gc: Dictionary = main._remnants[0]
	_check(int(gc["lag"]) == 4 and int(gc["start"]) == 0, "挤爆测试：1 号旧我落后 4 步，从开局 _log[0] 出发")
	_check(main._remnant_cell(gc) == Vector2i(2, 2) and main._sok.boxes == ([Vector2i(3, 2)] as Array[Vector2i]), "挤爆测试：旧我从开局位置 (2,2) 出发，箱子是开局分布")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.player == Vector2i(2, 1) and main._sok.moves == 1 and main._remnant_log_idx(gc) == 1 and main._remnant_cell(gc) == Vector2i(1, 2), "挤爆测试：B 走到 (2,1)，旧我跟到 _log[1]=(1,2)")
	await _walk(main, [Sokoban.LEFT])
	_check(main._view == 0, "挤爆测试：触发后不在时间模式")
	_check(main._dead == true, "挤爆测试：玩家被顶到墙上后进入死亡状态（不自动重开）")
	_check(main._sok.player == Vector2i(1, 1) and main._sok.boxes == ([Vector2i(3, 2)] as Array[Vector2i]), "挤爆测试：玩家停在挤爆处 (1,1)，箱子不变")
	_check(main._sok.moves == 2, "挤爆测试：步数不清零（moves 仍为 2）")
	_check(main._toast_text.find("挤爆") != -1 and main._toast_text.find("按 Z 撤回") != -1, "挤爆测试：提示被旧我挤爆，可按 Z 撤回或 R 重开")
	_check(main._overlay_mode == "" and main._moves_title.text == "步数", "挤爆测试：没有弹出浮层，HUD 仍是普通模式")
	# 死亡状态：方向键无效，玩家动不了
	await _walk(main, [Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(1, 1) and main._sok.moves == 2, "挤爆测试：死亡状态下方向键无效，玩家仍停在 (1,1)")
	# 按 Z 撤回：回到挤爆前一步，解除死亡
	main._handle_key(_key(KEY_Z))
	await process_frame
	_check(main._dead == false and main._sok.player == Vector2i(2, 1) and main._sok.moves == 1, "挤爆测试：按 Z 撤回后解除死亡，玩家回到挤爆前的 (2,1)，步数 1")
	_check(main._remnants.size() == 1 and main._remnant_cell(main._remnants[0]) == Vector2i(1, 2), "挤爆测试：撤回后旧我也退回 (1,2)")
	main.queue_free()
	await process_frame

	# =====================================================================
	# 5) 回溯到“箱子正压在你脚下”的步：箱子不挤爆也不挪开，人直接站在箱子上（再走一步就下来，箱子留在原地）
	# =====================================================================
	main = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.LEFT])
	_check(main._sok.player == Vector2i(3, 2) and main._sok.moves == 3 and main._sok.pushes == 2 and main._sok.boxes == ([Vector2i(5, 2), Vector2i(3, 3)] as Array[Vector2i]), "准备：A 把上方箱子推到 (5,2)，自己回到 (3,2)（那里开局时是箱子）")
	main._on_tab_pressed()
	await process_frame
	for i in 3:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 0 and main._preview_node()["boxes"] == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "站箱子测试：光标退到第 0 步，开局箱子在 (3,2)")
	_check(main._preview_stands_on_box(), "站箱子测试：第 0 步箱子正压在玩家脚下 → 标为会站在箱子上")
	_check(main._sok.player == Vector2i(3, 2) and main._sok.boxes == ([Vector2i(5, 2), Vector2i(3, 3)] as Array[Vector2i]), "站箱子测试：回溯预览时真实盘面没变")
	_check(main._toast_text.find("挤爆") == -1, "站箱子测试：预览阶段不弹挤爆提示")
	# 在这一步按 Enter：确认回溯 → 脚下的箱子照常保留，人直接站在箱子上，旧我从第 0 步出发
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._view == 0 and main._remnants.size() == 1 and main._remnant_counter == 1, "站箱子测试：确认回溯成功，回到普通模式并生成 1 号旧我")
	_check(main._sok.player == Vector2i(3, 2) and main._sok.moves == 0 and main._sok.pushes == 0, "站箱子测试：玩家留在原地 (3,2)，步数与推箱数回到第 0 步")
	_check(main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]) and main._sok.box_count() == 2 and main._sok.box_index_at(Vector2i(3, 2)) != -1, "站箱子测试：脚下那只箱子没有消失、也没有被挤开，两只箱子都在原位")
	_check(main._sok.is_player_on_box(), "站箱子测试：玩家正站在箱子上")
	_check(main._blasts.is_empty(), "站箱子测试：不播放爆炸特效")
	var gc5: Dictionary = main._remnants[0]
	_check(int(gc5["lag"]) == 3 and int(gc5["start"]) == 0 and main._remnant_cell(gc5) == Vector2i(2, 2), "站箱子测试：1 号旧我落后 3 步，从开局位置 (2,2) 出发")
	_check(main._toast_text.find("站在了脚下的箱子上") != -1 and main._toast_text.find("第 0 步") != -1 and main._toast_text.find("落后你 3 步") != -1, "站箱子测试：提示你留在原地、站在了脚下的箱子上，并说明旧我落后 3 步")
	_check(main._toast_text.find("挤爆") == -1, "站箱子测试：不再提示挤爆")
	_check(not main._sok.won and main._overlay_mode == "", "站箱子测试：站上箱子不算通关，不弹胜利面板")
	_check(main._history.nodes.size() == 5 and main._history.current == 4, "站箱子测试：历史树在第 0 步下挂出新分叉（共 5 个节点）")
	_check(main._history.nodes[4]["player"] == Vector2i(3, 2) and main._history.nodes[4]["boxes"] == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]) and int(main._history.nodes[4]["moves"]) == 0, "站箱子测试：分叉节点记录“箱子都在原位、玩家站在箱子上”的盘面")
	_check(main._undo_stack.size() == 4, "站箱子测试：撤销栈含 A 的 3 步 + 回溯本身，共 4 项")
	# 站在箱子上再走一步（直接驱动盘面逻辑，单独验证“人下来、箱子不动”）：人走下来，箱子留在原地
	var off_res: Dictionary = main._sok.try_move(Sokoban.LEFT)
	_check(off_res["moved"] and main._sok.player == Vector2i(2, 2), "离箱测试：站在箱子上的玩家向左走一步，人来到 (2,2)")
	_check(not main._sok.is_player_on_box() and main._sok.box_index_at(Vector2i(3, 2)) != -1 and main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "离箱测试：走下来后箱子留在原地 (3,2)，没有被带走")
	# 撤销这次回溯：回到原时间线，箱子回到 (5,2)
	main._on_undo()
	await process_frame
	_check(main._sok.player == Vector2i(3, 2) and main._sok.moves == 3 and main._sok.pushes == 2 and main._sok.boxes == ([Vector2i(5, 2), Vector2i(3, 3)] as Array[Vector2i]) and not main._sok.is_player_on_box(), "站箱子测试：撤销回溯后回到原时间线，箱子回到 (5,2)，人不再站在箱子上")
	_check(main._remnants.is_empty() and main._blasts.is_empty() and main._rewind_events.is_empty() and main._log.size() == 4, "站箱子测试：撤销后旧我、回溯事件清空，_log 回到 4 项")
	_check(main._history.nodes.size() == 4 and main._history.current == 3, "站箱子测试：撤销后历史树回到 A 的 4 个节点")
	# 再回溯一次：这次选第 1 步（脚下没有箱子）→ 普通回溯，人站在空地上
	main._on_tab_pressed()
	await process_frame
	for i in 2:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 1 and not main._preview_stands_on_box(), "可停测试：第 1 步玩家在 (3,2)，那一步的箱子在 (4,2)，脚下没有箱子")
	_check(main._sok.box_index_at(Vector2i(3, 2)) == -1 and main._sok.boxes == ([Vector2i(5, 2), Vector2i(3, 3)] as Array[Vector2i]), "可停测试：第 1 步的预览里 (3,2) 没有箱子")
	main._handle_time_key(_key(KEY_E))
	await process_frame
	_check(main._scrub_idx == 2 and not main._preview_stands_on_box(), "可停测试：光标可以往后走到第 2 步，同样不压脚")
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 1 and not main._preview_stands_on_box(), "可停测试：回到第 1 步")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and main._sok.player == Vector2i(3, 2) and main._sok.moves == 1 and main._sok.pushes == 1, "可停测试：第 1 步确认成功，玩家留在原地 (3,2)，步数回到第 1 步")
	_check(main._sok.boxes == ([Vector2i(4, 2), Vector2i(3, 3)] as Array[Vector2i]) and main._sok.box_index_at(Vector2i(3, 2)) == -1 and not main._sok.is_player_on_box(), "可停测试：回溯到第 1 步，箱子在 (4,2) 与 (3,3)，脚下没有箱子")
	_check(main._blasts.is_empty(), "可停测试：没有压脚的箱子，不播放爆炸特效")
	var go5: Dictionary = main._remnants[0]
	_check(int(go5["num"]) == 1 and int(go5["lag"]) == 2 and int(go5["start"]) == 1 and main._remnant_cell(go5) == Vector2i(3, 2), "可停测试：1 号旧我落后 2 步，从第 1 步的 (3,2) 出发")
	_check(main._toast_text.find("留在原地") != -1 and main._toast_text.find("挤爆") == -1, "可停测试：提示回溯完成且你留在原地")
	_check(main._view == 0 and main._scrub_idx == 0, "可停测试：回溯完成后回到普通模式")
	main.queue_free()
	await process_frame

	# =====================================================================
	# 6) 回溯后撤销：撤销 B 的步、撤销回溯本身（退回原时间线）、再撤销 A 的旧步
	# =====================================================================
	main = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN, Sokoban.DOWN, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.UP])
	main._on_tab_pressed()
	await process_frame
	for i in 6:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and main._sok.moves == 4 and main._history.nodes.size() == 12, "撤销回溯测试：已回溯到第 4 步并生成 1 号旧我")
	_check(main._undo_stack.size() == 11 and not main._undo_btn.disabled, "撤销回溯测试：撤销栈含 A 的 10 步 + 回溯本身，共 11 项")
	# B 走一步：旧我跟一步，压入新的撤销点
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(5, 2) and main._sok.moves == 5 and main._remnant_cell(main._remnants[0]) == Vector2i(1, 4), "撤销回溯测试：B 走一步到 (5,2)，旧我跟到 (1,4)")
	_check(main._undo_stack.size() == 12, "撤销回溯测试：撤销栈增至 12 项")
	main._on_undo()
	await process_frame
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 4, "撤销回溯测试：撤销 B 的一步，回到 (5,3) 步数 4")
	_check(main._remnants.size() == 1 and main._remnant_cell(main._remnants[0]) == Vector2i(1, 3) and main._remnant_log_idx(main._remnants[0]) == 4, "撤销回溯测试：旧我也退回 _log[4]=(1,3)")
	_check(main._history.nodes.size() == 12 and main._history.current == 11 and main._log.size() == 11, "撤销回溯测试：历史退回分叉节点 11，_log 回到 11 项")
	# 再撤销一次：把回溯本身撤销掉，原时间线（A 的 10 步）完整恢复
	main._on_undo()
	await process_frame
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10 and main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "撤销回溯测试：撤销回溯后回到 A 的第 10 步 (5,3)，步数 10")
	_check(main._remnants.is_empty() and main._remnant_counter == 0 and main._rewind_events.is_empty() and main._fork_fx.is_empty(), "撤销回溯测试：旧我、回溯事件全部撤销，编号计数归零")
	_check(main._log.size() == 11 and main._log[10] == Vector2i(5, 3), "撤销回溯测试：_log 恢复为 A 的 11 项")
	_check(main._history.nodes.size() == 11 and main._history.current == 10, "撤销回溯测试：历史树回到 A 的 11 个节点，指针指向第 10 步")
	_check(main._history.nodes[4]["children"] == ([5] as Array[int]) and main._history.path_to(10) == ([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10] as Array[int]), "撤销回溯测试：第 4 步下的旧分支重新挂回，A 的时间线完整")
	_check(main._toast_text.find("已撤销时间回溯") != -1, "撤销回溯测试：提示已撤销时间回溯")
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "撤销回溯测试：撤销后不弹浮层")
	_check(main._undo_stack.size() == 10 and not main._undo_btn.disabled, "撤销回溯测试：撤销栈还剩 A 的 10 个撤销点")
	# 继续撤销 A 的一步，再走回来
	main._on_undo()
	await process_frame
	_check(main._sok.player == Vector2i(5, 4) and main._sok.moves == 9 and main._sok.pushes == 0 and main._history.current == 9, "撤销回溯测试：再撤销一步回到 A 的第 9 步 (5,4)，步数 9")
	_check(main._history.nodes.size() == 10 and main._log.size() == 10, "撤销回溯测试：历史树快照随撤销退回 10 个节点，_log 退回 10 项")
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(5, 3) and main._sok.moves == 10 and main._history.current == 10 and main._history.nodes.size() == 11, "撤销回溯测试：重走一步生成新节点回到第 10 步")
	# 撤销回溯后可以再次回溯，编号重新从 1 开始，落后仍是 6 步
	main._on_tab_pressed()
	await process_frame
	for i in 6:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and int(main._remnants[0]["num"]) == 1 and int(main._remnants[0]["lag"]) == 6, "撤销回溯测试：再次回溯得到新的 1 号旧我（落后 6 步）")
	_check(main._sok.moves == 4 and main._sok.player == Vector2i(5, 3), "撤销回溯测试：再次回溯后 B 留在 (5,3)，步数回到 4")
	main.queue_free()
	await process_frame


## 把“玩家 + 箱子分布”编码成紧凑的唯一键（箱子按序排序后拼接），用于 BFS 去重。
func _bkey(p: Vector2i, boxes: Array) -> String:
	var arr: Array = []
	for b in boxes:
		arr.append(b.x * 4096 + b.y)
	arr.sort()
	return "%d|%s" % [p.x * 4096 + p.y, str(arr)]


## 只用普通推箱规则（不涉及回溯 / 副本）穷举所有可达状态，判断是否存在通关状态。
## 单向门也算墙：玩家跨边、推箱跨边都要顺着门的箭头才过得去。
## 状态空间可能很大（如第 8 关 7×7 带 8 扇门），超过 MAX_STATES 就保守判定为“未找到普通解”。
func _normal_win_possible(rows: Array, doors: Array = []) -> bool:
	const MAX_STATES := 120000
	var s: Sokoban = SokobanScript.new()
	s.load_level(rows, doors)
	var start_boxes: Array = []
	for b in s.boxes:
		start_boxes.append(b)
	var seen: Dictionary = {}
	seen[_bkey(s.player, start_boxes)] = true
	var queue: Array = [{"player": s.player, "boxes": start_boxes}]
	var dirs: Array = [Sokoban.UP, Sokoban.DOWN, Sokoban.LEFT, Sokoban.RIGHT]
	while not queue.is_empty():
		if seen.size() > MAX_STATES:
			return false
		var cur: Dictionary = queue.pop_front()
		var p: Vector2i = cur["player"]
		var boxes: Array = cur["boxes"]
		for d in dirs:
			var t: Vector2i = p + d
			if s.is_wall(t) or s.door_blocks(p, d):
				continue
			var nb: Array = boxes.duplicate()
			var bi: int = nb.find(t)
			if bi != -1:
				var beyond: Vector2i = t + d
				if s.is_wall(beyond) or nb.has(beyond) or s.door_blocks(t, d):
					continue
				nb[bi] = beyond
			if s.is_player_goal(t):
				var all_on := true
				for b in nb:
					if not s.is_goal(b):
						all_on = false
						break
				if all_on:
					return true
			var key: String = _bkey(t, nb)
			if seen.has(key):
				continue
			seen[key] = true
			queue.append({"player": t, "boxes": nb})
	return false


func _test_tutorial_hints() -> void:
	var main: Node = await _spawn_main(0)
	_check(main._level_index == 0, "教学悬浮窗测试：从第 1 关开始")
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 1 关：不弹教学悬浮窗")
	_check(main._level_label.text == "第 1 关 · 上右下左", "关卡标题只写“第 1 关 · 名称”，不带 /6")
	for i in [1, 2]:
		main._on_level_selected(i)
		await process_frame
		_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 %d 关：不弹教学悬浮窗" % (i + 1))
		_check(main._level_label.text == "第 %d 关 · %s" % [i + 1, LevelsScript.LIST[i]["name"]], "第 %d 关：关卡标题不带总数" % (i + 1))
	# 第 4 关：进入即弹出悬浮窗教学，告诉玩家可以按 Tab 回溯时间
	main._on_level_selected(3)
	await process_frame
	_check(main._level_index == 3 and main._overlay_mode == "tutorial" and main._tutorial_panel.visible and main._dim.visible, "第 4 关：弹出时间回溯教学悬浮窗")
	_check(main._tutorial_title.text == "时间回溯" and main._tutorial_sub.text.find("关卡不可能完成") != -1, "第 4 关教学窗：标题「时间回溯」、副标题「关卡不可能完成？」")
	_check(main._tutorial_key_cap.text == "Tab / C" and main._tutorial_key_text.text.find("滚轮") != -1, "第 4 关教学窗：键帽 Tab / C、按键标签说明 Q/E/滚轮")
	_check(main._tutorial_body.text.find("Tab") != -1 and main._tutorial_body.text.find("回溯") != -1, "教学悬浮窗提示玩家可以按 Tab 回溯时间")
	_check(main._tutorial_body.text.find("Q 向过去") != -1 and main._tutorial_body.text.find("E 向未来") != -1 and main._tutorial_body.text.find("Enter 或空格确认") != -1, "教学悬浮窗说明 Q 过去 / E 未来 / Enter 空格确认的操作")
	_check(main._tutorial_body.text.find("所有物体会回到那一步") != -1 and main._tutorial_body.text.find("留在原地") != -1, "教学悬浮窗说明所有物体回到那一步、只有玩家留在原地")
	_check(main._tutorial_body.text.find("被跳过的那段路会留下一个旧我") != -1 and main._tutorial_body.text.find("落后你几步") != -1 and main._tutorial_body.text.find("复刻这次回溯") != -1 and main._tutorial_body.text.find("再生出一个新副本") != -1, "教学悬浮窗说明被跳过的那段路留下旧我、落后几步跟着你、走到回溯点会复刻回溯再生出一个新副本")
	_check(main._tutorial_body.text.find("站在那只箱子上") != -1 and main._tutorial_body.text.find("压在你脚下") != -1 and main._tutorial_body.text.find("箱子留在原地") != -1, "教学悬浮窗说明回溯时若箱子压在脚下会站在箱子上（再走一步就下来，箱子留在原地）")
	_check(main._tutorial_body.text.find("挤爆") == -1, "教学悬浮窗不再提挤爆箱子")
	_check(main._level_label.text == "第 4 关 · 无解谜题", "第 4 关：关卡标题只写第几关与关卡名")
	# 教学窗打开时不能走动
	main._input_dir(Sokoban.UP)
	await process_frame
	_check(main._sok.moves == 0 and main._sok.player == Vector2i(1, 2), "教学悬浮窗打开时方向键不能走动（第 4 关玩家在 (1,2)）")
	main._do_move(Sokoban.UP)
	await process_frame
	_check(main._sok.moves == 0, "教学悬浮窗打开时 _do_move 也不生效")
	# Enter 关闭
	main._handle_key(_key(KEY_ENTER))
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible and not main._dim.visible, "按 Enter 关闭教学悬浮窗")
	# 关掉后正常移动，Tab 可以进入时间模式
	await _walk(main, [Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT])
	_check(main._sok.moves == 3, "关闭教学窗后可以正常移动")
	main._on_tab_pressed()
	await process_frame
	_check(main._view == 1, "第 4 关：关闭教学窗后可以按 Tab 进入时间模式")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._view == 0, "Esc 退出时间模式")
	# 网页上 Tab 会被浏览器抢走：按 C 也能进入时间模式
	main._handle_key(_key(KEY_C))
	await process_frame
	_check(main._view == 1, "第 4 关：按 C 也能进入时间模式（Tab 的替代键）")
	main._handle_time_key(_key(KEY_C))
	await process_frame
	_check(main._view == 0, "时间模式里按 C 也能退出（C 与 Tab 开关对称）")
	# 重新进入第 4 关会再次弹出；Esc 也能关
	main._on_level_selected(3)
	await process_frame
	_check(main._overlay_mode == "tutorial" and main._tutorial_panel.visible, "再次进入第 4 关仍会弹出教学悬浮窗")
	main._handle_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "按 Esc 关闭教学悬浮窗")
	# 教学窗里直接按 Tab：关窗并尝试进入时间回溯（还没走过时只提示先走几步）
	main._on_level_selected(3)
	await process_frame
	main._handle_key(_key(KEY_TAB))
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "教学窗里按 Tab 会关闭悬浮窗")
	_check(main._view == 1 and main._toast_text.find("还没走过一步") != -1, "教学窗里按 Tab 会尝试进入时间模式（未走过时提示先走几步）")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	# 第 5 关：弹出“因果效应”教学悬浮窗（平时推不动两个箱子，回溯后记录连锁推动）
	main._on_level_selected(4)
	await process_frame
	_check(main._level_index == 4 and main._overlay_mode == "tutorial" and main._tutorial_panel.visible and main._dim.visible, "第 5 关：弹出因果效应教学悬浮窗")
	_check(main._tutorial_title.text == "因果效应" and main._tutorial_sub.text.find("历史不可违逆") != -1, "第 5 关教学窗：标题与副标题")
	_check(main._tutorial_key_cap.text == "旧我" and main._tutorial_key_text.text == "连锁推动", "第 5 关教学窗：标签为“旧我 / 连锁推动”，不再显示 Tab 键帽")
	_check(main._tutorial_body.text.find("只能推动 1 个箱子") != -1 and main._tutorial_body.text.find("推不动") != -1, "第 5 关教学窗：平时一次只能推 1 个箱子，两个箱子连在一起推不动")
	_check(main._tutorial_body.text.find("因果效应") != -1 and main._tutorial_body.text.find("几个箱子") != -1 and main._tutorial_body.text.find("连锁") != -1, "第 5 关教学窗：回溯后的记录因因果效应不看阻挡，几个箱子都会被连锁推动")
	_check(main._tutorial_body.text.find("爆炸") != -1 and main._tutorial_body.text.find("失败") != -1, "第 5 关教学窗：说明顶墙后果（箱子爆炸 / 自己爆炸失败）")
	_check(main._level_label.text == "第 5 关 · 因果效应", "第 5 关：关卡标题只写第几关与关卡名")
	# 教学窗打开时不能走动；Esc 关闭
	main._input_dir(Sokoban.UP)
	await process_frame
	_check(main._sok.moves == 0 and main._sok.player == Vector2i(2, 2), "第 5 关教学窗打开时方向键不能走动")
	main._handle_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 5 关：按 Esc 关闭因果效应教学悬浮窗")
	# 第 5 关教学窗里直接按 Tab：关窗并尝试进入时间模式（未走过时提示先走几步）
	main._on_level_selected(4)
	await process_frame
	main._handle_key(_key(KEY_TAB))
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 5 关教学窗里按 Tab 会关闭悬浮窗")
	_check(main._view == 1 and main._toast_text.find("还没走过一步") != -1, "第 5 关教学窗里按 Tab 会尝试进入时间模式")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	# 重来（R）不会再次弹教学窗
	main._on_restart()
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 5 关按 R 重来不重复弹教学窗")
	# 第 6 关不弹教学窗
	main._on_level_selected(5)
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 6 关：不弹教学悬浮窗")
	_check(main._level_label.text == "第 6 关 · 不早不晚", "第 6 关：关卡标题不带总数")
	# 第 7 关：不弹教学窗（单向门教学已删除，改为纯游戏内机制）
	main._on_level_selected(6)
	await process_frame
	_check(main._level_index == 6 and main._overlay_mode == "" and not main._tutorial_panel.visible, "第 7 关：不弹教学悬浮窗")
	_check(main._level_label.text == "第 7 关 · 有去无回", "第 7 关：关卡标题只写第几关与关卡名")
	_check(main._sok.doors.size() == 2 and main._sok.width == 11, "第 7 关：已加载带两扇单向门的 11 列盘面")
	# 第 8 关（脉冲星阵）不弹教学窗
	main._on_level_selected(7)
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 8 关（脉冲星阵）：不弹教学悬浮窗")
	_check(main._level_label.text == "第 8 关 · 脉冲星阵", "第 8 关：关卡标题只写第几关与关卡名")
	_check(main._sok.doors.is_empty() and main._sok.width == 6, "第 8 关：已加载 6×6、无单向门的盘面")
	# 第 9 关（同步执行，最终关）不弹教学窗
	main._on_level_selected(8)
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "第 9 关（同步执行）：不弹教学悬浮窗")
	_check(main._level_label.text == "第 9 关 · 同步执行", "第 9 关：关卡标题只写第几关与关卡名")
	_check(main._sok.doors.size() == 8 and main._sok.width == 7, "第 9 关：已加载 7×7、八扇单向门的盘面")
	main.queue_free()
	await process_frame


func _test_save_migration() -> void:
	# 旧版（4 关）存档没有 level_count：关卡总数对不上就清空进度，不沿用错位的通关记录
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "cleared_0", true)
	cfg.set_value("progress", "best_0", 4)
	cfg.save("user://redivider_save.cfg")
	var packed: PackedScene = load("res://scenes/main.tscn")
	_check(packed != null, "存档版本测试：main.tscn 可加载")
	if packed == null:
		return
	var main: Node = packed.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(not main._cleared[0] and main._best_moves[0] == 0, "旧版存档（关卡数不一致）不会沿用，进度已重置")
	# 上一版六关（关卡数相同、但没有 save_version）：关卡已重排，进度同样作废
	var stale := ConfigFile.new()
	stale.set_value("progress", "level_count", 6)
	stale.set_value("progress", "cleared_4", true)
	stale.set_value("progress", "best_4", 0)
	stale.save("user://redivider_save.cfg")
	main.queue_free()
	await process_frame
	main = packed.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(not main._cleared[4] and main._best_moves[4] == 0, "上一版六关存档（无版本号）在关卡重排后作废")
	# 关卡数相同（8 关）但没有 save_version：同样作废
	var same := ConfigFile.new()
	same.set_value("progress", "level_count", 8)
	same.set_value("progress", "cleared_0", true)
	same.set_value("progress", "best_0", 5)
	same.save("user://redivider_save.cfg")
	main.queue_free()
	await process_frame
	main = packed.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(not main._cleared[0] and main._best_moves[0] == 0, "八关存档（无版本号）在缺版本号时同样作废")
	# 新存档写入关卡数与版本号；重新加载后进度保留
	main._cleared[0] = true
	main._best_moves[0] = 4
	main._save_progress()
	main.queue_free()
	await process_frame
	main = packed.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	_check(main._cleared[0] and main._best_moves[0] == 4, "新版存档（关卡数一致）正常保留进度")
	main.queue_free()
	await process_frame


func _test_space_confirm() -> void:
	# 1) 时间模式：空格和 Enter 一样可以确认回溯
	var main: Node = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN])
	main._on_tab_pressed()
	await process_frame
	main._handle_time_key(_key(KEY_SPACE))
	await process_frame
	_check(main._view == 1 and main._remnants.is_empty() and main._toast_text.find("先按 Q") != -1, "光标在现在时按空格不会回溯，只提示先回到更早")
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 1, "按两次 E 光标退回第 1 步")
	main._handle_time_key(_key(KEY_SPACE))
	await process_frame
	_check(main._view == 0 and main._remnants.size() == 1 and int(main._remnants[0]["lag"]) == 2 and main._remnant_cell(main._remnants[0]) == Vector2i(2, 1), "时间模式按空格确认回溯：生成落后 2 步、从 (2,1) 出发的 1 号旧我")
	_check(main._sok.moves == 1 and main._sok.player == Vector2i(1, 2), "按空格确认回溯：步数回到第 1 步、玩家留在原地 (1,2)")
	_check(main._history.nodes.size() == 5 and main._history.nodes[4]["kind"] == "jump" and int(main._history.nodes[4]["parent"]) == 1, "按空格确认回溯：历史树在第 1 步下挂出分叉节点")
	# 撤销这次回溯依然可用
	main._on_undo()
	await process_frame
	_check(main._remnants.is_empty() and main._sok.moves == 3, "按空格确认的回溯也能被撤销")
	# 2) 时间模式：空格连发（echo）不重复确认
	main._on_tab_pressed()
	await process_frame
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	var echo_ev := _key(KEY_SPACE)
	echo_ev.echo = true
	main._handle_time_key(echo_ev)
	await process_frame
	_check(main._view == 1 and main._remnants.is_empty(), "空格连发（echo）不会触发回溯确认")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	main.queue_free()
	await process_frame

	# 3) 教学悬浮窗：空格也能关闭
	main = await _spawn_main(3)
	_check(main._overlay_mode == "tutorial" and main._tutorial_panel.visible, "第 4 关：进入时弹出教学悬浮窗")
	main._handle_key(_key(KEY_SPACE))
	await process_frame
	_check(main._overlay_mode == "" and not main._tutorial_panel.visible, "按空格关闭教学悬浮窗")
	_check(main._sok.moves == 0, "按空格只关闭教学窗，不会让角色走动")
	main.queue_free()
	await process_frame

	# 4) 胜利面板：空格和 Enter 一样触发主按钮（下一关）
	main = await _spawn_main(0)
	for d in [Sokoban.UP, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.LEFT]:
		main._do_move(d)
		await _walk(main, [])
	await create_timer(0.8).timeout
	_check(main._overlay_mode == "win" and main._win_panel.visible, "第 1 关通关后弹出胜利面板")
	main._handle_key(_key(KEY_SPACE))
	await process_frame
	await process_frame
	_check(main._level_index == 1 and main._overlay_mode == "", "胜利面板按空格进入下一关")
	main.queue_free()
	await process_frame


func _test_one_way_door() -> void:
	# 1) 静态工具：边键 / 两侧格子 / 方向合法性 / 序列化
	_check(Sokoban.edge_key(Vector2i(2, 2), Vector2i(3, 2)) == Vector3i(2, 2, Sokoban.EDGE_VERT), "edge_key：(2,2)-(3,2) 是 x=2,y=2 的竖边")
	_check(Sokoban.edge_key(Vector2i(3, 2), Vector2i(2, 2)) == Vector3i(2, 2, Sokoban.EDGE_VERT), "edge_key：左右顺序无关")
	_check(Sokoban.edge_key(Vector2i(2, 3), Vector2i(2, 2)) == Vector3i(2, 2, Sokoban.EDGE_HORIZ), "edge_key：(2,2)-(2,3) 是 x=2,y=2 的横边")
	_check(Sokoban.edge_key(Vector2i(2, 2), Vector2i(4, 2)) == Vector3i(-999, -999, -1), "edge_key：不相邻的格子返回非法键")
	_check(Sokoban.edge_key(Vector2i(2, 2), Vector2i(3, 3)) == Vector3i(-999, -999, -1), "edge_key：斜对角不是边")
	var ec: Array[Vector2i] = Sokoban.edge_cells(Vector3i(2, 2, Sokoban.EDGE_VERT))
	_check(ec == ([Vector2i(2, 2), Vector2i(3, 2)] as Array[Vector2i]), "edge_cells：竖边两侧是 (2,2) 与 (3,2)")
	ec = Sokoban.edge_cells(Vector3i(2, 2, Sokoban.EDGE_HORIZ))
	_check(ec == ([Vector2i(2, 2), Vector2i(2, 3)] as Array[Vector2i]), "edge_cells：横边两侧是 (2,2) 与 (2,3)")
	_check(Sokoban.edge_cells(Vector3i(-999, -999, -1)).is_empty(), "edge_cells：非法键返回空数组")
	_check(Sokoban.valid_door_dir(Sokoban.EDGE_VERT, Sokoban.RIGHT) and Sokoban.valid_door_dir(Sokoban.EDGE_VERT, Sokoban.LEFT), "valid_door_dir：竖边只能配左右方向")
	_check(not Sokoban.valid_door_dir(Sokoban.EDGE_VERT, Sokoban.UP) and not Sokoban.valid_door_dir(Sokoban.EDGE_VERT, Sokoban.DOWN), "valid_door_dir：竖边不能配上下方向")
	_check(Sokoban.valid_door_dir(Sokoban.EDGE_HORIZ, Sokoban.UP) and Sokoban.valid_door_dir(Sokoban.EDGE_HORIZ, Sokoban.DOWN), "valid_door_dir：横边只能配上下方向")
	_check(not Sokoban.valid_door_dir(Sokoban.EDGE_HORIZ, Sokoban.RIGHT) and not Sokoban.valid_door_dir(9, Sokoban.RIGHT), "valid_door_dir：横边不能配左右方向、轴号非法也不行")
	var pd: Dictionary = Sokoban.parse_door_entry([2, 2, 0, 1, 0])
	_check(not pd.is_empty() and pd["key"] == Vector3i(2, 2, Sokoban.EDGE_VERT) and pd["dir"] == Sokoban.RIGHT, "parse_door_entry：[2,2,0,1,0] → 竖边 (2,2)-(3,2) 允许向右")
	_check(not Sokoban.parse_door_entry([2, 2, 1, 0, -1]).is_empty() and Sokoban.parse_door_entry([2, 2, 1, 0, -1])["dir"] == Sokoban.UP, "parse_door_entry：[2,2,1,0,-1] → 横边允许向上")
	_check(Sokoban.parse_door_entry([2, 2, 0, 0, 1]).is_empty(), "parse_door_entry：竖边配上下方向 → 非法")
	_check(Sokoban.parse_door_entry([2, 2, 0, 1]).is_empty() and Sokoban.parse_door_entry("abc").is_empty() and Sokoban.parse_door_entry(null).is_empty(), "parse_door_entry：长度不对 / 非数组 → 非法")
	_check(Sokoban.door_entry(Vector3i(2, 2, Sokoban.EDGE_VERT), Sokoban.RIGHT) == [2, 2, 0, 1, 0], "door_entry：边键 + 方向编码为 [x,y,axis,dx,dy]")

	# 2) load_level(rows, doors)：合法门生效；贴墙 / 越界 / 格式不对的门被忽略
	var s: Sokoban = SokobanScript.new()
	s.load_level([
		"#####",
		"#   #",
		"# @ #",
		"#   #",
		"#####",
	], [[2, 2, 0, 1, 0]])
	_check(s.width == 5 and s.height == 5 and s.boxes.is_empty() and s.player == Vector2i(2, 2), "带边门的盘面解析正常（门不占格子，盘面上没有门字符）")
	_check(s.doors.size() == 1 and s.is_door_edge(Vector3i(2, 2, Sokoban.EDGE_VERT)), "load_level：(2,2)-(3,2) 的竖边上有门")
	_check(s.door_dir_on_edge(Vector3i(2, 2, Sokoban.EDGE_VERT)) == Sokoban.RIGHT, "门的方向是向右")
	_check(s.door_dir_between(Vector2i(2, 2), Vector2i(3, 2)) == Sokoban.RIGHT and s.door_dir_between(Vector2i(3, 2), Vector2i(2, 2)) == Sokoban.RIGHT, "door_dir_between：两侧查同一条边，方向一致")
	_check(s.door_dir_between(Vector2i(2, 2), Vector2i(2, 3)) == Vector2i.ZERO and s.door_dir_on_edge(Vector3i(0, 0, 0)) == Vector2i.ZERO, "没有门的边：方向为零向量")
	_check(not s.door_blocks(Vector2i(2, 2), Sokoban.RIGHT) and s.door_blocks(Vector2i(3, 2), Sokoban.LEFT), "door_blocks：顺着向右不挡，从右往左被挡")
	_check(not s.door_blocks(Vector2i(2, 2), Sokoban.LEFT) and not s.door_blocks(Vector2i(2, 2), Sokoban.UP) and not s.door_blocks(Vector2i(2, 2), Sokoban.DOWN), "door_blocks：没有门的那几条边永不阻挡")
	_check(s.door_list() == [[2, 2, 0, 1, 0]], "door_list 按稳定顺序输出门数据")
	s.load_level([
		"#####",
		"#   #",
		"# @ #",
		"#   #",
		"#####",
	], [
		[1, 0, 1, 0, 1],   # 贴在顶墙 (1,0) 上 → 忽略
		[4, 4, 1, 0, 1],   # 一端在盘面外 → 忽略
		[2, 2, 0, 0, 1],   # 竖边配上下方向 → 忽略
		[2, 2, 0],         # 长度不对 → 忽略
		"oops",            # 非数组 → 忽略
	])
	_check(s.doors.is_empty(), "load_level 忽略贴在墙上、越界、格式不对的门")
	# 撤销 / 重置 / 换关：门跟着关卡走
	s.load_level([
		"#####",
		"#   #",
		"# @ #",
		"#   #",
		"#####",
	], [[2, 2, 0, 1, 0]])
	s.reset()
	_check(s.doors.size() == 1 and s.is_door_edge(Vector3i(2, 2, Sokoban.EDGE_VERT)), "reset 后单向门仍在")
	s.load_level(["#####", "# @ #", "#####"])
	_check(s.doors.is_empty(), "换成没有门的关卡后门被清空")

	# 3) 玩家跨边：顺着门的方向能过，反向过不去（相当于墙）
	s.load_level([
		"#####",
		"#   #",
		"# @ #",
		"#   #",
		"#####",
	], [[2, 2, 0, 1, 0]])
	var r: Dictionary = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and s.player == Vector2i(3, 2) and s.moves == 1, "玩家顺着门的方向跨过 (2,2)→(3,2)：可以通过")
	r = s.try_move(Sokoban.LEFT)
	_check(not r["moved"] and s.player == Vector2i(3, 2) and s.moves == 1, "玩家想从 (3,2) 原路回去：被同一条边的门挡住")
	r = s.try_move(Sokoban.UP)
	_check(r["moved"] and s.player == Vector2i(3, 1), "门上方的边没有门，可以正常向上走")
	r = s.try_move(Sokoban.DOWN)
	_check(r["moved"] and s.player == Vector2i(3, 2), "再向下走回 (3,2)")
	r = s.try_move(Sokoban.LEFT)
	_check(not r["moved"] and s.player == Vector2i(3, 2), "回到 (3,2) 后往左仍然被门挡住")
	_check(s.try_move(Sokoban.LEFT)["moved"] == false and s.moves == 3, "被门挡住不计步数")

	# 4) 四个方向各测一次：从一侧顺向跨到另一侧，再从另一侧逆向回来被挡
	for case in [
		[Sokoban.UP, "上"],
		[Sokoban.DOWN, "下"],
		[Sokoban.LEFT, "左"],
		[Sokoban.RIGHT, "右"],
	]:
		var d: Vector2i = case[0]
		var label: String = case[1]
		var mid := Vector2i(3, 3)
		var room: Array = ["#######", "#     #", "#     #", "#     #", "#     #", "#     #", "#######"]
		var entry: Array = Sokoban.door_entry(Sokoban.edge_key(mid, mid + d), d)
		s.load_level(room, [entry])
		s.set_state(mid, [], 0, 0)
		r = s.try_move(d)
		_check(r["moved"] and s.player == mid + d, "「%s」向门：站在门这一侧顺着方向跨过这条边" % label)
		r = s.try_move(d)
		_check(r["moved"] and s.player == mid + 2 * d, "「%s」向门：跨过之后继续往前走（前面那条边没有门）" % label)
		r = s.try_move(-d)
		_check(r["moved"] and s.player == mid + d, "「%s」向门：往回走一步到门边那一格（这一步跨的边没有门）" % label)
		r = s.try_move(-d)
		_check(not r["moved"] and s.player == mid + d, "「%s」向门：再想反向跨回这条边，被门挡住" % label)
		_check(s.door_blocks(mid + d, -d) and not s.door_blocks(mid, d), "「%s」向门：door_blocks 只挡逆向跨边" % label)
		_check(s.door_blocks(mid + d, d) == false and s.door_blocks(mid, -d) == false, "「%s」向门：旁边的其他边没有门，不挡" % label)

	# 5) 箱子与门：顺向推过门可以，逆着门推不动；箱子在门一侧被反向顶住
	s.load_level([
		"#######",
		"#@$  .#",
		"#######",
	], [[2, 1, 0, 1, 0]])
	_check(s.player == Vector2i(1, 1) and s.boxes == ([Vector2i(2, 1)] as Array[Vector2i]), "推箱测试：玩家 (1,1)、箱子 (2,1)，门在 (2,1)-(3,1) 之间朝右")
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and r["pushed"] and s.boxes == ([Vector2i(3, 1)] as Array[Vector2i]) and s.player == Vector2i(2, 1), "顺向推箱：箱子被推过朝右的门到 (3,1)，玩家站到门左侧 (2,1)")
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and r["pushed"] and s.boxes == ([Vector2i(4, 1)] as Array[Vector2i]) and s.player == Vector2i(3, 1), "顺向推箱：箱子继续推到 (4,1)，玩家跨过门到 (3,1)")
	r = s.try_move(Sokoban.RIGHT)
	_check(r["moved"] and r["pushed"] and s.boxes == ([Vector2i(5, 1)] as Array[Vector2i]) and s.player == Vector2i(4, 1), "顺向推箱：箱子被推到终点 (5,1)")
	_check(s.is_goal(Vector2i(5, 1)), "箱子到达终点 (5,1)")
	r = s.try_move(Sokoban.LEFT)
	_check(r["moved"] and s.player == Vector2i(3, 1), "玩家从终点向左走一步到门右侧 (3,1)（这条边没有门）")
	r = s.try_move(Sokoban.LEFT)
	_check(not r["moved"] and s.player == Vector2i(3, 1), "玩家从门右侧 (3,1) 反向往回跨门到 (2,1)：被挡住")

	s.load_level([
		"#######",
		"#@$  .#",
		"#######",
	], [[2, 1, 0, -1, 0]])
	_check(s.door_dir_on_edge(Vector3i(2, 1, Sokoban.EDGE_VERT)) == Sokoban.LEFT, "推箱测试：同一条边上的门改成朝左")
	r = s.try_move(Sokoban.RIGHT)
	_check(not r["moved"] and not r["pushed"] and s.boxes == ([Vector2i(2, 1)] as Array[Vector2i]) and s.player == Vector2i(1, 1), "箱子逆着朝左的门往右推：推不动，玩家也不动")

	# 横向边上的门：箱子向下推过门
	s.load_level([
		"#####",
		"#@  #",
		"#$  #",
		"#.  #",
		"#####",
	], [[1, 2, 1, 0, 1]])
	_check(s.player == Vector2i(1, 1) and s.boxes == ([Vector2i(1, 2)] as Array[Vector2i]), "横边门测试：玩家 (1,1)、箱子 (1,2)，门在 (1,2)-(1,3) 之间朝下")
	r = s.try_move(Sokoban.DOWN)
	_check(r["moved"] and r["pushed"] and s.boxes == ([Vector2i(1, 3)] as Array[Vector2i]) and s.player == Vector2i(1, 2) and s.is_goal(Vector2i(1, 3)), "横边门：箱子顺着朝下的门推到终点 (1,3)")
	r = s.try_move(Sokoban.UP)
	_check(r["moved"] and s.player == Vector2i(1, 1), "玩家从门上方退回 (1,1)（上方没有门）")

	# 6) 撤销：推过门后撤销能原样退回门这边
	s.load_level([
		"#######",
		"#@$  .#",
		"#######",
	], [[2, 1, 0, 1, 0]])
	s.try_move(Sokoban.RIGHT)
	s.try_move(Sokoban.RIGHT)
	_check(s.boxes == ([Vector2i(4, 1)] as Array[Vector2i]) and s.player == Vector2i(3, 1), "撤销测试：两步后箱子在 (4,1)、玩家在门右侧 (3,1)")
	_check(s.undo() and s.undo(), "撤销两步成功")
	_check(s.boxes == ([Vector2i(2, 1)] as Array[Vector2i]) and s.player == Vector2i(1, 1) and s.moves == 0, "撤销后回到初始位置，门规则不影响撤销")

	# 7) 旧我的强制推动：逆着门方向的边对旧我来说等同墙
	s.load_level([
		"#######",
		"#@$   #",
		"#######",
	], [[2, 1, 0, 1, 0]])
	var pr: Dictionary = s.push_chain(Vector2i(0, 1), Sokoban.RIGHT)
	_check(pr["ok"] and not pr["crush"] and s.player == Vector2i(2, 1) and s.boxes == ([Vector2i(3, 1)] as Array[Vector2i]), "旧我强推：箱子和当前自己被顺着朝右的门一起推过去")
	s.load_level([
		"#######",
		"#@$   #",
		"#######",
	], [[2, 1, 0, -1, 0]])
	pr = s.push_chain(Vector2i(0, 1), Sokoban.RIGHT)
	_check(pr["ok"] and not pr["crush"] and s.boxes.is_empty() and s.player == Vector2i(2, 1) and (pr["exploded"] as Array).has(Vector2i(2, 1)), "旧我强推：箱子顶在逆向（朝左）的门边上 → 箱子爆炸，玩家前移")
	# 门在玩家 (1,1) 与 (2,1) 之间朝左：玩家紧贴着逆向门边，旧我从左边强推进来会把它挤爆
	s.load_level(["####", "#@ #", "####"], [[1, 1, 0, -1, 0]])
	pr = s.push_chain(Vector2i(0, 1), Sokoban.RIGHT)
	_check(pr["crush"] and not pr["ok"], "旧我强推：当前自己紧贴逆向（朝左）的门边 → 被挤爆，本关重来")
	s.load_level([
		"#######",
		"# @   #",
		"#######",
	], [[3, 1, 0, 1, 0]])
	pr = s.push_chain(Vector2i(4, 1), Sokoban.LEFT)
	_check(not pr["ok"] and pr["blocked"] and s.player == Vector2i(2, 1), "旧我自身逆着朝右的门往左走：被挡住（相当于墙）")
	s.load_level([
		"#######",
		"#@    #",
		"#######",
	], [[1, 1, 0, 1, 0]])
	pr = s.push_chain(Vector2i(0, 1), Sokoban.RIGHT)
	_check(pr["ok"] and pr["pushed_player"] and s.player == Vector2i(2, 1), "旧我从左边顺着朝右的门推进：自己跨过门走到 (2,1)")

	# 8) 自定义关卡校验与文本导出
	var CL: GDScript = load("res://scripts/custom_levels.gd")
	var rows_ok := ["######", "#@$. #", "#  E #", "######"]
	var doors_ok := [[2, 1, 0, 1, 0], [1, 1, 1, 0, 1]]
	var v: Dictionary = CL.validate(rows_ok, doors_ok)
	_check(bool(v["ok"]) and int(v["doors"]) == 2, "自定义关卡校验：合法的边门（竖边朝右 + 横边朝下）通过")
	v = CL.validate(rows_ok, [])
	_check(bool(v["ok"]) and int(v["doors"]) == 0, "自定义关卡校验：不带门也通过，门数为 0")
	v = CL.validate(["######", "#@> .#", "#  E #", "######"])
	_check(not bool(v["ok"]) and _has_err(v, "旧版写进格子里的单向门"), "自定义关卡校验：格子里写旧门字符 ^ v < > 被拒绝并提示迁移")
	v = CL.validate(rows_ok, [[1, 0, 1, 0, 1]])
	_check(not bool(v["ok"]) and _has_err(v, "不能贴着墙"), "自定义关卡校验：门贴墙时报错")
	v = CL.validate(rows_ok, [[4, 3, 1, 0, 1]])
	_check(not bool(v["ok"]) and _has_err(v, "盘面内两个相邻格子"), "自定义关卡校验：门越界时报错")
	v = CL.validate(rows_ok, [[2, 1, 0, 1, 0], [2, 1, 0, -1, 0]])
	_check(not bool(v["ok"]) and _has_err(v, "同一条边"), "自定义关卡校验：同一条边放两扇门时报错")
	v = CL.validate(rows_ok, [[2, 1, 0, 0, 1]])
	_check(not bool(v["ok"]) and _has_err(v, "格式不对"), "自定义关卡校验：门方向与边不匹配时报错")
	v = CL.validate(rows_ok, ["bad"])
	_check(not bool(v["ok"]) and _has_err(v, "格式不对"), "自定义关卡校验：门条目不是数组时报错")
	var txt: String = CL.rows_to_text(rows_ok, doors_ok)
	_check(txt.begins_with("######\n#@$. #\n#  E #\n######\n"), "rows_to_text：格子行原样输出")
	_check(txt.find(CL.DOOR_SECTION) != -1 and txt.find("\n2,1,>\n") != -1 and txt.ends_with("\n1,1,v"), "rows_to_text：门列在尾格后面（2,1,> 与 1,1,v）")
	_check(CL.rows_to_text(rows_ok) == "######\n#@$. #\n#  E #\n######", "rows_to_text：没有门时不追加门段落")
	_check(CL.rows_to_text(rows_ok, [[2, 1, 0, -1, 0]]).ends_with("\n3,1,<"), "rows_to_text：朝左的门尾格在右侧 (3,1)")
	_check(CL.rows_to_text(rows_ok, [[1, 1, 1, 0, -1]]).ends_with("\n1,2,^"), "rows_to_text：朝上的门尾格在下方 (1,2)")


## —— 15. 时间之树视图：时间模式按 X 进入，根在左向右生长、视角自动居中、
##    拖动平移 / 滚轮缩放 / 点击节点选光标，Enter 确认回溯后自动回到主视角 ——
func _test_tree_view() -> void:
	var main: Node = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN, Sokoban.DOWN, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.UP])
	_check(main._history.nodes.size() == 11 and main._history.current == 10, "准备：走 10 步后历史树有 11 个节点")
	# Tab 进时间模式 → X 进树视图
	main._on_tab_pressed()
	await process_frame
	_check(main._view == main.VIEW_TIME, "Tab 进入时间模式")
	main._handle_time_key(_key(KEY_X))
	_check(main._view == main.VIEW_TREE, "时间模式按 X 进入时间之树")
	_check(main._tree_pos.size() == 11, "树布局包含全部 11 个节点")
	var root_pos: Vector2 = main._tree_pos[0]
	var cur_pos: Vector2 = main._tree_pos[main._history.current]
	_check(root_pos.x < cur_pos.x, "根节点在最左、新节点向右生长")
	_check(main._tree_cam == cur_pos, "进入时视角自动居中到当前节点")
	# E：光标退一步（仍在树视图内）
	main._handle_tree_key(_key(KEY_Q))
	_check(main._scrub_idx == 9 and main._view == main.VIEW_TREE, "树视图内 Q 把光标退到第 9 步")
	# 拖动平移：按下 → 移动 → 相机变化；松开
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = Vector2(640, 360)
	main._unhandled_input(press)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(640 - 120, 360 + 60)
	main._unhandled_input(motion)
	_check(main._tree_moved, "拖动超过阈值后标记为移动")
	_check(main._tree_cam != main._tree_cam_start, "拖动改变了相机位置")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = Vector2(520, 420)
	main._unhandled_input(release)
	_check(not main._tree_dragging, "松开左键结束拖动")
	# 滚轮缩放（放在点击之前：点击现在会让世界直接跳转、离开树视图）
	var z0: float = main._tree_zoom
	main._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
	_check(main._tree_zoom > z0, "树视图滚轮向上放大")
	# Esc 返回时间模式（光标保留），再按 X 回树
	main._handle_tree_key(_key(KEY_ESCAPE))
	_check(main._view == main.VIEW_TIME and main._scrub_idx == 9, "Esc 返回时间模式且光标保持")
	main._handle_time_key(_key(KEY_X))
	_check(main._view == main.VIEW_TREE, "再次按 X 进入时间之树")
	# 点击时间线节点 1（不拖动）：光标快速选到该节点，但仍在树视图、不自动跳转
	var target: Vector2 = main._tree_to_screen(main._tree_pos[1], main.get_viewport_rect().size)
	var press2 := InputEventMouseButton.new()
	press2.button_index = MOUSE_BUTTON_LEFT
	press2.pressed = true
	press2.position = target
	main._unhandled_input(press2)
	var release2 := InputEventMouseButton.new()
	release2.button_index = MOUSE_BUTTON_LEFT
	release2.pressed = false
	release2.position = target
	main._unhandled_input(release2)
	_check(main._view == main.VIEW_TREE and main._scrub_idx == 1, "点击节点把光标快速选到该步（不自动跳转，留在树视图）")
	_check(main._preview_active() and main._preview_node()["id"] == 1, "点击后盘面预览同步切换到那个时间点（预览指向被点节点）")
	_check(main._remnants.size() == 0, "点击只是选光标，世界尚未回溯（无旧我）")
	# Enter 确认后才真正跳转，并自动回主视角
	main._handle_tree_key(_key(KEY_ENTER))
	_check(main._view == main.VIEW_NORMAL, "点击选光标后按 Enter 确认，自动回主视角")
	_check(main._remnants.size() == 1 and int(main._remnants[0]["lag"]) == 9 and main._remnant_cell(main._remnants[0]) == Vector2i(2, 1), "确认后生成 1 个旧我：落后 9 步，从第 1 步的 (2,1) 出发")
	_check(main._sok.moves == 1, "世界回到第 1 步（moves=1）")
	# 回溯后再次进入树视图：被放弃的旧分支（游离链）也要出现在树里
	main._on_tab_pressed()
	await process_frame
	main._handle_time_key(_key(KEY_X))
	_check(main._view == main.VIEW_TREE and main._tree_pos.size() == main._history.nodes.size(), "回溯分叉后树视图包含全部节点（含被放弃的旧分支）")
	# 被摘下的旧分支链头在布局上要挂回它的分叉点父节点（像从树上分支长出）
	var orphan_linked: bool = true
	for nid2 in main._history.nodes.size():
		var pid2: int = int(main._history.nodes[nid2]["parent"])
		if pid2 >= 0 and int(main._tree_parent.get(nid2, -1)) != pid2:
			orphan_linked = false
	var has_orphan: bool = false
	for nid3 in main._history.nodes.size():
		if not (main._time_path as Array).has(nid3):
			has_orphan = true
	_check(has_orphan, "准备：确实存在被放弃的旧分支节点")
	_check(orphan_linked, "旧分支链头在布局中挂回分叉点（时间条/连线可见）")
	# 子树时间指示：旧分支上与当前时间同深度的节点被收集出来，供正三角标注
	var tri_nodes: Array = main._tree_subtree_time_nodes()
	_check(tri_nodes.size() >= 1, "子树时间指示：至少一条旧分支上找到与当前时间对应的节点")
	var now_depth: int = int(main._history.nodes[main._history.current]["depth"])
	var tri_ok: bool = true
	for tn in tri_nodes:
		var tn_depth: int = int(main._history.nodes[int(tn)]["depth"])
		if tn_depth > now_depth or (main._time_path as Array).has(int(tn)):
			tri_ok = false
	_check(tri_ok, "三角形指示的节点深度不超过当前时间、且都在被放弃的旧分支上")
	# 每条旧分支的三角节点位置 = 链头 + min(光标深度 - 链头深度, 链长 - 1)：
	# 光标在分支长度内时对应同深度节点；超出链长（在分支终点右面）时停在分支最后一个节点上
	var tri_pos_ok: bool = true
	for tn2 in tri_nodes:
		var head_depth: int = int(main._history.nodes[int(tn2)]["depth"])
		var expect: int = head_depth + mini(now_depth - head_depth, 0)
		if int(main._history.nodes[int(tn2)]["depth"]) != expect:
			tri_pos_ok = false
	_check(tri_pos_ok, "三角形节点位置符合 min(光标深度, 链尾深度) 规则")
	# 把光标沿当前时间线推进到很远的未来（超过所有旧分支的终点），三角形应停在旧分支终点
	main._handle_tree_key(_key(KEY_E))
	var now_depth2: int = int(main._history.nodes[main._history.current]["depth"])
	var tri_far: Array = main._tree_subtree_time_nodes()
	var tri_far_ok: bool = tri_far.size() >= 1
	for tf in tri_far:
		var kids2: Array = main._history.nodes[int(tf)]["children"]
		var at_tail: bool = (kids2 as Array).is_empty()
		var tf_depth: int = int(main._history.nodes[int(tf)]["depth"])
		if tf_depth > now_depth2 or (main._time_path as Array).has(int(tf)):
			tri_far_ok = false
		if not at_tail and tf_depth != now_depth2:
			tri_far_ok = false
	_check(tri_far_ok, "光标推进后：分支长度不够时三角形停在分支终点，够长时仍对应同深度节点")
	main.queue_free()
	await process_frame


## 连续回溯两次（中间一步不走）：两次回溯点都是 _log[10]。之后 B 每走一步旧我就沿 _log 跟一步；
## 旧我落脚在回溯点 _log[10] 时复刻两次回溯、各分出一个副本（同一步可分出多个），旧我越走越多（不设上限）。
## 回溯预览里：旧我按出生时刻门控（start + lag 之前不存在）。
func _test_ghost_birth_gate() -> void:
	var main: Node = await _spawn_custom(TIMEFLOW_TEST_ROWS)
	await _walk(main, [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN, Sokoban.DOWN, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.UP])
	_check(main._sok.moves == 10 and main._sok.player == Vector2i(5, 3), "准备：A 走 10 步到 (5,3)")
	# 第一次回溯：回到第 6 步（_log[6]=(2,4)）→ 1 号旧我：lag 4，从 _log[6] 出发
	main._on_tab_pressed()
	await process_frame
	for i in 4:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and main._sok.moves == 6, "第一次回溯：世界回到第 6 步，生成 1 号旧我")
	var g1: Dictionary = main._remnants[0]
	_check(int(g1["lag"]) == 4 and int(g1["start"]) == 6 and main._remnant_cell(g1) == Vector2i(2, 4), "1 号旧我落后 4 步，此刻站在 _log[6]=(2,4)")
	# 一步不走，立刻第二次回溯：回到第 3 步（_log[3]=(1,2)）→ 2 号旧我：lag 7，从 _log[3] 出发
	main._on_tab_pressed()
	await process_frame
	for i in 4:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 3 and main._preview_node()["player"] == Vector2i(1, 2) and int(main._preview_node()["log_idx"]) == 3, "第二次回溯光标退到第 3 步 (1,2)，log_idx=3")
	_check(main._pushes_title.text == "旧我" and main._pushes_value.text == "0", "预览第 3 步时 HUD 旧我数 = 0（那时的旧我还没出生）")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 2 and main._remnant_counter == 2 and main._sok.moves == 3, "第二次回溯：世界回到第 3 步，新增 2 号旧我")
	var g2: Dictionary = main._remnants[1]
	_check(int(g2["num"]) == 2 and int(g2["lag"]) == 7 and int(g2["start"]) == 3 and main._remnant_cell(g2) == Vector2i(1, 2), "2 号旧我落后 7 步，此刻站在 _log[3]=(1,2)")
	_check(main._remnant_cell(g1) == Vector2i(2, 4) and main._sok.player == Vector2i(5, 3), "1 号旧我仍在 (2,4)；B 留在原地 (5,3)")
	_check(main._rewind_events.size() == 2 and int(main._rewind_events[0]["t"]) == 10 and int(main._rewind_events[1]["t"]) == 10 and int(main._rewind_events[0]["x"]) == 6 and int(main._rewind_events[1]["x"]) == 3, "两次回溯的回溯点都是 _log[10]，目标分别是 _log[6] 与 _log[3]")
	_check(main._log.size() == 11, "两次回溯都不改写 _log")
	# 出生门控（预览用）：两个旧我都在 _log[10] 那一刻出生
	_check(main._alive_remnant_count(9) == 0 and main._alive_remnant_count(10) == 2, "出生门控：_log[9] 时 0 个旧我，_log[10] 时 2 个")
	_check(main._remnant_idx_at(g1, 9) == -1 and main._remnant_idx_at(g1, 10) == 6 and main._remnant_idx_at(g2, 10) == 3, "出生门控：_remnant_idx_at 在出生前返回 -1，出生后为 at - lag")
	main._on_tab_pressed()
	await process_frame
	_check(main._pushes_value.text == "2", "时间模式 HUD 旧我数 = 2")
	main._handle_time_key(_key(KEY_Q))
	await process_frame
	_check(main._scrub_idx == 3 and main._pushes_value.text == "0", "光标退到第 3 步（log_idx=3）时 HUD 旧我数 = 0")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	_check(main._view == 0, "Esc 退出时间模式，回到普通盘面")
	# 往前走：B 从 (5,3) 走 U U L L L L D，共 7 步（cur 11..17）
	await _walk(main, [Sokoban.UP])
	_check(main._sok.moves == 4 and main._remnant_cell(g1) == Vector2i(3, 4) and main._remnant_cell(g2) == Vector2i(1, 3), "第 11 步：1 号跟到 _log[7]=(3,4)，2 号跟到 _log[4]=(1,3)")
	_check(main._remnants.size() == 2, "第 11 步：还没到回溯点 _log[10]，不分叉")
	await _walk(main, [Sokoban.UP])
	_check(main._sok.moves == 5 and main._remnant_cell(g1) == Vector2i(4, 4) and main._remnant_cell(g2) == Vector2i(1, 4), "第 12 步：1 号跟到 _log[8]=(4,4)，2 号跟到 _log[5]=(1,4)")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.moves == 6 and main._remnant_cell(g1) == Vector2i(5, 4) and main._remnant_cell(g2) == Vector2i(2, 4), "第 13 步：1 号跟到 _log[9]=(5,4)，2 号跟到 _log[6]=(2,4)")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.moves == 7 and main._remnant_cell(g1) == Vector2i(5, 3), "第 14 步：1 号落脚在回溯点 _log[10]=(5,3)")
	_check(main._remnants.size() == 4 and main._remnant_counter == 4, "第 14 步：1 号复刻在 _log[10] 发生的两次回溯 → 同一步分叉出 3 号、4 号旧我")
	var g3: Dictionary = main._remnants[2]
	var g4: Dictionary = main._remnants[3]
	_check(int(g3["num"]) == 3 and int(g3["lag"]) == 8 and int(g3["start"]) == 6 and main._remnant_cell(g3) == Vector2i(2, 4), "3 号来自第 1 次回溯：从 _log[6]=(2,4) 出发，落后 14-6=8 步（落后得比 1 号更远）")
	_check(int(g4["num"]) == 4 and int(g4["lag"]) == 11 and int(g4["start"]) == 3 and main._remnant_cell(g4) == Vector2i(1, 2), "4 号来自第 2 次回溯：从 _log[3]=(1,2) 出发，落后 14-3=11 步")
	_check(main._alive_remnant_count(13) == 2 and main._alive_remnant_count(14) == 4, "出生门控：3、4 号都在 _log[14] 出生，_log[13] 时只有 2 个")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.moves == 8 and main._remnant_cell(g1) == Vector2i(5, 2) and main._remnant_cell(g2) == Vector2i(4, 4) and main._remnant_cell(g3) == Vector2i(3, 4) and main._remnant_cell(g4) == Vector2i(1, 3), "第 15 步：1 号沿新路跟到 _log[11]=(5,2)，2 号到 _log[8]=(4,4)，3 号到 _log[7]=(3,4)，4 号到 _log[4]=(1,3)")
	_check(main._remnants.size() == 4, "第 15 步：无新分叉")
	await _walk(main, [Sokoban.LEFT])
	_check(main._sok.moves == 9 and main._remnant_cell(g1) == Vector2i(5, 1) and main._remnant_cell(g2) == Vector2i(5, 4) and main._remnant_cell(g3) == Vector2i(4, 4) and main._remnant_cell(g4) == Vector2i(1, 4), "第 16 步：1 号到 _log[12]=(5,1)，2 号到 _log[9]=(5,4)，3 号到 _log[8]=(4,4)，4 号到 _log[5]=(1,4)")
	_check(main._remnant_idx_at(g1, 16) == 12 and main._remnant_idx_at(g2, 16) == 9 and main._remnant_idx_at(g3, 16) == 8 and main._remnant_idx_at(g4, 16) == 5, "预览位置：_log[16] 时四个旧我分别在 _log[12]/_log[9]/_log[8]/_log[5]")
	_check(main._remnant_idx_at(g3, 13) == -1 and main._remnant_idx_at(g4, 13) == -1, "预览出生门控：3、4 号在 _log[13] 时还没出生")
	await _walk(main, [Sokoban.DOWN])
	_check(main._sok.player == Vector2i(1, 2) and main._sok.moves == 10, "第 17 步：B 走到 (1,2)，步数 10")
	_check(main._remnants.size() == 6 and main._remnant_counter == 6, "第 17 步：2 号落脚在回溯点 _log[10] → 再复刻两次回溯，分叉出 5 号、6 号（共 6 个旧我，不设上限）")
	var g5: Dictionary = main._remnants[4]
	var g6: Dictionary = main._remnants[5]
	_check(int(g5["num"]) == 5 and int(g5["lag"]) == 11 and int(g5["start"]) == 6 and main._remnant_cell(g5) == Vector2i(2, 4), "5 号来自第 1 次回溯：从 _log[6]=(2,4) 出发，落后 17-6=11 步")
	_check(int(g6["num"]) == 6 and int(g6["lag"]) == 14 and int(g6["start"]) == 3 and main._remnant_cell(g6) == Vector2i(1, 2), "6 号来自第 2 次回溯：从 _log[3]=(1,2) 出发，落后 17-3=14 步")
	_check(main._remnant_cell(g1) == Vector2i(4, 1) and main._remnant_cell(g2) == Vector2i(5, 3) and main._remnant_cell(g3) == Vector2i(5, 4) and main._remnant_cell(g4) == Vector2i(2, 4), "原有四个旧我照常各走一步：_log[13]=(4,1)、_log[10]=(5,3)、_log[9]=(5,4)、_log[6]=(2,4)")
	_check(main._log.size() == 18 and main._sok.boxes == ([Vector2i(3, 2), Vector2i(3, 3)] as Array[Vector2i]), "箱子仍未被碰到，_log 增到 18 项")
	_check(main._alive_remnant_count(13) == 2 and main._alive_remnant_count(14) == 4 and main._alive_remnant_count(16) == 4 and main._alive_remnant_count(17) == 6, "出生门控：_log[13]→2、_log[14]→4、_log[16]→4、_log[17]→6")
	# 分叉特效：第 17 步同一步分出两个，落点分别在原点 (2,4) 与 (1,2)
	var fx_cells: Array = []
	for e in main._fork_fx:
		fx_cells.append(e["cell"])
	_check(fx_cells.has(Vector2i(2, 4)) and fx_cells.has(Vector2i(1, 2)), "第 17 步的两个分叉各在原点 (2,4)、(1,2) 生成扩散光环")
	main._on_tab_pressed()
	await process_frame
	_check(main._pushes_value.text == "6", "时间模式 HUD 旧我数 = 6")
	main._handle_time_key(_key(KEY_ESCAPE))
	await process_frame
	# 重来清空
	main._on_restart()
	await process_frame
	_check(main._remnants.is_empty() and main._remnant_counter == 0 and main._rewind_events.is_empty() and main._log.size() == 1, "重来清空所有旧我、回溯事件与 _log")
	main.queue_free()
	await process_frame
	await process_frame


## 关卡回归（真实主场景）：第 7 关「有去无回」与第 9 关「同步执行」的已知解法在分叉旧我模型下仍能通关。
## 这两个解法都只用「回溯后旧我走第一遍旧路」的推动，不依赖旧我绕圈，因此模型改写后仍然成立。
func _test_level_flow_regression() -> void:
	# 第 7 关：UDUDRR → 回溯到第 0 步 → RRRR → 回溯到刚走 1 步时 → R 通关
	var main: Node = await _spawn_main(6)
	await _walk(main, [Sokoban.UP, Sokoban.DOWN, Sokoban.UP, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(3, 2) and main._sok.moves == 6 and main._sok.boxes == ([Vector2i(4, 2), Vector2i(5, 2)] as Array[Vector2i]), "L7 准备：UDUDRR 后玩家 (3,2)，两只箱子在 (4,2)(5,2)")
	main._on_tab_pressed()
	await process_frame
	for i in 6:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 0, "L7：光标回到第 0 步")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and int(main._remnants[0]["lag"]) == 6 and main._sok.moves == 0 and main._sok.player == Vector2i(3, 2), "L7：回溯到第 0 步，1 号旧我落后 6 步，玩家留在 (3,2)")
	await _walk(main, [Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(7, 2) and main._sok.moves == 4 and main._sok.boxes == ([Vector2i(2, 2), Vector2i(8, 2)] as Array[Vector2i]), "L7：RRRR 把 (5,2) 的箱子顺两扇门推到 (8,2)，玩家到 (7,2)")
	_check(not main._sok.won and main._remnants.size() == 1, "L7：此时还没通关（箱子不在终点），1 号旧我仍在左室走")
	main._on_tab_pressed()
	await process_frame
	for i in 3:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 2 and main._preview_node()["player"] == Vector2i(4, 2), "L7：回溯光标回到刚走 1 步时（玩家 (4,2)，箱子在 (6,2) 终点上）")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 2 and int(main._remnants[1]["lag"]) == 3 and main._sok.moves == 1, "L7：再回溯得到 2 号旧我（落后 3 步），世界回到第 1 步")
	await _walk(main, [Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(8, 2) and main._sok.won and main._won_active, "L7：最后向右走上 E，1 号旧我把 (2,2) 的箱子推回终点 (3,2)，两只箱子都在终点 → 通关")
	_check(main._sok.boxes.size() == 2, "L7：两只箱子都还在（没有爆炸）")
	main.queue_free()
	await process_frame

	# 第 9 关「同步执行」：41 步旧路线 + 连续 4 次回溯到 32/24/16/6 + 最后一步 R
	main = await _spawn_main(8)
	var route := "LLDDDRULDDRRRRULLDRRUUULDRUULLLDRULLDDDDR"
	var dmap := {"L": Sokoban.LEFT, "R": Sokoban.RIGHT, "U": Sokoban.UP, "D": Sokoban.DOWN}
	var dirs: Array = []
	for ch in route:
		dirs.append(dmap[ch])
	await _walk(main, dirs)
	_check(main._sok.moves == 41 and main._sok.player == Vector2i(2, 5) and not main._sok.won, "L9 准备：41 步旧路线走完，玩家停在 (2,5)")
	main._on_tab_pressed()
	await process_frame
	var qns: Array = [9, 9, 9, 11]
	for k in qns.size():
		if k > 0:
			main._on_tab_pressed()   # 上一次确认后已回到普通盘面，重新进入时间模式
			await process_frame
		for i in int(qns[k]):
			main._handle_time_key(_key(KEY_Q))
			await process_frame
		main._handle_time_key(_key(KEY_ENTER))
		await process_frame
	_check(main._remnants.size() == 4 and main._sok.moves == 6 and main._sok.player == Vector2i(2, 5), "L9：连续 4 次回溯回到第 6 步，4 个旧我全部在场，玩家留在 (2,5)")
	var gpos: Array = []
	for g in main._remnants:
		gpos.append(main._remnant_cell(g))
	_check(gpos == ([Vector2i(2, 2), Vector2i(4, 2), Vector2i(4, 4), Vector2i(2, 4)] as Array), "L9：4 个旧我分别站在四个角 (2,2)(4,2)(4,4)(2,4)")
	_check(_cells_eq(main._sok.boxes, [Vector2i(2, 3), Vector2i(3, 2), Vector2i(3, 4), Vector2i(4, 3)]), "L9：第 6 步盘面四只箱子都在四条边中点")
	await _walk(main, [Sokoban.RIGHT])
	_check(main._sok.player == Vector2i(3, 5) and main._sok.won and main._won_active, "L9：最后向右走上 E，4 个旧我同时各推一只箱子进角 → 通关")
	_check(_cells_eq(main._sok.boxes, [Vector2i(2, 2), Vector2i(4, 2), Vector2i(2, 4), Vector2i(4, 4)]), "L9：四只箱子同时落进四个角")
	main.queue_free()
	await process_frame

	# 第 12 关「双人舞会」：20 步旧路（把箱子一路左推到按钮 (2,2) 上压住、再绕过去把箱子推离 / 推回按钮留下踩按钮的轨迹）
	# → 回溯 9 步到第 11 步 → 14 步新路线：两个错开一步的旧我交替踩住按钮，玩家把箱子推过三扇门到 (6,4) 并站上 E。
	main = await _spawn_main(11)
	var dmap12 := {"L": Sokoban.LEFT, "R": Sokoban.RIGHT, "U": Sokoban.UP, "D": Sokoban.DOWN}
	var dirs12: Array = []
	for ch in "URRRDLLLULLDRURRDLUL":
		dirs12.append(dmap12[ch])
	await _walk(main, dirs12)
	_check(main._sok.moves == 20 and main._sok.player == Vector2i(2, 1) and _cells_eq(main._sok.boxes, [Vector2i(2, 2)]), "L12 准备：20 步旧路线走完，玩家停在 (2,1)，箱子压在按钮 (2,2) 上")
	main._on_tab_pressed()
	await process_frame
	for i in 9:
		main._handle_time_key(_key(KEY_Q))
		await process_frame
	_check(main._scrub_idx == 11, "L12：回溯光标回到第 11 步")
	main._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main._remnants.size() == 1 and int(main._remnants[0]["lag"]) == 9 and main._sok.moves == 11, "L12：回溯到第 11 步，1 号旧我落后 9 步")
	_check(main._sok.player == Vector2i(2, 1) and _cells_eq(main._sok.boxes, [Vector2i(2, 2)]), "L12：玩家留在 (2,1)，箱子回到按钮 (2,2) 上把三扇门压开")
	var dirs12b: Array = []
	for ch in "DDLDUDUDUDRRRR":
		dirs12b.append(dmap12[ch])
	await _walk(main, dirs12b)
	_check(main._sok.won and main._won_active, "L12：14 步新路线（两个旧我交替踩按钮）把箱子推过三扇门到 (6,4) 并站上 E → 通关")
	_check(main._sok.player == Vector2i(5, 4) and _cells_eq(main._sok.boxes, [Vector2i(6, 4)]), "L12：通关时玩家在 E (5,4)、箱子在终点 (6,4)")
	main.queue_free()
	await process_frame


# ---------------------------------------------------------------------------
# 18. 机关：按钮 / 电线 / 门
# ---------------------------------------------------------------------------

## 机关测试地图（10×5）：玩家 (2,2)，箱子 (3,2)，按钮 (5,2)，门 (7,2)。
const MECH_ROWS: Array = [
	"##########",
	"#        #",
	"# @$     #",
	"#        #",
	"##########",
]

## 夹爆测试地图（9×5）：玩家 (1,2)，箱子 (2,2)(5,2)，按钮 (3,2)，门 (6,2)。
const MECH_CRUSH_ROWS: Array = [
	"#########",
	"#       #",
	"#@$  $  #",
	"#       #",
	"#########",
]

## 旧我踩按钮测试地图（9×5）：玩家 (1,2)，按钮 (2,2)，门 (5,2)；箱子 (4,3) 与终点 (6,3) 不挡路。
const GHOST_BTN_ROWS: Array = [
	"#########",
	"#       #",
	"#@      #",
	"#   $ . #",
	"#########",
]


## 在纯逻辑里按方向键走一串：返回最后一次 try_move 的结果列表。
func _sok_move(s: Sokoban, dir: Vector2i) -> Dictionary:
	return s.try_move(dir)


func _test_mechanisms() -> void:
	# —— 电线数据结构：单位线段 / 解析 / 规范化 ——
	var h: Array[Vector4i] = Sokoban.wire_units_from_segment(0, 0, 3, 0)
	_check(h.size() == 3 and h[0] == Vector4i(0, 0, 1, 0) and h[2] == Vector4i(2, 0, 3, 0), "水平电线拆成 3 根单位线段（较小端在前）")
	var d: Array[Vector4i] = Sokoban.wire_units_from_segment(3, 3, 5, 5)
	_check(d.size() == 2 and d[0] == Vector4i(3, 3, 4, 4) and d[1] == Vector4i(4, 4, 5, 5), "45° 斜电线拆成斜向单位线段")
	_check(Sokoban.wire_units_from_segment(0, 0, 3, 1).is_empty(), "非水平 / 竖直 / 45° 的线不是合法电线")
	_check(Sokoban.wire_units_from_segment(2, 2, 2, 2).is_empty(), "零长度线不是合法电线")
	_check(Sokoban.wire_key(Vector2i(2, 1), Vector2i(0, 1)) == Vector4i(0, 1, 2, 1), "wire_key 把较小端点放前面")
	_check(Sokoban.parse_wire_entry([2, 0, 0, 0]).size() == 2, "parse_wire_entry 接受 4 元数组并拆单位线段")
	_check(Sokoban.parse_wire_entry(Vector4i(0, 0, 0, 2)).size() == 2, "parse_wire_entry 接受 Vector4i")
	_check(Sokoban.parse_wire_entry("x").is_empty() and Sokoban.parse_wire_entry([1, 2, 3]).is_empty(), "非法电线条目返回空")
	var nw: Array = Sokoban.normalize_wires([[2, 0, 0, 0], [0, 0, 1, 0], [0, 0, 3, 0], [0, 1, 0, 3]])
	_check(nw.size() == 5 and nw[0] == [0, 0, 1, 0] and nw[1] == [0, 1, 0, 2] and nw[2] == [0, 2, 0, 3] and nw[3] == [1, 0, 2, 0] and nw[4] == [2, 0, 3, 0], "normalize_wires：拆分、去重并按端点排序")
	var nc: Array = Sokoban.normalize_cell_list([[3, 2], [1, 2], [3, 2], [0, 1]])
	_check(nc == ([[0, 1], [1, 2], [3, 2]] as Array), "normalize_cell_list：去重并按行列排序")

	# —— 箱子压按钮 → 门打开 → 人可以穿过；箱子离开按钮 → 门关 ——
	var s: Sokoban = Sokoban.new()
	s.load_level(MECH_ROWS, [], [[11, 5, 15, 5]], [[5, 2]], [[7, 2]])
	_check(s.buttons.has(Vector2i(5, 2)) and s.gates.has(Vector2i(7, 2)) and s.wires.size() == 4, "载入按钮 / 门 / 电线（4 根单位线段）")
	_check(not bool(s.button_down.get(Vector2i(5, 2), true)), "初始按钮是松开的")
	_check(s.is_solid(Vector2i(7, 2)) and not bool(s.gate_open.get(Vector2i(7, 2), true)), "初始门关着：和墙一样不可进入")
	var r1: Dictionary = s.try_move(Sokoban.RIGHT)
	_check(r1["moved"] and r1["pushed"] and s.boxes.has(Vector2i(4, 2)) and not s.gate_open.get(Vector2i(7, 2), true), "把箱子推到按钮前一格：门还关着")
	var r2: Dictionary = s.try_move(Sokoban.RIGHT)
	_check(r2["moved"] and s.boxes.has(Vector2i(5, 2)) and bool(s.button_down.get(Vector2i(5, 2), false)), "箱子被推上按钮：按钮踩下")
	_check(bool(s.gate_open.get(Vector2i(7, 2), false)) and not s.is_solid(Vector2i(7, 2)), "箱子压住按钮：门打开，格子变成可通行")
	_check(r2["mech"]["pressed"] == ([Vector2i(5, 2)] as Array) and r2["mech"]["opened"] == ([Vector2i(7, 2)] as Array), "本次动作的 mech 明细：按下 (5,2)、打开 (7,2)")
	_check(s.wire_on.size() == 4, "按钮踩下后整条电线通电（4 根全亮）")
	var sp: Array[Vector2i] = s.supply_path(Vector2i(7, 2))
	_check(sp.size() == 5 and sp[0] == Vector2i(15, 5) and sp[4] == Vector2i(11, 5), "供电路径：门中心 (15,5) 沿电线到按钮中心 (11,5)")
	_check(s.supply_path(Vector2i(5, 2)).is_empty(), "按钮所在格没有门，取不到供电路径")
	# 绕到门后面：上、右、右、下、右、右
	for mv in [Sokoban.UP, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT]:
		s.try_move(mv)
	_check(s.player == Vector2i(8, 2), "门开着时可以踩上去并穿过去（到达 (8,2)）")

	# —— 撤销：门的状态跟着盘面回去 ——
	s.load_level(MECH_ROWS, [], [[11, 5, 15, 5]], [[5, 2]], [[7, 2]])
	s.try_move(Sokoban.RIGHT)
	s.try_move(Sokoban.RIGHT)
	_check(bool(s.gate_open.get(Vector2i(7, 2), false)), "撤销前门是开的")
	s.undo()
	_check(s.boxes.has(Vector2i(4, 2)) and not bool(s.button_down.get(Vector2i(5, 2), true)), "撤销一步：箱子回到 (4,2)，按钮松开")
	_check(not bool(s.gate_open.get(Vector2i(7, 2), true)) and s.is_solid(Vector2i(7, 2)), "撤销后门重新关上")

	# —— 45° 斜电线连通；没接电线的门不受影响；eval_mechanisms 是纯查询 ——
	s.load_level(MECH_ROWS, [], [[9, 3, 11, 5]], [[4, 1]], [[5, 2], [7, 2]])
	_check(s._gate_buttons.get(Vector2i(5, 2), []) == ([Vector2i(4, 1)] as Array), "45° 斜电线把按钮 (4,1) 与门 (5,2) 连起来")
	_check((s._gate_buttons.get(Vector2i(7, 2), []) as Array).is_empty(), "没有电线相连的门 (7,2) 不在该按钮的连通里")
	var m: Dictionary = s.eval_mechanisms([Vector2i(3, 2)], Vector2i(4, 1))
	_check(bool(m["gates"][Vector2i(5, 2)]) and not bool(m["gates"][Vector2i(7, 2)]), "纯查询：虚拟玩家站在按钮上 → 只打开连线的门 (5,2)")
	_check(not bool(s.gate_open.get(Vector2i(5, 2), true)), "eval_mechanisms 不改动真实状态（门仍关着）")
	s.try_move(Sokoban.UP)
	s.try_move(Sokoban.RIGHT)
	s.try_move(Sokoban.RIGHT)
	_check(s.player == Vector2i(4, 1) and bool(s.gate_open.get(Vector2i(5, 2), false)), "玩家自己走上按钮 (4,1)：斜线连通的门 (5,2) 打开")
	_check(not bool(s.gate_open.get(Vector2i(7, 2), true)) and s.is_solid(Vector2i(7, 2)), "未连线的门 (7,2) 仍关着、不可进入")
	_check(s.wire_on.size() == 2, "斜电线 2 根单位线段都通电")

	# —— 旧我（ghost_cells）也能踩按钮 / 压住门：和玩家、箱子一样参与机关判定 ——
	s.load_level(MECH_ROWS, [], [[11, 5, 15, 5]], [[5, 2]], [[7, 2]])
	var mg: Dictionary = s.eval_mechanisms([], Vector2i(2, 2), [Vector2i(5, 2)])
	_check(bool(mg["buttons"][Vector2i(5, 2)]) and bool(mg["gates"][Vector2i(7, 2)]) and (mg["wires"] as Dictionary).size() == 4, "纯查询：虚拟旧我站在按钮 (5,2) 上 → 按钮踩下、门 (7,2) 打开、电线全亮")
	s.ghost_cells.clear()
	s.ghost_cells.append(Vector2i(5, 2))
	s._init_mechanisms()
	_check(bool(s.button_down.get(Vector2i(5, 2), false)) and bool(s.gate_open.get(Vector2i(7, 2), false)), "ghost_cells 里有旧我站在按钮上：按钮被踩下、门打开")
	_check(s.supply_path(Vector2i(7, 2)).size() == 5, "旧我踩下的按钮同样给门供电（供电路径 5 个格点）")
	s.ghost_cells.clear()
	s.try_move(Sokoban.RIGHT)
	_check(not bool(s.button_down.get(Vector2i(5, 2), true)) and not bool(s.gate_open.get(Vector2i(7, 2), true)) and s.is_solid(Vector2i(7, 2)), "旧我离开按钮（ghost_cells 清空）后下一次结算：按钮松开、门关上")
	s.load_level(MECH_ROWS, [], [[11, 5, 15, 5]], [[5, 2]], [[7, 2]])
	s.ghost_cells.append(Vector2i(7, 2))
	s._init_mechanisms()
	_check(not bool(s.button_down.get(Vector2i(5, 2), true)) and bool(s.gate_open.get(Vector2i(7, 2), false)) and not s.is_solid(Vector2i(7, 2)), "旧我站在门格 (7,2) 上：按钮没踩，门也被按住保持打开")
	s.ghost_cells.clear()
	s.try_move(Sokoban.RIGHT)
	_check(not bool(s.gate_open.get(Vector2i(7, 2), true)) and s.is_solid(Vector2i(7, 2)), "旧我离开门格后门关上")

	# —— 按钮与门相邻：人踩按钮门开 → 站到门上时人按住门，门不关；离开门格后门才关上 ——
	var rows3: Array = [
		"########",
		"#      #",
		"# @    #",
		"#      #",
		"########",
	]
	s.load_level(rows3, [], [[9, 5, 11, 5]], [[4, 2]], [[5, 2]])
	s.try_move(Sokoban.RIGHT)
	_check(s.player == Vector2i(3, 2) and s.is_solid(Vector2i(5, 2)), "走到按钮前一格：门关着")
	s.try_move(Sokoban.RIGHT)
	_check(s.player == Vector2i(4, 2) and bool(s.gate_open.get(Vector2i(5, 2), false)), "走上按钮：门打开")
	var r_on: Dictionary = s.try_move(Sokoban.RIGHT)
	_check(r_on["moved"] and s.player == Vector2i(5, 2), "从按钮走上开着的门格")
	_check(bool(s.gate_open.get(Vector2i(5, 2), false)) and not s.is_solid(Vector2i(5, 2)), "离开按钮但人站在门上：按住门，门保持打开")
	_check(r_on["mech"]["released"] == ([Vector2i(4, 2)] as Array) and (r_on["mech"]["closed"] as Array).is_empty(), "mech 明细：松开 (4,2)，门没有关上")
	_check((r_on["crushed"] as Array).is_empty(), "不会夹爆")
	var r_off: Dictionary = s.try_move(Sokoban.RIGHT)
	_check(r_off["moved"] and s.player == Vector2i(6, 2), "从门格走到右侧空地")
	_check(not bool(s.gate_open.get(Vector2i(5, 2), true)) and s.is_solid(Vector2i(5, 2)), "离开门格后门才关上")
	_check(r_off["mech"]["closed"] == ([Vector2i(5, 2)] as Array), "mech 明细：离开门格那一步关闭 (5,2)")
	var r_back: Dictionary = s.try_move(Sokoban.LEFT)
	_check(not r_back["moved"] and s.player == Vector2i(6, 2), "关着的门挡住去路：不能走回去")

	# —— 门上有箱子按住门 → 不会关上，箱子也不会被夹爆；箱子与人都离开门格后才关上 ——
	s.load_level(MECH_CRUSH_ROWS, [], [[7, 5, 13, 5]], [[3, 2]], [[6, 2]])
	s.try_move(Sokoban.RIGHT)  # 箱子1 → 按钮 (3,2)，门开
	_check(s.boxes.has(Vector2i(3, 2)) and bool(s.gate_open.get(Vector2i(6, 2), false)), "箱子1 压住按钮 (3,2)：门 (6,2) 打开")
	for mv in [Sokoban.UP, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.RIGHT]:
		s.try_move(mv)
	_check(s.player == Vector2i(5, 2) and s.boxes.has(Vector2i(6, 2)), "箱子2 被推到开着的门格 (6,2) 上")
	for mv in [Sokoban.UP, Sokoban.LEFT, Sokoban.LEFT, Sokoban.LEFT, Sokoban.DOWN, Sokoban.RIGHT]:
		s.try_move(mv)
	_check(s.player == Vector2i(3, 2) and s.boxes.has(Vector2i(4, 2)) and s.boxes.has(Vector2i(6, 2)), "把箱子1 推离按钮、自己站到按钮 (3,2) 上：箱子2 还压在门格上")
	_check(bool(s.gate_open.get(Vector2i(6, 2), false)), "玩家压着按钮：门还开着")
	var r_hold: Dictionary = s.try_move(Sokoban.UP)
	_check(r_hold["moved"] and s.player == Vector2i(3, 1), "玩家从按钮上走开")
	_check(bool(s.gate_open.get(Vector2i(6, 2), false)) and not s.is_solid(Vector2i(6, 2)), "箱子压在门格 (6,2) 上：门关不上，保持打开")
	_check((r_hold["crushed"] as Array).is_empty() and s.boxes.size() == 2 and s.boxes.has(Vector2i(6, 2)), "箱子不会被夹爆，仍留在门格上")
	_check(_cells_eq(r_hold["mech"]["released"], [Vector2i(3, 2)]) and (r_hold["mech"]["closed"] as Array).is_empty(), "mech 明细：松开按钮 (3,2)，但没有门关上")
	for mv in [Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.RIGHT]:
		s.try_move(mv)
	_check(s.player == Vector2i(6, 2) and s.boxes.has(Vector2i(7, 2)) and bool(s.gate_open.get(Vector2i(6, 2), false)), "把箱子推离门格、玩家站到门上：改由玩家按住，门仍开着")
	var r_leave: Dictionary = s.try_move(Sokoban.UP)
	_check(r_leave["moved"] and s.player == Vector2i(6, 1), "玩家离开门格")
	_check(not bool(s.gate_open.get(Vector2i(6, 2), true)) and s.is_solid(Vector2i(6, 2)), "门格空了，门才关上")
	_check(r_leave["mech"]["closed"] == ([Vector2i(6, 2)] as Array), "mech 明细：关闭 (6,2)")
	s.reset()
	_check(s.boxes.size() == 2 and s.boxes.has(Vector2i(2, 2)) and s.boxes.has(Vector2i(5, 2)), "重来：两只箱子都回到初始位置")
	_check(s.is_solid(Vector2i(6, 2)) and not bool(s.gate_open.get(Vector2i(6, 2), true)), "重来后门关着、按钮松开")

	# —— 旧我（push_chain）被关着的门挡住；隔着开着的门可以走 ——
	s.load_level(MECH_ROWS, [], [[11, 5, 15, 5]], [[5, 2]], [[7, 2]])
	var pc_blocked: Dictionary = s.push_chain(Vector2i(6, 2), Sokoban.RIGHT)
	_check(pc_blocked["blocked"] and not pc_blocked["ok"], "旧我面前是关着的门：这一步作废（和墙一样挡住）")
	s.try_move(Sokoban.RIGHT)
	s.try_move(Sokoban.RIGHT)
	_check(bool(s.gate_open.get(Vector2i(7, 2), false)), "箱子压按钮后门开着")
	for mv in [Sokoban.UP, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.RIGHT]:
		s.try_move(mv)
	_check(s.player == Vector2i(7, 2) and bool(s.gate_open.get(Vector2i(7, 2), false)), "玩家站到开着的门格 (7,2) 上")
	var pc_through: Dictionary = s.push_chain(Vector2i(6, 2), Sokoban.RIGHT)
	_check(pc_through["ok"] and not pc_through["blocked"] and pc_through["pushed_player"], "门开着时旧我可以走进去")
	_check(s.player == Vector2i(8, 2), "旧我把站在门格 (7,2) 上的玩家一起推走")

	# —— 主场景接上机关：夹爆箱子会生成爆炸特效（_blasts）与回放事件 ——
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._load_custom(MECH_CRUSH_ROWS, "机关地图", [], [[7, 5, 13, 5]], [[3, 2]], [[6, 2]])
	await process_frame
	_check(main._sok.buttons.has(Vector2i(3, 2)) and main._sok.gates.has(Vector2i(6, 2)) and main._sok.wires.size() == 6, "主场景载入自定义关卡时把电线 / 按钮 / 门一起带上")
	var script: Array = [
		Sokoban.RIGHT, Sokoban.UP, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.RIGHT,
		Sokoban.UP, Sokoban.LEFT, Sokoban.LEFT, Sokoban.LEFT, Sokoban.DOWN, Sokoban.RIGHT,
	]
	for mv in script:
		await _walk(main, [mv])
	_check(main._sok.player == Vector2i(3, 2) and main._sok.boxes.has(Vector2i(6, 2)) and main._sok.gate_open.get(Vector2i(6, 2), false), "主场景：玩家站上按钮，另一只箱子压在开着的门上")
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(3, 1) and _cells_eq(main._sok.boxes, [Vector2i(4, 2), Vector2i(6, 2)]), "主场景：玩家离开按钮，箱子压在门上把门按住，箱子没被夹爆")
	_check(bool(main._sok.gate_open.get(Vector2i(6, 2), false)), "主场景：门被箱子按住保持打开")
	for mv in [Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.DOWN, Sokoban.RIGHT]:
		await _walk(main, [mv])
	_check(main._sok.player == Vector2i(6, 2) and main._sok.boxes.has(Vector2i(7, 2)), "主场景：把箱子推离门格，玩家自己站在门上按住")
	_check(bool(main._sok.gate_open.get(Vector2i(6, 2), false)), "主场景：玩家站在门上时门仍开着")
	await _walk(main, [Sokoban.UP])
	_check(main._sok.player == Vector2i(6, 1) and not bool(main._sok.gate_open.get(Vector2i(6, 2), true)) and main._sok.is_solid(Vector2i(6, 2)), "主场景：玩家离开门格后门关上")
	main.queue_free()
	await process_frame

	# —— 主场景：旧我走到按钮上把门踩开；玩家过门、旧我分叉继续踩按钮、旧我站到门上压住门、最后离开才关上 ——
	var main2: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main2)
	await process_frame
	await process_frame
	main2._load_custom(GHOST_BTN_ROWS, "旧我踩按钮", [], [[5, 5, 11, 5]], [[2, 2]], [[5, 2]])
	await process_frame
	_check(main2._sok.buttons.has(Vector2i(2, 2)) and main2._sok.gates.has(Vector2i(5, 2)) and main2._sok.wires.size() == 6, "旧我踩按钮地图：按钮 (2,2)、门 (5,2)、电线 6 段（每步一个格点）")
	await _walk(main2, [Sokoban.RIGHT, Sokoban.RIGHT])
	_check(main2._sok.player == Vector2i(3, 2) and main2._sok.moves == 2 and main2._remnants.is_empty(), "玩家走到 (3,2)（经过按钮 (2,2)）准备回溯")
	main2._on_tab_pressed()
	await process_frame
	main2._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
	await process_frame
	main2._input(_wheel(MOUSE_BUTTON_WHEEL_UP))
	await process_frame
	_check(main2._scrub_idx == 0 and main2._preview_node()["player"] == Vector2i(1, 2), "时间模式光标退到第 0 步 (1,2)")
	main2._handle_time_key(_key(KEY_ENTER))
	await process_frame
	_check(main2._sok.player == Vector2i(3, 2) and main2._remnants.size() == 1 and int(main2._remnants[0]["lag"]) == 2, "回溯到第 0 步：玩家留在 (3,2)，1 号旧我从 (1,2) 出发落后 2 步")
	_check(main2._sok.ghost_cells == ([Vector2i(1, 2)] as Array[Vector2i]), "回溯完成时逻辑层同步到旧我在 (1,2)")
	_check(not bool(main2._sok.button_down.get(Vector2i(2, 2), true)) and main2._sok.is_solid(Vector2i(5, 2)), "旧我在 (1,2) 还没踩按钮：门关着")
	await _walk(main2, [Sokoban.RIGHT])
	_check(main2._sok.player == Vector2i(4, 2) and main2._remnants.size() == 1, "玩家走到 (4,2)，旧我走到 (2,2)")
	_check(bool(main2._sok.button_down.get(Vector2i(2, 2), false)) and bool(main2._sok.gate_open.get(Vector2i(5, 2), false)) and not main2._sok.is_solid(Vector2i(5, 2)), "旧我踩上按钮 (2,2)：按钮踩下、门 (5,2) 打开")
	_check(main2._sok.supply_path(Vector2i(5, 2)).size() == 7, "旧我踩下的按钮给门供电：供电路径 7 个格点")
	await _walk(main2, [Sokoban.RIGHT])
	_check(main2._sok.player == Vector2i(5, 2) and not bool(main2._sok.button_down.get(Vector2i(2, 2), true)) and bool(main2._sok.gate_open.get(Vector2i(5, 2), false)), "玩家走上开着的门格：旧我离开按钮，玩家站在门上按住，门保持打开")
	_check(main2._remnants.size() == 2, "旧我走到回溯点分出新副本：共 2 个旧我")
	await _walk(main2, [Sokoban.RIGHT])
	_check(main2._sok.player == Vector2i(6, 2) and bool(main2._sok.button_down.get(Vector2i(2, 2), false)) and bool(main2._sok.gate_open.get(Vector2i(5, 2), false)), "玩家离开门格后，新分出的旧我踩上按钮 (2,2)：门继续开着")
	await _walk(main2, [Sokoban.RIGHT])
	_check(main2._sok.player == Vector2i(7, 2) and main2._remnants.size() == 3 and main2._sok.ghost_cells.has(Vector2i(5, 2)), "旧我站到门格 (5,2) 上，另一个旧我离开按钮，同时分出 3 号旧我")
	_check(not bool(main2._sok.button_down.get(Vector2i(2, 2), true)) and bool(main2._sok.gate_open.get(Vector2i(5, 2), false)), "按钮松开但旧我站在门上按住：门仍开着")
	await _walk(main2, [Sokoban.UP])
	_check(main2._sok.player == Vector2i(7, 1) and not main2._sok.ghost_cells.has(Vector2i(5, 2)), "玩家上移：旧我离开门格 (5,2)")
	_check(bool(main2._sok.button_down.get(Vector2i(2, 2), false)) and bool(main2._sok.gate_open.get(Vector2i(5, 2), false)), "3 号旧我从 (1,2) 走到按钮 (2,2) 上，又把门踩开")
	main2.queue_free()
	await process_frame
