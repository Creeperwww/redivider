extends SceneTree
## 机关（按钮 / 电线 / 门）截图探针（窗口模式运行，走 viewport 截图）：
## godot --path game -s res://tests/mech_probe.gd
## 场景：按钮 (2,3) 经电线连到门 (4,2)。先截“未踩下”（门关如墙+菱形、电线灰），
## 再踩上按钮截“已触发”（门开成浅绿格、电线金色 + 金点沿电线流动），再离开截恢复关着。

func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	await _frames(2)
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(path))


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
		"# @    #",
		"#      #",
		"# $  . #",
		"#     E#",
		"########",
	], "机关测试",
		[],
		[[5, 7, 5, 5], [5, 5, 9, 5]],
		[[2, 3]],
		[[4, 2]])
	await _frames(4)
	await _shot("res://../shots/mech/closed.png")
	print("MECH_PROBE closed gates=%s wires_on=%d" % [str(main._sok.gate_open), main._sok.wire_on.size()])
	main._do_move(Sokoban.DOWN)
	await _idle(main)
	await _shot("res://../shots/mech/open.png")
	print("MECH_PROBE open gates=%s wires_on=%d" % [str(main._sok.gate_open), main._sok.wire_on.size()])
	# 穿过打开的门
	main._do_move(Sokoban.RIGHT)
	await _idle(main)
	main._do_move(Sokoban.RIGHT)
	await _idle(main)
	main._do_move(Sokoban.RIGHT)
	await _idle(main)
	await _shot("res://../shots/mech/through.png")
	print("MECH_PROBE through player=%s gates=%s" % [str(main._sok.player), str(main._sok.gate_open)])
	main._do_move(Sokoban.UP)
	await _idle(main)
	main._do_move(Sokoban.LEFT)
	await _idle(main)
	main._do_move(Sokoban.LEFT)
	await _idle(main)
	main._do_move(Sokoban.LEFT)
	await _idle(main)
	await _shot("res://../shots/mech/closed2.png")
	print("MECH_PROBE closed2 player=%s gates=%s" % [str(main._sok.player), str(main._sok.gate_open)])
	quit(0)
