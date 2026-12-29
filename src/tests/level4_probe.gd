## 第四关截图探针：加载关卡 4，截教学窗与关闭教学窗后的盘面各一张。
extends SceneTree

const MainScene := preload("res://scenes/main.tscn")
const SokobanLib := preload("res://scripts/sokoban.gd")

func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e

func _init() -> void:
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(path: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(path)

func _run() -> void:
	var main: Node = MainScene.instantiate()
	root.add_child(main)
	await _frames(6)
	main._on_level_selected(3)
	await _frames(8)
	_shot("C:/Users/95777/WorkBuddy/2026-12-27-19-59-07/shots/level4.png")
	# 关掉教学窗，走两步（推箱子）再截盘面
	main._handle_key(_key(KEY_ENTER))
	await _frames(3)
	main._do_move(SokobanLib.RIGHT)
	await _frames(2)
	main._do_move(SokobanLib.RIGHT)
	await _frames(2)
	_shot("C:/Users/95777/WorkBuddy/2026-12-27-19-59-07/shots/level4_push.png")
	print("L4_PROBE_OK moves=%d player=%s boxes=%s" % [main._sok.moves, main._sok.player, main._sok.boxes])
	quit(0)
