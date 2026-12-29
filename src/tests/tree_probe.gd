extends SceneTree
## 时间之树视图截图 / 冒烟探针：
## godot --path game --write-movie <dir>/frame.png --fixed-fps 30 -s res://tests/tree_probe.gd -- scenario=tree
## 场景：走 10 步 → 两次回溯分叉（产生废弃旧分支）→ 再走几步 → Tab → X 进入时间之树。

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
	], "树视图", [])
	await _frames(2)
	# 走 10 步（等每步动画播完）
	var dirs: Array = [Sokoban.UP, Sokoban.LEFT, Sokoban.DOWN, Sokoban.DOWN, Sokoban.DOWN, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.RIGHT, Sokoban.UP]
	for d in dirs:
		main._do_move(d)
		await _frames(30)
	# 第一次回溯：退 5 步确认，再走 3 步（历史树出现第一个分叉）
	main._on_tab_pressed()
	await _frames(5)
	for i in 5:
		main._handle_time_key(_key(KEY_Q))
		await _frames(2)
	main._handle_time_key(_key(KEY_ENTER))
	await _frames(10)
	for d: Vector2i in [Sokoban.RIGHT, Sokoban.DOWN, Sokoban.LEFT]:
		main._do_move(d)
		await _frames(30)
	# 第二次回溯：退 4 步确认，再走 2 步（第二个分叉）
	main._on_tab_pressed()
	await _frames(5)
	for i in 4:
		main._handle_time_key(_key(KEY_Q))
		await _frames(2)
	main._handle_time_key(_key(KEY_ENTER))
	await _frames(10)
	for d: Vector2i in [Sokoban.UP, Sokoban.RIGHT]:
		main._do_move(d)
		await _frames(30)
	# Tab → X 进入时间之树；E 移动光标（绿色闪烁环）
	main._on_tab_pressed()
	await _frames(5)
	main._handle_time_key(_key(KEY_X))
	await _frames(8)
	# 点击旧时间线上的早期节点：光标跳过去，盘面预览同步切换（透过遮罩可见）
	var click_target: Vector2 = main._tree_to_screen(main._tree_pos[2], main.get_viewport_rect().size)
	var cp := InputEventMouseButton.new()
	cp.button_index = MOUSE_BUTTON_LEFT
	cp.pressed = true
	cp.position = click_target
	main._unhandled_input(cp)
	var cr := InputEventMouseButton.new()
	cr.button_index = MOUSE_BUTTON_LEFT
	cr.pressed = false
	cr.position = click_target
	main._unhandled_input(cr)
	await _frames(8)
	# 光标推进到当前时间线终点（现在）：旧分支早已走完，三角形应停在分支终点
	for i in 12:
		main._handle_tree_key(_key(KEY_E))
	await _frames(8)
	# 直接截一帧（write-movie 在 4.8 headless 下崩溃，改用 viewport 截图）
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path("res://../shots/tree_view/tree.png"))
	print("TREE_PROBE_OK nodes=%d scrub=%d view=%d" % [main._tree_pos.size(), main._scrub_idx, main._view])
	quit(0)
