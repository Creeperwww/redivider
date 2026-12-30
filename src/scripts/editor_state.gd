class_name EditorState
extends RefCounted
## 主场景与关卡编辑器之间的一次性传递状态（切换场景后静态变量仍然保留）。

## 进入编辑器时带入的关卡（来自游戏当前关卡 / 自定义关卡）；空 = 新建空盘面。
static var open_rows: Array = []
static var open_doors: Array = []
static var open_wires: Array = []
static var open_buttons: Array = []
static var open_gates: Array = []
static var open_name: String = ""
static var open_custom: bool = false
static var open_index: int = 0
## 主场景是否需要恢复“进入编辑器前的那一关”（从编辑器点「返回游戏」时回来）。
static var has_open: bool = false
## 编辑器点「试玩」交给主场景的盘面；非空 = 主场景直接以自定义关卡身份玩它。
static var playtest_rows: Array = []
static var playtest_doors: Array = []
static var playtest_wires: Array = []
static var playtest_buttons: Array = []
static var playtest_gates: Array = []
static var playtest_name: String = ""


static func clear_playtest() -> void:
	playtest_rows = []
	playtest_doors = []
	playtest_wires = []
	playtest_buttons = []
	playtest_gates = []
	playtest_name = ""


## 游戏 → 编辑器：把当前关卡（格子行 + 单向门 + 机关）作为草稿带进编辑器，同时记下返回游戏时该回到哪一关。
static func set_open_game_level(rows: Array, level_name: String, custom: bool, index: int, doors: Array = [], wires: Array = [], buttons: Array = [], gates: Array = []) -> void:
	open_rows = rows.duplicate()
	open_doors = doors.duplicate(true)
	open_wires = wires.duplicate(true)
	open_buttons = buttons.duplicate(true)
	open_gates = gates.duplicate(true)
	open_name = level_name
	open_custom = custom
	open_index = index
	has_open = true
	clear_playtest()


## 编辑器 → 游戏：带着当前盘面（格子行 + 单向门 + 机关）直接试玩。
static func set_playtest(rows: Array, level_name: String, doors: Array = [], wires: Array = [], buttons: Array = [], gates: Array = []) -> void:
	playtest_rows = rows.duplicate()
	playtest_doors = doors.duplicate(true)
	playtest_wires = wires.duplicate(true)
	playtest_buttons = buttons.duplicate(true)
	playtest_gates = gates.duplicate(true)
	playtest_name = level_name
