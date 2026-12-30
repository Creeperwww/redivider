extends SceneTree
## 旧我身上的“下一步”标记 + 分叉特效截图探针（窗口模式运行，走 viewport 截图）：
## godot --path game -s res://tests/ghost_mark_probe.gd
## 场景 1：回溯后 1 号旧我站在 _log[4]（下一步向下 → 白色箭头）；
## 场景 2：旧我走到 _log[9]，下一步落脚点是回溯点 → 白色圆环（下一步将复刻回溯、分叉）；
## 场景 3：旧我落脚在回溯点 → 从原点分出 2 号，落点处扩散光环。

func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _key(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	return ev


func _shot(path: String) -> void:
	await _frames(2)
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path))


## 等这一步的回放演完（帧率不固定，固定等帧数可能还停在回放中途）
func _idle(main: Node) -> void:
	var guard: int = 0
	while main._anim_active and guard < 6000:
		await process_frame
		guard += 1
	await _frames(2)


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(3)
	main._load_custom([
		"########",
		"#      #",
		"# @$.  #",
		"#  $.  #",
		"#     E#",
		"########",
	], "方向标记", [])
	await _frames(2)
	var dirs: Array = [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN, Sokoban.DOWN, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.UP]
	for d in dirs:
		main._do_move(d)
		await _idle(main)
	# 回溯退 4 步 → 1 号旧我落后 6 步，站在 _log[4]=(1,3)，下一步去 _log[5]=(1,4)（白箭头向下）
	main._on_tab_pressed()
	await _frames(5)
	for i in 4:
		main._handle_time_key(_key(KEY_Q))
		await _frames(2)
	main._handle_time_key(_key(KEY_ENTER))
	await _idle(main)
	await _shot("res://../shots/ghost_mark/arrow.png")
	print("MARK_PROBE arrow log_idx=%d cell=%s" % [main._remnant_log_idx(main._remnants[0]), str(main._remnant_cell(main._remnants[0]))])
	# 走 5 步：1 号旧我跟到 _log[9]=(5,4)，下一步落脚 _log[10] 正好是回溯点 → 白圆环（下一步将复刻回溯、分叉）
	for d2: Vector2i in [Sokoban.RIGHT, Sokoban.UP, Sokoban.UP, Sokoban.LEFT, Sokoban.LEFT]:
		main._do_move(d2)
		await _idle(main)
	await _shot("res://../shots/ghost_mark/ring.png")
	print("MARK_PROBE ring log_idx=%d cell=%s" % [main._remnant_log_idx(main._remnants[0]), str(main._remnant_cell(main._remnants[0]))])
	# 再走一步：1 号落脚在回溯点 → 复刻回溯、从原点 (1,3) 分出 2 号，落点处扩散光环
	main._do_move(Sokoban.LEFT)
	await _idle(main)
	await _shot("res://../shots/ghost_mark/fork_fx.png")
	var fx_t: float = float(main._fork_fx[0]["t"]) if not main._fork_fx.is_empty() else -9.0
	print("MARK_PROBE fx t=%.3f fx_count=%d ghosts=%d g2_cell=%s" % [fx_t, main._fork_fx.size(), main._remnants.size(), str(main._remnant_cell(main._remnants[1]))])
	quit(0)
