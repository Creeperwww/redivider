extends SceneTree
## 编辑器机关截图探针（窗口模式，viewpor 截图）：
## godot --path game -s res://tests/mech_editor_probe.gd
## 画按钮 (2,3)、门 (4,2)，用电线工具拖画两段电线把按钮中心连到门中心；截“拖画中”“接通后（金线）”。

func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	await _frames(2)
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path))


func _run() -> void:
	var State := preload("res://scripts/editor_state.gd")
	State.clear_playtest()
	State.has_open = false
	State.open_rows = []
	State.open_name = ""
	var ed: Node2D = load("res://scenes/editor.tscn").instantiate()
	root.add_child(ed)
	await _frames(3)
	ed._new_board(10, 7)
	ed._recalc_layout()
	ed._name_edit.text = "机关展示"
	ed._paint(Vector2i(3, 1), "wall")
	ed._paint(Vector2i(3, 4), "wall")
	ed._paint(Vector2i(2, 2), "player")
	ed._paint(Vector2i(4, 4), "box")
	ed._paint(Vector2i(6, 2), "box_goal")
	ed._paint(Vector2i(7, 5), "player_goal")
	ed._paint(Vector2i(2, 3), "button")
	ed._paint(Vector2i(4, 2), "gate")
	await _frames(2)
	ed._set_tool("wire")
	# 拖画第一段：按钮 (2,3) 中心格点 (5,7) → (5,5)（往上两格点），鼠标故意偏一点看吸附
	ed._begin_wire(ed._lat_to_px(Vector2i(5, 7)))
	ed._wire_drag_to(ed._lat_to_px(Vector2i(5, 5)) + Vector2(9.0, -5.0))
	await _frames(3)
	await _shot("res://../shots/mech/ed_wire_drag.png")
	ed._end_wire(true)
	# 第二段：(5,5) → (9,5)（门 (4,2) 中心）
	ed._begin_wire(ed._lat_to_px(Vector2i(5, 5)))
	ed._wire_drag_to(ed._lat_to_px(Vector2i(9, 5)) + Vector2(4.0, 6.0))
	ed._end_wire(true)
	await _frames(3)
	await _shot("res://../shots/mech/ed_wired.png")
	print("MECH_ED wires=%s buttons=%s gates=%s lit=%d" % [str(ed._to_wires()), str(ed._to_buttons()), str(ed._to_gates()), ed._wire_lit_set().size()])
	# 悬停预览：切到门工具，鼠标停在 (6,3)
	ed._set_tool("gate")
	Input.warp_mouse(ed._origin + (Vector2(6, 3) + Vector2(0.5, 0.5)) * ed._ts)
	await _frames(4)
	await _shot("res://../shots/mech/ed_hover_gate.png")
	quit(0)
