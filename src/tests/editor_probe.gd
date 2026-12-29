extends SceneTree
## 关卡编辑器截图 / 冒烟探针：
## godot --path game --write-movie <dir>/frame.png --fixed-fps 30 -s res://tests/editor_probe.gd -- scenario=empty|filled|resizing|loaded|doors|hover|hoverwall|hoverdoor|hoverrev

const State := preload("res://scripts/editor_state.gd")
const LevelsScript := preload("res://scripts/levels.gd")


func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## 把鼠标移到 pos（_process 里的 get_local_mouse_position() 会跟着更新，悬停虚化预览据此绘制）
func _move_mouse(pos: Vector2) -> void:
	Input.warp_mouse(pos)


func _cell_center(ed: Node, cell: Vector2i) -> Vector2:
	return ed._origin + (Vector2(cell) + Vector2(0.5, 0.5)) * ed._ts


func _run() -> void:
	var scenario := "filled"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("scenario="):
			scenario = a.substr(9)
	State.clear_playtest()
	State.has_open = false
	State.open_rows = []
	State.open_name = ""
	if scenario == "loaded":
		State.open_rows = LevelsScript.LIST[4]["rows"]
		State.open_name = String(LevelsScript.LIST[4]["name"])
	var ed: Node2D = load("res://scenes/editor.tscn").instantiate()
	root.add_child(ed)
	await _frames(3)
	match scenario:
		"empty":
			await _frames(24)
		"filled":
			# 画一个小关卡：10 × 7
			ed._new_board(10, 7)
			ed._recalc_layout()
			ed._name_edit.text = "我的新关卡"
			for cell in [Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 4), Vector2i(6, 2), Vector2i(6, 3), Vector2i(6, 4), Vector2i(7, 2), Vector2i(7, 3), Vector2i(7, 4)]:
				ed._paint(cell, "wall")
			ed._paint(Vector2i(4, 3), "box")
			ed._paint(Vector2i(2, 2), "box")
			ed._paint(Vector2i(4, 3), "box_goal")
			ed._paint(Vector2i(5, 2), "box_goal")
			ed._paint(Vector2i(2, 5), "player")
			ed._paint(Vector2i(8, 5), "player_goal")
			ed._set_tool("box")
			await _frames(28)
		"resizing":
			# 拖动右下角把手：8 × 6 → 往右下拉大，截图看拖动中的手柄高亮与尺寸胶囊
			ed._new_board(8, 6)
			ed._recalc_layout()
			for cell in [Vector2i(3, 2), Vector2i(3, 3), Vector2i(4, 2), Vector2i(4, 3)]:
				ed._paint(cell, "wall")
			ed._paint(Vector2i(2, 1), "box")
			ed._set_tool("box")
			ed._begin_resize("br")
			var grid_end: Vector2 = ed._origin + Vector2(ed._cols, ed._rows) * ed._ts
			ed._drag_resize_to(grid_end + Vector2(ed._ts * 3.2, ed._ts * 2.2))
			await _frames(6)
			ed._end_resize()
			await _frames(16)
		"loaded":
			await _frames(28)
		"doors":
			# 边门工具：单向门贴在格子边界上（不占格子），按鼠标所在三角形决定哪条边；右下方预览一扇反向门
			ed._new_board(10, 7)
			ed._recalc_layout()
			ed._name_edit.text = "单向门展示"
			var demo := [
				[Vector2i(5, 2), Vector2i(0, -1)],   # (5,2) 上边，朝上
				[Vector2i(6, 3), Vector2i(1, 0)],    # (6,3) 右边，朝右
				[Vector2i(5, 4), Vector2i(0, 1)],    # (5,4) 下边，朝下
				[Vector2i(4, 3), Vector2i(-1, 0)],   # (4,3) 左边，朝左
			]
			for it in demo:
				ed._place_door(it[0], it[1], false)
			# 再加一扇反方向的（箭头朝里）：(7,3) 上边，方向朝下（从 (7,2) 跨进 (7,3)）
			ed._place_door(Vector2i(7, 3), Vector2i(0, -1), true)
			for cell in [Vector2i(2, 2), Vector2i(2, 4), Vector2i(8, 2), Vector2i(8, 4)]:
				ed._paint(cell, "wall")
			ed._paint(Vector2i(2, 3), "box")
			ed._paint(Vector2i(8, 3), "player_goal")
			ed._paint(Vector2i(7, 5), "player")
			ed._set_tool("door")
			ed._door_rev = false
			ed._refresh_ui()
			_move_mouse(_cell_center(ed, Vector2i(6, 5)) + Vector2(0.38, 0.0) * ed._ts)
			await _frames(26)
		"hover":
			# 悬停虚化预览：工具=箱子，鼠标停在 (4,3) 还没点击 → 该格显示半透明虚化箱子
			ed._new_board(10, 7)
			ed._recalc_layout()
			ed._name_edit.text = "悬停虚化预览"
			for cell in [Vector2i(2, 2), Vector2i(2, 3), Vector2i(2, 4), Vector2i(7, 2), Vector2i(7, 4)]:
				ed._paint(cell, "wall")
			ed._paint(Vector2i(5, 2), "box")
			ed._paint(Vector2i(5, 4), "box_goal")
			ed._paint(Vector2i(3, 5), "player")
			ed._paint(Vector2i(7, 3), "player_goal")
			ed._place_door(Vector2i(5, 3), Vector2i(1, 0), false)
			ed._set_tool("box")
			_move_mouse(_cell_center(ed, Vector2i(4, 3)))
			await _frames(26)
		"hoverwall":
			# 悬停虚化预览：工具=墙，鼠标停在 (4,3) 还没点击 → 该格显示半透明虚化墙
			ed._new_board(10, 7)
			ed._recalc_layout()
			ed._name_edit.text = "悬停虚化预览"
			ed._paint(Vector2i(5, 3), "box")
			ed._set_tool("wall")
			_move_mouse(_cell_center(ed, Vector2i(4, 3)))
			await _frames(26)
		"hoverdoor":
			# 悬停虚化预览：工具=单向门（朝外），鼠标在 (4,3) 上方三角形 → 在上边预览一扇朝上的虚化边门
			ed._new_board(10, 7)
			ed._recalc_layout()
			ed._name_edit.text = "悬停虚化预览"
			ed._paint(Vector2i(2, 2), "wall")
			ed._paint(Vector2i(6, 3), "box")
			ed._paint(Vector2i(7, 4), "player_goal")
			ed._place_door(Vector2i(5, 3), Vector2i(1, 0), false)
			ed._place_door(Vector2i(5, 3), Vector2i(0, -1), false)
			ed._set_tool("door")
			ed._door_rev = false
			ed._refresh_ui()
			_move_mouse(_cell_center(ed, Vector2i(4, 3)) + Vector2(0.0, -0.38) * ed._ts)
			await _frames(26)
		"hoverrev":
			# 悬停虚化预览：工具=单向门（按 R 反向、朝里），鼠标在 (4,3) 右侧三角形 → 在右边预览一扇朝左（从 (5,3) 跨进 (4,3)）的虚化边门
			ed._new_board(10, 7)
			ed._recalc_layout()
			ed._name_edit.text = "悬停虚化预览"
			ed._paint(Vector2i(2, 2), "wall")
			ed._paint(Vector2i(6, 4), "box")
			ed._paint(Vector2i(7, 4), "player_goal")
			ed._place_door(Vector2i(5, 3), Vector2i(1, 0), false)
			ed._set_tool("door")
			ed._door_rev = true
			ed._refresh_ui()
			_move_mouse(_cell_center(ed, Vector2i(4, 3)) + Vector2(0.38, 0.0) * ed._ts)
			await _frames(26)
	quit(0)
