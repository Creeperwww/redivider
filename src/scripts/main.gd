extends Node2D
## REDIVIDER —— 主控制器：负责把 Sokoban 逻辑画出来，并提供界面、输入与存档。
## 正常走每一步都会写入时间线。Tab 进入时间回溯：Q / E 在历史步之间前后挪光标（Q=过去、E=未来；只预览，不改盘面），
## Enter 确认回溯到光标那一步：世界（箱子 / 步数 / 推箱数）回到那一步，但玩家操控的角色不会跟着回溯，留在原地不动；
## 从那一步到你跳走前的整段旧路线打结成环，变成灰色“循环旧我”（衔尾蛇），从分叉点出发。
## 之后你每走成一步，所有循环旧我就沿旧路跟一步；走到旧路线尽头便瞬间回到环的起点
## （环长 = 那段旧路线的步数）。历史不可违逆：旧我前进时不看阻挡，前方的当前自己或箱子都会被强行推动，
## 箱子被顶到墙上就爆炸；当前自己被顶到墙上则本关重新开始。
## 一步的动作分两拍演：先玩家走（0.085s），停顿 GHOST_DELAY（0.25s）让副本蓄势，再让副本滑过去（0.13s）；
## 逻辑在走成那一步时就一次算完，画面只是按时间线回放，所以撤销 / 回溯 / 重来永远对齐最终结果。
## 撤销对每一步都有效（包括时间回溯本身）：撤销栈保存每次动作前的完整状态（棋盘 / 历史树 / 循环旧我），
## 按 Z 或点「撤销」就原样退回上一个动作之前；只有重来 / 换关 / 被挤爆重来才会清空撤销栈。
## 顶栏「编辑」可进入游戏内关卡编辑器（把当前关卡当草稿，也可以从零设计）；自定义关卡存在 user://custom_levels.json，
## 可在选关面板的「自定义关卡」区直接游玩（不计入内置进度）。

const TOP_H := 96.0
const BOTTOM_H := 58.0
## 关卡的下面一律不显示操作提示；进入教学关时弹出一个悬浮窗：
## 第 4 关（下标 3）讲回溯操作，第 5 关（下标 4）讲“因果效应”：平时一次只能推 1 个箱子，回溯后的记录不看阻挡、连锁推动。
const TUTORIAL_BACKTRACK_LEVEL := 3
const TUTORIAL_CAUSAL_LEVEL := 4
const TUTORIAL_BACKTRACK_BODY := "按 Tab 或 C 回溯时间：Q 向过去、E 向未来（或用鼠标滚轮沿时间移动），按 Enter 或空格确认回溯。\n所有物体会回到那一步，只有当前操控的你留在原地不动；\n走过的那段路会变成记录，之后你每走一步，\n它就沿旧路跟一步，还能替你推动挡路的箱子和自己。\n注意：那一步若有箱子正压在你脚下，回溯后你会站在那只箱子上（再走一步就下来，箱子留在原地）。"
const TUTORIAL_CAUSAL_BODY := "平时你一次只能推动 1 个箱子，两个箱子连在一起就推不动。\n但记录是历史的回声：它沿旧路向前、不看前方阻挡——\n由于因果效应，前面叠着几个箱子、还是你自己，都会被它连锁推走。\n箱子被顶到墙上会爆炸，你被顶到墙上爆炸则失败。"
const MOVE_TIME := 0.085
## 玩家走完一步后，循环旧我（副本）起身跟步前的停顿：留出这段延迟，能一眼看清“先玩家、后副本”。
const GHOST_DELAY := 0.25
## 副本沿旧路滑到下一格的时间。
const GHOST_MOVE_TIME := 0.13
## 副本瞬移落点 / 咬回起点时撞开占位者（当前自己或箱子），被撞者滑开的时间。
const GHOST_SHOVE_TIME := 0.10
const SWIPE_DIST := 34.0
const SAVE_PATH := "user://redivider_save.cfg"
const SAVE_VERSION := 2
const NO_BOX := Vector2i(-999, -999)
const NO_CELL := Vector2i(-999, -999)
const CustomLevelsScript := preload("res://scripts/custom_levels.gd")
const EditorStateScript := preload("res://scripts/editor_state.gd")

# ---- 视角 ----
const VIEW_NORMAL := 0
const VIEW_TIME := 1
## 时间之树视图（在时间回溯模式按 X 进入）：整棵历史树横向铺开，根在最左、新节点向右生长。
const VIEW_TREE := 2

# ---- 时间之树布局 ----
## 树坐标：x = 深度（越晚越大，向右生长），y = 分支叶子带（上下错开分支）
const TREE_X_GAP := 54.0
const TREE_Y_GAP := TREE_X_GAP
const TREE_NODE_R := 9.0
const TREE_ZOOM_MIN := 0.3
const TREE_ZOOM_MAX := 2.6

# ---- 配色 ----
const C_FLOOR_A := Color("#1b2538")
const C_FLOOR_B := Color("#1e2940")
const C_FLOOR_EDGE := Color("#2a3752")
const C_WALL_BASE := Color("#2a4fae")
const C_WALL_DARK := Color("#1e3a82")
const C_WALL_TOP := Color("#5c83e6")
const C_WALL_SHADOW := Color("#8fb4f7")
const C_GOAL := Color("#f5b942")
const C_BOX := Color("#e8943a")
const C_BOX_DARK := Color("#93480f")
const C_BOX_STRAP := Color("#ffe0ad")
const C_BOX_OK := Color("#46c08a")
const C_BOX_OK_DARK := Color("#156b4a")
const C_BOX_OK_STRAP := Color("#d6fbe9")
const C_PLAYER_RIM := Color("#2455b4")
const C_PLAYER_BODY := Color("#5c9dff")
const C_PLAYER_EYE := Color("#13264d")
const C_TEXT := Color("#eef3ff")
const C_TEXT_DIM := Color("#93a3c2")
const C_ACCENT := Color("#f5b942")
const C_DOOR_GLOW := Color(0.24, 0.86, 0.55, 0.14)
const C_DOOR_BORDER := Color(0.35, 0.92, 0.62, 0.62)
const C_DOOR_ARROW := Color(0.36, 0.95, 0.62, 0.92)

# ---- 逻辑状态 ----
var _sok: Sokoban
var _level_index: int = 0
## 当前关卡：内置关卡时 _custom_mode = false；自定义关卡（编辑器试玩 / 选关面板里的自定义关卡）时 _custom_mode = true。
var _custom_mode: bool = false
var _current_rows: Array = []
## 当前关卡的单向门列表（每项 [x, y, axis, dir_x, dir_y]，贴在格子边界上，不占格子）。
var _current_doors: Array = []
var _current_name: String = ""
var _custom_levels: Array = []
var _custom_levels_path: String = CustomLevelsScript.SAVE_PATH
var _cleared: Array[bool] = []
var _best_moves: Array[int] = []

# ---- 绘制 ----
var _time: float = 0.0
var _ts: float = 64.0
var _origin: Vector2 = Vector2.ZERO
var _sb_cache: Dictionary = {}

# ---- 动画 ----
var _anim_active: bool = false
var _anim_t: float = 1.0
var _anim_box_from: Vector2i = NO_BOX
var _anim_box_to: Vector2i = NO_BOX
var _bump_t: float = 1.0
var _bump_dir: Vector2i = Vector2i.ZERO
var _bump_tween: Tween
var _facing: Vector2i = Sokoban.DOWN
var _queued_dir: Vector2i = Vector2i.ZERO
## 本回合的回放时间线（纯表现层）：一步的逻辑在 _do_move 里一次性结算完，
## 画面按 _turn["events"] 依次播放——先玩家（0 → MOVE_TIME），停顿 GHOST_DELAY 后副本再动。
## {clock（已播放秒数）, total（总时长）, start_player, start_boxes, start_ghosts,
##  events: [{kind: "player"/"box"/"ghost"/"ghost_snap"/"explode", start, dur, from, to, num, cell}],
##  ghost_first_start: {num: 副本起身时间}}
var _turn: Dictionary = {}
## 回放期间副本的绘制格（num → 格子坐标，可以是两格之间的 Vector2）；静止时为空。
var _draw_ghost_override: Dictionary = {}
## 回放期间“还没起身、正在蓄势”的副本（num → true），用来画暖色蓄势光环。
var _draw_ghost_waiting: Dictionary = {}

# ---- 历史 / 循环旧我 ----
var _history: HistoryTree
## 循环旧我（衔尾蛇）：{num, cells: Array[Vector2i]（环上每一格，cells[0]=分叉点，cells[len]=旧路线尽头）,
##   idx（当前在环上第几格，0..len-1）, len（环长 = 旧路线步数，走完 len 步就回到起点）, rewinds（回溯次数）}
var _remnants: Array[Dictionary] = []
var _remnant_counter: int = 0
## 撤销栈：每次成功动作（正常移动 / 时间回溯）之前压入一份完整状态快照，撤销时原样弹出恢复。
var _undo_stack: Array[Dictionary] = []
var _view: int = VIEW_NORMAL
## 时间回溯光标：当前时间线的节点 id 列表（根 → 现在），以及光标落在第几个
var _time_path: Array[int] = []
var _scrub_idx: int = 0
## 滚轮累计量：触摸板平滑滚动会拆成很多小 factor 的事件，累计满 1 才走一步。
var _scrub_wheel_accum: float = 0.0
## —— 时间之树视图 ——
## 布局缓存：节点 id -> 树坐标（未缩放；x=深度×间距，y=叶子带）。进入视图时构建一次（树在视图内不会变化）。
var _tree_pos: Dictionary = {}
## 布局父指针：节点 id -> 布局上的父节点 id（根为 -1）。按 parent 指针建树，
## 被回溯摘下的旧分支链头也按它记着的分叉点挂回去——视觉上从分叉点分支长出。
var _tree_parent: Dictionary = {}
## 相机：视口中心指向的树坐标（未缩放）与缩放倍率；玩家可拖动平移、滚轮缩放。
var _tree_cam: Vector2 = Vector2.ZERO
var _tree_zoom: float = 1.0
var _tree_dragging: bool = false
var _tree_drag_start: Vector2 = Vector2.ZERO
var _tree_cam_start: Vector2 = Vector2.ZERO
## 本次按住期间是否真的拖动过（区分“点击选节点”与“拖动平移”）。
var _tree_moved: bool = false
## 鼠标悬停的节点 id（-1 = 无）。
var _tree_hover_id: int = -1
## 箱子爆炸特效：{cell: Vector2i, t: 0..1}
var _blasts: Array[Dictionary] = []
var _toast_text: String = ""
var _toast_col: Color = Color.WHITE
var _toast_t: float = 0.0
var _toast_dur: float = 1.5

# ---- 胜利 / 礼花 ----
var _won_active: bool = false
var _seq_token: int = 0
var _confetti: Array[Dictionary] = []
var _confetti_active: bool = false
var _confetti_rng: RandomNumberGenerator

# ---- 触屏 / 鼠标拖动 ----
var _drag_active: bool = false
var _drag_start: Vector2 = Vector2.ZERO

# ---- 界面 ----
var _ui_font: Font
var _bold_font: Font
var _theme: Theme
var _hud_ui: Control
var _overlay_ui: Control
var _dim: ColorRect
var _level_label: Label
var _moves_value: Label
var _moves_pill: Control
var _pushes_value: Label
var _undo_btn: Button
var _tutorial_panel: PanelContainer
var _tutorial_title: Label
var _tutorial_sub: Label
var _tutorial_key_cap: Label
var _tutorial_key_text: Label
var _tutorial_body: Label
var _win_panel: PanelContainer
var _win_title: Label
var _win_sub: Label
var _win_stats: Label
var _win_best: Label
var _btn_win_next: Button
var _select_panel: PanelContainer
var _level_grid: GridContainer
var _custom_grid: GridContainer
var _custom_scroll: ScrollContainer
var _custom_empty_label: Label
var _overlay_mode: String = ""
var _moves_title: Label
var _pushes_title: Label
var _btn_levels: Button
var _btn_restart: Button
## 循环旧我（副本）跟步延迟开关：开 = 副本在玩家走完后停顿 GHOST_DELAY 再动；关 = 立即跟上。
var _ghost_delay: bool = true
var _btn_delay: Button
## 时间之树遮罩的透明度（0 = 完全透明，盘面全可见）与对应滑块。
var _tree_mask_alpha: float = 0.62
var _slider_mask: HSlider
## 玩家被循环旧我挤爆后的死亡状态：定住不能动，只能按 Z 撤回或 R 重开。
var _dead: bool = false


func _ready() -> void:
	_confetti_rng = RandomNumberGenerator.new()
	_load_progress()
	_sok = Sokoban.new()
	_history = HistoryTree.new()
	_build_hud()
	_build_overlay()
	get_viewport().size_changed.connect(_on_viewport_resized)
	if EditorStateScript.playtest_rows.size() > 0:
		# 从关卡编辑器点「试玩」进来：直接以自定义关卡身份玩编辑中的盘面（格子行 + 单向门）
		var test_rows: Array = EditorStateScript.playtest_rows
		var test_doors: Array = EditorStateScript.playtest_doors
		var test_name: String = EditorStateScript.playtest_name
		EditorStateScript.clear_playtest()
		_load_custom(test_rows, test_name, test_doors)
	elif EditorStateScript.has_open:
		# 从编辑器点「返回游戏」：回到进入编辑器前的那一关
		if EditorStateScript.open_custom:
			_load_custom(EditorStateScript.open_rows, EditorStateScript.open_name, EditorStateScript.open_doors)
		else:
			_load_level(EditorStateScript.open_index)
	else:
		_load_level(0)


# =====================================================================
#  存档
# =====================================================================

func _load_progress() -> void:
	var n: int = Levels.LIST.size()
	_cleared.resize(n)
	_best_moves.resize(n)
	for i in n:
		_cleared[i] = false
		_best_moves[i] = 0
	var cfg := ConfigFile.new()
	# 存档带有关卡总数与版本号：关卡增删 / 重排后（总数或版本对不上）旧进度作废，避免沿用错位的通关记录。
	if cfg.load(SAVE_PATH) == OK and int(cfg.get_value("progress", "level_count", 0)) == n and int(cfg.get_value("progress", "save_version", 0)) == SAVE_VERSION:
		for i in n:
			_cleared[i] = bool(cfg.get_value("progress", "cleared_%d" % i, false))
			_best_moves[i] = int(cfg.get_value("progress", "best_%d" % i, 0))


func _save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("progress", "level_count", Levels.LIST.size())
	cfg.set_value("progress", "save_version", SAVE_VERSION)
	for i in Levels.LIST.size():
		cfg.set_value("progress", "cleared_%d" % i, _cleared[i])
		cfg.set_value("progress", "best_%d" % i, _best_moves[i])
	cfg.save(SAVE_PATH)


# =====================================================================
#  关卡流转
# =====================================================================

func _load_level(index: int) -> void:
	_level_index = clampi(index, 0, Levels.LIST.size() - 1)
	_custom_mode = false
	_current_rows = Levels.LIST[_level_index]["rows"]
	_current_doors = []
	if Levels.LIST[_level_index].has("doors"):
		_current_doors = (Levels.LIST[_level_index]["doors"] as Array).duplicate(true)
	_current_name = String(Levels.LIST[_level_index]["name"])
	_start_current_level()
	if _level_index == TUTORIAL_BACKTRACK_LEVEL or _level_index == TUTORIAL_CAUSAL_LEVEL:
		_open_tutorial(_level_index)


## 以自定义关卡身份载入盘面（编辑器试玩 / 选关面板里的自定义关卡）：不弹教学窗，也不写入内置进度。
## rows 只有格子内容；单向门放在格子边界上，通过 doors 单独传入（每项 [x, y, axis, dir_x, dir_y]）。
func _load_custom(rows: Array, level_name: String, doors: Array = []) -> void:
	_custom_mode = true
	_level_index = 0
	_current_rows = (rows as Array).duplicate()
	_current_doors = (doors as Array).duplicate(true)
	_current_name = level_name if level_name.strip_edges() != "" else "未命名关卡"
	_start_current_level()


## 载入当前关卡（_current_rows）的公共流程：重置动画、历史、回溯状态与布局，刷新界面。
func _start_current_level() -> void:
	_kill_anim()
	_view = VIEW_NORMAL
	_close_overlay()
	_seq_token += 1
	_won_active = false
	_confetti_active = false
	_confetti.clear()
	_queued_dir = Vector2i.ZERO
	_facing = Sokoban.DOWN
	_toast_t = 0.0
	_sok.load_level(_current_rows, _current_doors)
	_history.reset(_sok.player, _sok.boxes)
	_reset_time_state()
	_recalc_layout()
	_refresh_hud()
	queue_redraw()


func _recalc_layout() -> void:
	var vs: Vector2 = get_viewport_rect().size
	var area := Rect2(0.0, TOP_H, vs.x, maxf(vs.y - TOP_H - BOTTOM_H, 120.0))
	var gw: int = maxi(_sok.width, 1)
	var gh: int = maxi(_sok.height, 1)
	var fit: float = minf(area.size.x * 0.84 / float(gw), area.size.y * 0.84 / float(gh))
	_ts = clampf(floorf(fit), 20.0, 96.0)
	var board_size := Vector2(gw, gh) * _ts
	_origin = (area.position + (area.size - board_size) * 0.5).round()


func _on_viewport_resized() -> void:
	_recalc_layout()
	queue_redraw()


# =====================================================================
#  输入
# =====================================================================

## 时间模式下的鼠标滚轮：向上滚回到更早，向下滚往后预览（与 Q / E 等价）。
## 用 _input 而不是 _unhandled_input：滚轮落在顶栏按钮上时也能正常回溯。
func _input(event: InputEvent) -> void:
	if _overlay_mode != "":
		return
	if event is InputEventMouseButton and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		if _view == VIEW_TIME:
			_handle_time_wheel(event)
		elif _view == VIEW_TREE:
			# 悬停在遮罩透明度滑块上时，滚轮归滑块用（调透明度），不缩放时间之树
			if _slider_mask != null and _slider_mask.get_global_rect().has_point(_slider_mask.get_global_mouse_position()):
				return
			_handle_tree_wheel(event)
		else:
			return
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if _view == VIEW_TREE:
			_handle_tree_mouse(event)
			return
		if _view != VIEW_NORMAL:
			_drag_active = false
			return
		if event.pressed:
			_drag_active = true
			_drag_start = event.position
		else:
			_drag_active = false
	elif event is InputEventMouseMotion:
		if _view == VIEW_TREE:
			_handle_tree_motion(event)
			return
		if not _drag_active:
			return
		if _view != VIEW_NORMAL:
			_drag_active = false
			return
		var delta: Vector2 = event.position - _drag_start
		if delta.length() >= SWIPE_DIST:
			_drag_active = false
			if absf(delta.x) > absf(delta.y):
				_input_dir(Sokoban.RIGHT if delta.x > 0.0 else Sokoban.LEFT)
			else:
				_input_dir(Sokoban.DOWN if delta.y > 0.0 else Sokoban.UP)


func _handle_key(event: InputEventKey) -> void:
	if not event.pressed:
		return
	# Ctrl+P：进入关卡编辑器（把当前关卡当草稿带过去）
	if event.keycode == KEY_P and event.ctrl_pressed and not event.echo:
		_open_editor()
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_F11:
		if not event.echo:
			_toggle_fullscreen()
		get_viewport().set_input_as_handled()
		return
	# 浮层打开时优先交给浮层
	if _overlay_mode != "":
		match event.keycode:
			KEY_ESCAPE:
				if not event.echo:
					_close_overlay()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if event.echo:
					return
				if _overlay_mode == "win":
					_on_win_primary()
				elif _overlay_mode == "tutorial":
					_close_overlay()
			KEY_TAB, KEY_C:
				if event.echo:
					return
				if _overlay_mode == "tutorial":
					# 教学窗里直接按 Tab / C：关掉教学窗并尝试进入时间回溯
					_close_overlay()
					_on_tab_pressed()
			_:
				return
		get_viewport().set_input_as_handled()
		return
	if _view == VIEW_TIME:
		_handle_time_key(event)
		get_viewport().set_input_as_handled()
		return
	if _view == VIEW_TREE:
		_handle_tree_key(event)
		get_viewport().set_input_as_handled()
		return
	match event.keycode:
		KEY_LEFT, KEY_A:
			_input_dir(Sokoban.LEFT)
		KEY_RIGHT, KEY_D:
			_input_dir(Sokoban.RIGHT)
		KEY_UP, KEY_W:
			_input_dir(Sokoban.UP)
		KEY_DOWN, KEY_S:
			_input_dir(Sokoban.DOWN)
		KEY_Z:
			if not event.echo:
				_on_undo()
		KEY_R:
			if not event.echo:
				_on_restart()
		KEY_N:
			if not event.echo:
				_on_next()
		KEY_TAB, KEY_C:
			if not event.echo:
				_on_tab_pressed()
		KEY_ESCAPE:
			if event.echo:
				return
			if _overlay_mode != "":
				_close_overlay()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if event.echo:
				return
			if _overlay_mode == "" and _sok.won:
				_on_win_primary()
		_:
			return
	get_viewport().set_input_as_handled()


## 时间模式：方向键失效；Q 往左回到更早一步、E 往右去未来一步（只移动光标预览），Enter / 空格确认回溯到光标处，Esc / Tab 返回。
func _handle_time_key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_TAB, KEY_ESCAPE, KEY_C:
			if not event.echo:
				_exit_time_mode()
		KEY_Q:
			if not event.echo:
				_scrub_wheel_accum = 0.0
				_scrub_time(-1)
		KEY_E:
			if not event.echo:
				_scrub_wheel_accum = 0.0
				_scrub_time(1)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not event.echo:
				_confirm_time_jump()
		KEY_X:
			if not event.echo:
				_enter_tree_view()
		KEY_R:
			if not event.echo:
				_restart_level(false)
		KEY_LEFT, KEY_A, KEY_RIGHT, KEY_D, KEY_UP, KEY_W, KEY_DOWN, KEY_S:
			if not event.echo:
				_flash_msg("时间模式里不能走动：按 Q 或滚轮回到更早、E 往后，Enter / 空格确认回溯；按 X 打开时间之树", Color("#ffcf80"))


## —— 时间之树视图 ——
## 在时间回溯模式按 X 进入：整棵历史树横向铺开（根在最左、新节点向右生长），
## 进入时视角自动居中到当前节点；可拖动平移、滚轮缩放；Q / ← 过去、E / → 未来移动光标、
## 点击节点把光标快速选到那一步（省去连按 Q / E，仍需确认）；Enter / 空格确认回溯（成功后自动回到主视角棋盘）。

func _enter_tree_view() -> void:
	if _view != VIEW_TIME or _time_path.is_empty():
		return
	_flush_turn()
	_layout_tree()
	_tree_zoom = 1.0
	# 视角自动居中：把当前（最新的）节点放到画面中央，历史向左延伸、未来向右生长
	_tree_cam = _tree_pos[_history.current]
	_tree_hover_id = -1
	_tree_dragging = false
	_view = VIEW_TREE
	_refresh_hud()
	_flash_msg("时间之树：拖动平移 · 滚轮缩放 · 点击节点快速选到那一步；Q / ← 过去、E / → 未来，选好后按 Enter / 空格确认回溯；X / Esc 返回", Color("#8fe0bd"), 4.0)
	queue_redraw()


func _exit_tree_view() -> void:
	if _view != VIEW_TREE:
		return
	_tree_dragging = false
	_tree_hover_id = -1
	_view = VIEW_TIME
	_refresh_hud()
	queue_redraw()


## 布局：先递归给每个叶子分配连续的 y 带（分支上下错开），父节点 y 取所有子节点的平均（垂直居中）；
## x 一律取深度 × 间距（向右生长）。视图内树不会变化，进入时构建一次即可。
## 按 parent 指针建树（parent 指针从不变，摘链只动 children）：被回溯摘下的旧分支链头
## 记着它的分叉点，于是整棵历史天然是一棵树——旧分支从分叉点分支长出、与时间回溯点相连。
func _layout_tree() -> void:
	_tree_pos.clear()
	_tree_parent.clear()
	var kids: Dictionary = {}
	for id in _history.nodes.size():
		kids[id] = [] as Array
	for id in _history.nodes.size():
		var pid: int = int(_history.nodes[id]["parent"])
		_tree_parent[id] = pid
		if pid >= 0:
			(kids[pid] as Array).append(id)
	var counter: Array = [0]
	_assign_tree(0, counter, kids)


func _assign_tree(id: int, counter: Array, kids: Dictionary) -> void:
	var node: Dictionary = _history.nodes[id]
	var x: float = float(node["depth"]) * TREE_X_GAP
	var ch: Array = kids[id]
	if ch.is_empty():
		_tree_pos[id] = Vector2(x, counter[0] * TREE_Y_GAP)
		counter[0] += 1
		return
	for cid in ch:
		_assign_tree(int(cid), counter, kids)
	var acc: float = 0.0
	for cid in ch:
		acc += _tree_pos[int(cid)].y
	_tree_pos[id] = Vector2(x, acc / float(ch.size()))


## 树坐标 → 屏幕坐标（相机指向的点落在画面中央）。
func _tree_to_screen(p: Vector2, vs: Vector2) -> Vector2:
	return (p - _tree_cam) * _tree_zoom + vs * 0.5


## 树视图滚轮：缩放（围绕视口中心；相机指向的树坐标不变）。
func _handle_tree_wheel(event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	var dir: float = -1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
	_tree_zoom = clampf(_tree_zoom * (1.0 - dir * 0.12), TREE_ZOOM_MIN, TREE_ZOOM_MAX)
	queue_redraw()


func _handle_tree_mouse(event: InputEventMouseButton) -> void:
	if event.pressed:
		_tree_dragging = true
		_tree_moved = false
		_tree_drag_start = event.position
		_tree_cam_start = _tree_cam
	else:
		if _tree_dragging and not _tree_moved:
			_tree_click(event.position)
		_tree_dragging = false


func _handle_tree_motion(event: InputEventMouseMotion) -> void:
	if _tree_dragging:
		var delta: Vector2 = event.position - _tree_drag_start
		if delta.length() > 6.0:
			_tree_moved = true
		if _tree_moved:
			_tree_cam = _tree_cam_start - delta / _tree_zoom
			_tree_hover_id = -1
	else:
		_tree_hover_id = _tree_node_at(event.position)


## 命中检测：返回屏幕坐标处的节点 id（-1 = 无）。
func _tree_node_at(screen_pos: Vector2) -> int:
	if _tree_pos.is_empty():
		return -1
	var vs: Vector2 = get_viewport_rect().size
	var near: int = -1
	var best: float = TREE_NODE_R * clampf(_tree_zoom, 0.7, 1.5) + 8.0
	for id in _tree_pos:
		var sp: Vector2 = _tree_to_screen(_tree_pos[id], vs)
		var d: float = sp.distance_to(screen_pos)
		if d <= best:
			best = d
			near = int(id)
	return near


## 点击节点：把回溯光标快速选到那一步（省去连按 Q / E 的第二种跳时间方法），仍需 Enter / 空格确认才真正回溯。
## 点“现在”只把光标挪过去，不做无意义的分叉。
func _tree_click(screen_pos: Vector2) -> void:
	var id: int = _tree_node_at(screen_pos)
	if id < 0:
		return
	var idx: int = _time_path.find(id)
	if idx == -1:
		_flash_msg("这个节点在被放弃的旧时间线上：光标只能沿当前时间线（亮色的那条）选取", Color("#ffcf80"), 2.6)
		return
	_scrub_wheel_accum = 0.0
	_scrub_idx = idx
	_refresh_hud()
	if idx >= _time_path.size() - 1:
		# 点的是“现在”：光标挪过去即可，不用分叉
		queue_redraw()
		return
	_flash_msg("光标已跳到第 %d 步：按 Enter / 空格 确认回溯到这里" % int(_history.nodes[id]["depth"]), Color("#8fe0bd"), 2.6)
	queue_redraw()


func _handle_tree_key(event: InputEventKey) -> void:
	match event.keycode:
		KEY_X, KEY_ESCAPE, KEY_TAB, KEY_C:
			if not event.echo:
				_exit_tree_view()
		KEY_Q, KEY_LEFT, KEY_A:
			if not event.echo:
				_scrub_wheel_accum = 0.0
				_scrub_time(-1)
		KEY_E, KEY_RIGHT, KEY_D:
			if not event.echo:
				_scrub_wheel_accum = 0.0
				_scrub_time(1)
		KEY_UP, KEY_W, KEY_DOWN, KEY_S:
			if not event.echo:
				_flash_msg("上下键在树里没有作用：用 Q / E 或 ← / → 沿当前时间线移动光标", Color("#ffcf80"), 1.8)
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if not event.echo:
				_confirm_time_jump()
		KEY_R:
			if not event.echo:
				_restart_level(false)


## 时间模式滚轮：向上 = 更早（E），向下 = 往后（Q）。factor 支持高精度触摸板，累计满 1 走一步。
func _handle_time_wheel(event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	var dir: int = -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1
	var amount: float = event.factor
	if amount <= 0.0:
		amount = 1.0
	_scrub_wheel_accum += float(dir) * amount
	while absf(_scrub_wheel_accum) >= 1.0:
		var step: int = 1 if _scrub_wheel_accum > 0.0 else -1
		_scrub_wheel_accum -= float(step)
		_scrub_time(step)


func _toggle_fullscreen() -> void:
	var w := get_window()
	if w.mode == Window.MODE_FULLSCREEN:
		w.mode = Window.MODE_WINDOWED
	else:
		w.mode = Window.MODE_FULLSCREEN


func _input_dir(dir: Vector2i) -> void:
	if _overlay_mode != "" or _sok.won or _dead:
		return
	if _anim_active:
		_queued_dir = dir
		return
	_do_move(dir)


func _do_move(dir: Vector2i) -> void:
	if _overlay_mode != "" or _sok.won or _dead:
		return
	_facing = dir
	var old_player: Vector2i = _sok.player
	# 先拍下动作前的完整状态：只有真的走成一步才压入撤销栈
	var pre: Dictionary = _snapshot_state("move")
	var res: Dictionary = _sok.try_move(dir)
	if not res["moved"]:
		_start_bump(dir)
		return
	_undo_stack.append(pre)
	_anim_active = true
	_anim_t = 0.0
	if res["pushed"]:
		_anim_box_from = res["box_from"]
		_anim_box_to = res["box_to"]
	else:
		_anim_box_from = NO_BOX
		_anim_box_to = NO_BOX
	# 本回合的回放时间线：0 → MOVE_TIME 播玩家的这一步（以及他推的箱子）。
	var events: Array = []
	events.append({"kind": "player", "from": old_player, "to": _sok.player, "start": 0.0, "dur": MOVE_TIME})
	if res["pushed"]:
		events.append({"kind": "box", "from": res["box_from"], "to": res["box_to"], "start": 0.0, "dur": MOVE_TIME})
	# 记录每个副本在本回合开始前站的位置（回放从这里出发）。
	var start_ghosts: Array = []
	for g in _remnants:
		start_ghosts.append({"num": int(g["num"]), "from": _remnant_cell(g)})
	var ghost_first_start: Dictionary = {}
	# 循环旧我：你每走成一步，它们也沿旧路跟一步（可能把当前的自己推走）。
	# 逻辑立即结算，动作写进回放时间线，但要等玩家走完并停顿 GHOST_DELAY 后才开始播放。
	if not _remnants.is_empty():
		var ghost_delay: float = GHOST_DELAY if _ghost_delay else 0.0
		if _advance_ghosts(events, MOVE_TIME + ghost_delay, ghost_first_start):
			return
		_sok.clear_history()
	# 正常移动必定创建历史：记录所有移动结算完毕后的盘面。
	_history.record_move(dir, res["pushed"], _sok.player, _sok.boxes, _sok.moves, _sok.pushes)
	_turn = _build_turn(old_player, pre["boxes"], events, start_ghosts, ghost_first_start)
	_refresh_hud()


## 把本回合的事件整理成回放时间线，并算出这一步的画面总时长。
func _build_turn(start_player: Vector2i, start_boxes: Array, events: Array, start_ghosts: Array, ghost_first_start: Dictionary) -> Dictionary:
	var total: float = MOVE_TIME
	for ev in events:
		total = maxf(total, float(ev["start"]) + float(ev.get("dur", 0.0)))
	return {
		"clock": 0.0,
		"total": total,
		"start_player": start_player,
		"start_boxes": start_boxes.duplicate(),
		"start_ghosts": start_ghosts,
		"events": events,
		"ghost_first_start": ghost_first_start,
	}


## 计算回放时间线上时刻 tau 的画面状态（纯表现层，不改任何逻辑数据）：
## 玩家 / 箱子 / 各副本都可能是两格之间的中间位置（Vector2 格坐标，可带小数）。
## 返回 {player: Vector2, player_k（玩家正在滑动时 0..1，否则 -1）, boxes: Array[Vector2],
##       ghosts: {num: Vector2}, waiting: {num: true}}。
func _turn_visual(tau: float) -> Dictionary:
	var player: Vector2 = Vector2(_turn["start_player"])
	var boxes: Array[Vector2] = []
	for b in _turn["start_boxes"]:
		boxes.append(Vector2(b))
	var ghosts: Dictionary = {}
	for sg in _turn["start_ghosts"]:
		ghosts[int(sg["num"])] = Vector2(sg["from"])
	var waiting: Dictionary = {}
	var first_start: Dictionary = _turn["ghost_first_start"]
	for num in first_start:
		if tau < float(first_start[num]):
			waiting[int(num)] = true
	var player_k: float = -1.0
	var events: Array = _turn["events"]
	for ev in events:
		var st: float = float(ev["start"])
		if st > tau:
			continue
		var dur: float = float(ev.get("dur", 0.0))
		var k: float = 1.0
		if dur > 0.0:
			k = clampf((tau - st) / dur, 0.0, 1.0)
		match String(ev["kind"]):
			"player":
				var pf: Vector2 = Vector2(ev["from"])
				var pt: Vector2 = Vector2(ev["to"])
				if k >= 1.0:
					player = pt
				else:
					player = pf.lerp(pt, _ease(k))
					player_k = k
			"box":
				var bf: Vector2 = Vector2(ev["from"])
				var bi: int = boxes.find(bf)
				if bi != -1:
					boxes[bi] = bf.lerp(Vector2(ev["to"]), _ease(k))
			"ghost":
				var gf: Vector2 = Vector2(ev["from"])
				ghosts[int(ev["num"])] = gf.lerp(Vector2(ev["to"]), _ease(k))
			"ghost_snap":
				ghosts[int(ev["num"])] = Vector2(ev["to"])
			"explode":
				var eb: int = boxes.find(Vector2(ev["cell"]))
				if eb != -1:
					boxes.remove_at(eb)
	return {"player": player, "player_k": player_k, "boxes": boxes, "ghosts": ghosts, "waiting": waiting}


func _start_bump(dir: Vector2i) -> void:
	if _bump_tween != null and _bump_tween.is_running():
		_bump_tween.kill()
	_bump_dir = dir
	_bump_t = 0.0
	_bump_tween = create_tween()
	_bump_tween.tween_property(self, "_bump_t", 1.0, 0.14)


## 立刻终止当前这一步的回放（不看动画了，画面直接对齐已经结算完的逻辑状态）。
func _kill_anim() -> void:
	_anim_active = false
	_turn = {}
	_anim_t = 1.0
	_anim_box_from = NO_BOX
	_anim_box_to = NO_BOX
	_draw_ghost_override = {}
	_draw_ghost_waiting = {}


## 立刻结束正在回放的一步并跳到这一步的最终画面：逻辑早已结算完，只是表现层收尾；
## 还没轮到播放的爆炸特效也立刻点燃。进入时间回溯前调用（保证历史与盘面完全对齐）。
func _flush_turn() -> void:
	_kill_anim()
	for b in _blasts:
		b["t"] = maxf(0.0, float(b["t"]))


func _on_anim_finished() -> void:
	_anim_active = false
	_turn = {}
	_anim_t = 1.0
	_anim_box_from = NO_BOX
	_anim_box_to = NO_BOX
	_refresh_hud()
	if _sok.won:
		_begin_win()
		return
	if _queued_dir != Vector2i.ZERO and _overlay_mode == "":
		var d: Vector2i = _queued_dir
		_queued_dir = Vector2i.ZERO
		_do_move(d)


func _begin_win() -> void:
	if _won_active:
		return
	_won_active = true
	if not _custom_mode:
		var idx: int = _level_index
		_cleared[idx] = true
		if _best_moves[idx] == 0 or _sok.moves < _best_moves[idx]:
			_best_moves[idx] = _sok.moves
		_save_progress()
	_spawn_confetti()
	var token: int = _seq_token
	var timer := get_tree().create_timer(0.55)
	timer.timeout.connect(_try_show_win_overlay.bind(token))


func _try_show_win_overlay(token: int) -> void:
	if token != _seq_token or not _sok.won or _overlay_mode != "":
		return
	_show_win_overlay()


# =====================================================================
#  操作
# =====================================================================

func _on_undo() -> void:
	if _view != VIEW_NORMAL or _overlay_mode == "select" or _overlay_mode == "tutorial":
		return
	if _undo_stack.is_empty():
		return
	var snap: Dictionary = _undo_stack.pop_back()
	_kill_anim()
	_close_overlay()
	_seq_token += 1
	_queued_dir = Vector2i.ZERO
	_won_active = false
	_confetti_active = false
	_confetti.clear()
	_blasts.clear()
	_facing = Sokoban.DOWN
	_dead = false
	_restore_state(snap)
	_refresh_hud()
	queue_redraw()
	if String(snap["kind"]) == "jump":
		_flash_msg("已撤销时间回溯：回到回溯前的时间线（循环旧我一并撤销）", Color("#ffcf80"), 2.0)


## 撤销栈是否还有可撤销的动作（含时间回溯）。
func _can_undo() -> bool:
	return not _undo_stack.is_empty()


## 拍下此刻的完整状态快照：棋盘、历史树（含分支挂载关系）、循环旧我及其编号。kind = "move" / "jump"。
func _snapshot_state(kind: String) -> Dictionary:
	return {
		"kind": kind,
		"player": _sok.player,
		"boxes": _sok.boxes.duplicate(),
		"moves": _sok.moves,
		"pushes": _sok.pushes,
		"history": _history.snapshot(),
		"remnants": _remnants.duplicate(true),
		"remnant_counter": _remnant_counter,
	}


## 按快照原样恢复（撤销 = 弹出最近一次动作前的快照）：棋盘、历史树、循环旧我全部回到那一刻。
func _restore_state(snap: Dictionary) -> void:
	_sok.set_state(snap["player"], snap["boxes"], int(snap["moves"]), int(snap["pushes"]))
	_history.restore(snap["history"])
	_remnants.clear()
	for g in (snap["remnants"] as Array).duplicate(true):
		_remnants.append(g)
	_remnant_counter = int(snap["remnant_counter"])


func _on_restart() -> void:
	if _overlay_mode == "select" or _overlay_mode == "tutorial":
		return
	_restart_level(false)


## 切换循环旧我（副本）的跟步延迟开关。
func _on_toggle_ghost_delay() -> void:
	_ghost_delay = not _ghost_delay
	_btn_delay.text = "延迟：开" if _ghost_delay else "延迟：关"


## 本关重新开始：棋盘、历史、路线、副本、爆炸特效全部清空。crushed = 被副本挤爆。
func _restart_level(crushed: bool = false) -> void:
	_kill_anim()
	_close_overlay()
	_seq_token += 1
	_queued_dir = Vector2i.ZERO
	_won_active = false
	_confetti_active = false
	_confetti.clear()
	_view = VIEW_NORMAL
	_facing = Sokoban.DOWN
	_dead = false
	_sok.reset()
	_history.reset(_sok.player, _sok.boxes)
	_reset_time_state()
	_refresh_hud()
	queue_redraw()
	if crushed:
		_flash_msg("你被循环的旧我挤爆了！本关重新开始", Color("#ff9a9a"), 2.4)


func _on_next() -> void:
	if _overlay_mode == "select" or _overlay_mode == "tutorial" or _dead:
		return
	if _custom_mode:
		_load_level(0)
	else:
		_load_level((_level_index + 1) % Levels.LIST.size())


func _on_win_primary() -> void:
	if _custom_mode or _level_index >= Levels.LIST.size() - 1:
		_load_level(0)
	else:
		_on_next()


func _on_level_selected(index: int) -> void:
	_load_level(index)


func _on_custom_level_selected(index: int) -> void:
	if index < 0 or index >= _custom_levels.size():
		return
	var item: Dictionary = _custom_levels[index]
	_load_custom(item["rows"], String(item["name"]), item.get("doors", []))


func _on_editor_from_select() -> void:
	_close_overlay()
	_open_editor()


## 打开关卡编辑器：把当前关卡（内置或自定义）作为草稿带过去，可以改，也可以从零设计新关卡。
func _open_editor() -> void:
	if _overlay_mode != "" or _view != VIEW_NORMAL:
		return
	_prepare_editor_state()
	_goto_editor()


## 把当前关卡与“返回游戏时该回哪一关”的信息交给编辑器（测试里单独调用它检查状态）。
func _prepare_editor_state() -> void:
	EditorStateScript.set_open_game_level(_current_rows, _current_name, _custom_mode, _level_index, _current_doors)


func _goto_editor() -> void:
	# 自动化测试里主场景不是 current_scene（为 null），此时不真的切换场景。
	# 用 call_deferred 把场景切换推迟到当前输入/信号处理结束之后，避免在 _unhandled_input
	# 回调里同步 change_scene 导致当前场景被立即释放而卡死/崩溃。
	if get_tree().current_scene != null:
		get_tree().change_scene_to_file.call_deferred("res://scenes/editor.tscn")


func _flash_msg(text: String, col: Color, dur: float = 1.5) -> void:
	_toast_text = text
	_toast_col = col
	_toast_t = dur
	_toast_dur = dur


# =====================================================================
#  时间回溯：光标 / 确认分叉 / 循环旧我（衔尾蛇）
# =====================================================================

## Tab：普通盘面 ↔ 时间回溯模式（同一个盘面；时间模式只移动历史光标，不改盘面、不建节点）。
func _on_tab_pressed() -> void:
	if _overlay_mode != "" or _dead:
		return
	if _view == VIEW_NORMAL:
		if _sok.won:
			_flash_msg("先撤销或重来，再进入时间模式", Color("#ffcf80"))
			return
		# 若这一步的动画还没播完：逻辑早已结算，直接跳到最终画面再进入时间模式
		_flush_turn()
		_queued_dir = Vector2i.ZERO
		_view = VIEW_TIME
		_time_path = _history.path_to(_history.current)
		_scrub_idx = _time_path.size() - 1
		_scrub_wheel_accum = 0.0
		if _time_path.size() <= 1:
			_flash_msg("还没走过一步：先回棋盘走几步，再回来回溯", Color("#ffcf80"), 2.2)
		else:
			_flash_msg("时间回溯：按 Q 或上下滚轮回到更早，再按 Enter / 空格确认回溯到这里（之后那一段旧路线会打结成循环旧我）；按 X 打开时间之树", Color("#8fe0bd"), 2.8)
	else:
		_view = VIEW_NORMAL
		_time_path.clear()
		_scrub_idx = 0
		_scrub_wheel_accum = 0.0
	_refresh_hud()
	queue_redraw()


func _exit_time_mode() -> void:
	if _view != VIEW_TIME:
		return
	_view = VIEW_NORMAL
	_time_path.clear()
	_scrub_idx = 0
	_scrub_wheel_accum = 0.0
	_refresh_hud()
	queue_redraw()


## 时间模式 / 时间之树 Q / E / ← / →：沿当前时间线把光标往前（更早）或往后（更晚）挪一步；只改预览，不改盘面与历史。
func _scrub_time(delta: int) -> void:
	if (_view != VIEW_TIME and _view != VIEW_TREE) or _time_path.is_empty():
		return
	var ni: int = _scrub_idx + delta
	if ni < 0:
		_flash_msg("已经回到本关最开始的第 0 步了", Color("#ffcf80"), 1.6)
		return
	if ni > _time_path.size() - 1:
		_flash_msg("已经是现在了（要按 Q 回到更早才能分叉）", Color("#ffcf80"), 1.6)
		return
	_scrub_idx = ni
	_refresh_hud()
	queue_redraw()


## 光标是否停在“过去”的某一步上（此时盘面画的是历史预览）。
## 时间模式与时间之树（时间模式的子功能）都生效：树视图下透过遮罩的盘面也同步预览光标所在时间。
func _preview_active() -> bool:
	return (_view == VIEW_TIME or _view == VIEW_TREE) and not _time_path.is_empty() and _scrub_idx < _time_path.size() - 1


## 光标所在的历史节点。
func _preview_node() -> Dictionary:
	return _history.nodes[_time_path[clampi(_scrub_idx, 0, _time_path.size() - 1)]]


## 光标所在的那一步，是否有箱子正压在玩家现在站的位置上。
## 回溯时人留在原地不动：那一步压在自己脚下的箱子不会消失，人会直接站到这只箱子上（再走一步就下来，箱子留在原地）。
func _preview_stands_on_box() -> bool:
	if not _preview_active():
		return false
	return (_preview_node()["boxes"] as Array).has(_sok.player)


## 时间模式 Enter：确认回溯到光标所在的那一步（必须比现在更早）。
## 回溯完成时：世界（箱子、步数、推箱数）回到光标那一步，但玩家操控的角色不会跟着回溯——它留在原地不动。
## 如果光标那一步有箱子正占着原地不动的自己脚下这一格：箱子不挤开也不挤爆，人直接站在箱子上（再走一步就下来，箱子留在原地）。
## 旧时间线上“这一步之后直到你跳走前”的整段路线从此打结成环，变成灰色循环旧我（从这一步的位置出发）；
## 历史树在这一步下挂出新的分叉（跳转节点，站位 = 原地不动的你），旧分支节点保留但不再挂在当前时间线上。
func _confirm_time_jump() -> void:
	if (_view != VIEW_TIME and _view != VIEW_TREE) or _time_path.is_empty():
		return
	if _scrub_idx >= _time_path.size() - 1:
		_flash_msg("这里就是现在：先按 Q 回到更早的某一步，再按 Enter / 空格确认回溯", Color("#ffcf80"), 2.2)
		return
	# 角色留在原地不动：当前位置就是现在站着的地方；光标那一步的节点快照（含那时的箱子）
	var stay: Vector2i = _sok.player
	var x_id: int = _time_path[_scrub_idx]
	var x: Dictionary = _history.nodes[x_id]
	# 拍下回溯前的完整状态：之后按 Z / 「撤销」就能撤销这次回溯，退回原来的时间线
	var pre: Dictionary = _snapshot_state("jump")
	var suffix: Array[int] = []
	for k in range(_scrub_idx + 1, _time_path.size()):
		suffix.append(_time_path[k])
	# 轨迹（过去的自己）：从折返点出发，沿被跳过的旧路线走到跳走点，这段路会按原样重演；
	# 走到尽头时“过去的自己”会复刻你当初的折返，递归地再折返到更早的折返点（看起来像无限循环，实则层层递进、层数有限）。
	var cells: Array[Vector2i] = []
	cells.append(x["player"])
	for nid in suffix:
		cells.append(_history.nodes[nid]["player"])
	var n: int = suffix.size()
	# 世界回到光标那一步的箱子分布；若有一只箱子正好占着原地不动的自己脚下这一格，箱子照常保留，人站在它上面。
	var kept: Array[Vector2i] = []
	for b in x["boxes"]:
		if not kept.has(b):
			kept.append(b)
	var on_box: bool = kept.has(stay)
	# 旧分支从分叉点摘下来（节点仍保留在历史里），换上新分叉
	_undo_stack.append(pre)
	_history.detach_child(x_id, suffix[0])
	_history.add_jump(x_id, stay, kept, int(x["moves"]), int(x["pushes"]))
	# 回退已有旧我：回溯到更早的某一步时，已有的旧我都要回到它们当时所在的位置——
	# 「诞生于回溯目标之后」的旧我回到各自环的起点（等于还没开始走），
	# 「诞生于回溯目标之前」的旧我则回退到它们在那一刻已经走了的步数对应位置（idx 回退、折返次数相应减少）。
	# 旧我的步数用 moves 差来算（moves 只在真正走一步时 +1，jump 回溯节点不 +1），
	# 这样无论中间经历过多少次回溯、夹杂多少个 jump，都不会把 jump 误算成旧我的步数。
	var _back_moves: int = int(x["moves"])
	for _g in _remnants:
		var _bm: int = int(_g["born_moves"])
		var _glen: int = int(_g["len"])
		if _bm >= _back_moves:
			# 诞生于本次回溯目标之后：当时这条旧我还不存在，回退到环起点（一步都还没走）
			_g["idx"] = 0
			_g["rewinds"] = 0
			continue
		var _steps: int = _back_moves - _bm
		if _glen > 0:
			_g["idx"] = _steps % _glen
			_g["rewinds"] = _steps / _glen
	_remnant_counter += 1
	var g: Dictionary = {
		"num": _remnant_counter,
		"cells": cells,
		"idx": 0,
		"len": n,
		"rewinds": 0,
		# 这条轨迹诞生于历史树的哪一层（折返点的 depth / moves）。回溯预览时，只要光标那一步走到了
		# 这一层，就说明“过去的自己”在当时已经存在，要把它当时站的位置一并画出来。
		# 注意：旧我的步数必须用 moves 差来算，而不是 depth 差——depth 在 jump 节点也会 +1，
		# 但旧我只在玩家真正「走一步」（move 节点）时才跟一步；多次回溯后中间会夹杂多个 jump，
		# 用 depth 差会把这些 jump 误算成旧我的步数，导致越早诞生的旧我落后得越多。
		"born_depth": int(x["depth"]),
		"born_moves": int(x["moves"]),
	}
	_remnants.append(g)
	# 回溯完成：世界（箱子、步数、推箱数）回到光标节点，玩家操控的这个自己跳回那一步的位置；
	# 被跳过的旧路线作为“轨迹（过去的自己）”重演。玩家原先的步数撤销栈已过期（清空），
	# 但主场景的撤销栈保留：按 Z 可以撤销这次回溯本身，退回原来的时间线。
	_sok.set_state(stay, kept, int(x["moves"]), int(x["pushes"]))
	_kill_anim()
	_queued_dir = Vector2i.ZERO
	_facing = Sokoban.DOWN
	_won_active = false
	_confetti_active = false
	_confetti.clear()
	_seq_token += 1
	_view = VIEW_NORMAL
	_time_path.clear()
	_scrub_idx = 0
	_refresh_hud()
	queue_redraw()
	if on_box:
		_flash_msg("已回溯到第 %d 步：你留在原地，站在了脚下的箱子上（再走一步就下来，箱子留在原地）；%d 号循环旧我从那时出发，%d 步一循环" % [int(x["depth"]), int(g["num"]), n], Color("#8fe0bd"), 3.2)
	else:
		_flash_msg("已回溯到第 %d 步：世界回去了、你留在原地；%d 号循环旧我从那时出发，%d 步一循环，你每走一步它跟一步" % [int(x["depth"]), int(g["num"]), n], Color("#8fe0bd"), 3.0)
	# 极端情况：回溯后的盘面恰好同时满足“箱子都在箱子终点 + 你站在玩家终点”，直接判定通关
	if _sok.won:
		_begin_win()


## 你走成一步后：所有循环旧我沿各自的环前进一格。
## 逻辑立即结算；每个动作同时写进本回合的回放时间线 events，由画面按时间播放（先玩家、停顿后副本）。
## t0 = 副本起身的时间点（玩家走完 + GHOST_DELAY）；ghost_first_start 记录每个副本的起身时间。
## 返回是否把当前的自己挤爆（此时进入死亡状态：动不了，只能 Z 撤回或 R 重开）。
func _advance_ghosts(events: Array, t0: float, ghost_first_start: Dictionary) -> bool:
	var exploded: int = 0
	# 旧我走到环终点后「咬尾」折返回起点的时刻：紧跟「滑到终点」结束（不再额外停顿），
	# 让旧我到达终点的那一刻就立即瞬移回起点，而不是先停在终点、下一步才瞬移。
	var t_bite: float = t0 + GHOST_MOVE_TIME
	for g in _remnants:
		ghost_first_start[int(g["num"])] = t0
		var r: Dictionary = _advance_one_ghost(g, events, t0, t_bite)
		if r["crush"]:
			# 任何一个自己（被挤到墙 / 逆向门上 = 历史被抹除 = 祖父悖论）→ 死亡：
			# 不重开、不弹窗，玩家定住，只能按 Z 撤回或 R 重开。
			_kill_anim()
			_dead = true
			_flash_msg("你被循环的旧我挤爆了！按 Z 撤回，或按 R 重新开始", Color("#ff9a9a"), 2.6)
			return true
		exploded += (r["exploded"] as Array).size()
	if exploded > 0:
		_flash_msg("过去的自己把箱子顶到了墙上：箱子爆炸 ×%d" % exploded, Color("#ffb27a"), 1.8)
	return false


## 单个循环旧我前进一步：走到环上的下一格；若走到旧路线尽头（idx + 1 == len），
## 立刻瞬间回到环的起点（衔尾蛇回头，回溯的冲击同样会撞开起点上的东西）。
## 返回 {crush, exploded}；动作同时写入回放时间线 events（滑步 / 瞬移 / 推人推箱 / 爆炸）。
func _advance_one_ghost(g: Dictionary, events: Array, t_slide: float, t_bite: float) -> Dictionary:
	var out := {"crush": false, "exploded": [] as Array}
	var cells: Array = g["cells"]
	var n: int = int(g["len"])
	if n <= 0 or cells.size() < 2:
		return out
	var num: int = int(g["num"])
	var idx: int = clampi(int(g["idx"]), 0, n - 1)
	var from_cell: Vector2i = cells[idx]
	var to_cell: Vector2i = cells[idx + 1]
	var d: Vector2i = to_cell - from_cell
	if absi(d.x) + absi(d.y) == 1:
		# 相邻格：副本沿旧路滑过去
		events.append({"kind": "ghost", "num": num, "from": from_cell, "to": to_cell, "start": t_slide, "dur": GHOST_MOVE_TIME})
	else:
		# 不相邻：瞬间出现在落点
		events.append({"kind": "ghost_snap", "num": num, "from": from_cell, "to": to_cell, "start": t_slide})
	var step_res: Dictionary = _ghost_step(from_cell, to_cell, events, t_slide)
	if step_res["crush"]:
		out["crush"] = true
		return out
	for cell in step_res["exploded"]:
		(out["exploded"] as Array).append(cell)
	if idx + 1 == n:
		# 走到这条轨迹的尽头（当初跳走的那一点）：复刻当初的折返——跳回折返点重演。
		# 只要时间正着走就永远循环（“看起来无限循环”），不会因为折返次数用完而消失；
		# 它要消失，只能是你主动回溯到它还没诞生的时刻之前（由 _confirm_time_jump 决定是否保留这条轨迹）。
		var back_res: Dictionary = _ghost_step(to_cell, cells[0], events, t_bite)
		if back_res["crush"]:
			out["crush"] = true
			return out
		for cell in back_res["exploded"]:
			(out["exploded"] as Array).append(cell)
		events.append({"kind": "ghost_snap", "num": num, "from": to_cell, "to": cells[0], "start": t_bite})
		g["idx"] = 0
		g["rewinds"] = int(g["rewinds"]) + 1
	else:
		g["idx"] = idx + 1
	return out


## 旧我从 from_cell 走到 to_cell（逻辑立即结算，占位者被推的动作写进回放时间线 events）：
## - 相邻格：按 push_chain 强行推进（前方是当前自己或箱子都会被推着走，贴墙的箱子爆炸、贴墙的自己被挤爆）；
## - 不相邻（衔尾蛇回头 / 因被推而记录不连续的路线）：瞬移落点；落点有人或箱子时，朝行进方向撞开。
func _ghost_step(from_cell: Vector2i, to_cell: Vector2i, events: Array, t_start: float) -> Dictionary:
	var out := {"ok": true, "crush": false, "exploded": [] as Array, "pushed_player": false, "pushed_boxes": 0}
	if _sok.is_wall(to_cell):
		return out
	var d: Vector2i = to_cell - from_cell
	if d == Vector2i.ZERO:
		return out
	if absi(d.x) + absi(d.y) == 1:
		_record_shove(out, _sok.push_chain(from_cell, d), events, t_start, GHOST_MOVE_TIME)
		return out
	var occupied: bool = _sok.player == to_cell or _sok.box_index_at(to_cell) != -1
	if not occupied:
		return out
	var dir := Vector2i.ZERO
	if absi(d.x) >= absi(d.y) and d.x != 0:
		dir = Vector2i(signi(d.x), 0)
	elif d.y != 0:
		dir = Vector2i(0, signi(d.y))
	if dir == Vector2i.ZERO:
		dir = Sokoban.DOWN
	_record_shove(out, _sok.push_chain(to_cell - dir, dir), events, t_start, GHOST_SHOVE_TIME)
	return out


## 汇总一次强制推动的结果，并把“谁被推着从哪滑到哪 / 哪个箱子在何时爆炸”写进回放时间线。
func _record_shove(out: Dictionary, res: Dictionary, events: Array, t_start: float, dur: float) -> void:
	if res["crush"]:
		out["crush"] = true
		return
	if not res["ok"]:
		return
	out["pushed_player"] = res["pushed_player"]
	out["pushed_boxes"] = int(res["pushed_boxes"])
	for cell in res["exploded"]:
		(out["exploded"] as Array).append(cell)
		_spawn_blast(cell, t_start + dur)
		events.append({"kind": "explode", "cell": cell, "start": t_start + dur})
	for m in res["moved"]:
		events.append({
			"kind": "player" if String(m["kind"]) == "player" else "box",
			"from": m["from"],
			"to": m["to"],
			"start": t_start,
			"dur": dur,
		})


# ---------------------------------------------------------------- 循环旧我状态

func _reset_time_state() -> void:
	_remnants.clear()
	_remnant_counter = 0
	_blasts.clear()
	_time_path.clear()
	_scrub_idx = 0
	_scrub_wheel_accum = 0.0
	_undo_stack.clear()


func _remnant_cell(g: Dictionary) -> Vector2i:
	var cells: Array = g["cells"]
	if cells.is_empty():
		return Vector2i.ZERO
	return cells[clampi(int(g["idx"]), 0, cells.size() - 1)]


## 生成一次箱子爆炸特效；delay > 0 表示逻辑虽已结算，但要等回放走到那一刻（t 从 -delay 倒数到 0）才真正炸开。
func _spawn_blast(cell: Vector2i, delay: float = 0.0) -> void:
	_blasts.append({"cell": cell, "t": -maxf(delay, 0.0)})


# =====================================================================
#  界面：HUD
# =====================================================================

func _build_hud() -> void:
	# 嵌入式中文字体（Noto Sans SC 按需裁剪子集）：桌面版可以读系统字体，但 Web 版
	# 浏览器不允许访问系统字体、Godot 导出也不内置中文字形，会显示缺字方框，必须打包字体。
	_ui_font = preload("res://fonts/NotoSansSC-Regular-subset.ttf")
	_bold_font = preload("res://fonts/NotoSansSC-Bold-subset.ttf")

	_theme = Theme.new()
	_theme.default_font = _ui_font
	_theme.default_font_size = 18

	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 10
	add_child(hud_layer)
	_hud_ui = Control.new()
	_hud_ui.theme = _theme
	_hud_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(_hud_ui)
	_hud_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# ---------- 顶栏 ----------
	var top_margin := MarginContainer.new()
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_ui.add_child(top_margin)
	top_margin.anchor_left = 0.0
	top_margin.anchor_right = 1.0
	top_margin.anchor_top = 0.0
	top_margin.anchor_bottom = 0.0
	top_margin.offset_left = 26.0
	top_margin.offset_right = -26.0
	top_margin.offset_top = 14.0
	top_margin.offset_bottom = 14.0 + 64.0

	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _panel_style(Color("#131c2e"), 0.94, 20, Color("#2a3a58"), 1, 20, 8, 12, Color(0, 0, 0, 0.35)))
	top_margin.add_child(bar)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(row)

	# 左：标题 + 关卡胶囊
	var left := HBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	left.add_theme_constant_override("separation", 14)
	row.add_child(left)

	var title := _make_label("REDIVIDER", 30, C_TEXT, true)
	left.add_child(title)

	var level_pill := PanelContainer.new()
	level_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	level_pill.add_theme_stylebox_override("panel", _panel_style(Color(0.96, 0.73, 0.26, 0.13), 1.0, 14, Color(0.96, 0.73, 0.26, 0.45), 1, 14, 5))
	left.add_child(level_pill)
	_level_label = _make_label("", 17, Color("#ffd57d"))
	level_pill.add_child(_level_label)

	# 中：统计
	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 10)
	stats.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(stats)
	var mv := _make_stat_pill("步数")
	stats.add_child(mv[0])
	_moves_pill = mv[0]
	_moves_value = mv[1]
	_moves_title = mv[2]
	var ps := _make_stat_pill("推箱")
	stats.add_child(ps[0])
	_pushes_value = ps[1]
	_pushes_title = ps[2]

	# 右：按钮
	var right := HBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.alignment = BoxContainer.ALIGNMENT_END
	right.add_theme_constant_override("separation", 8)
	row.add_child(right)

	_btn_levels = _make_button("关卡", false)
	_btn_levels.pressed.connect(_open_level_select)
	right.add_child(_btn_levels)
	_undo_btn = _make_button("撤销", false)
	_undo_btn.pressed.connect(_on_undo)
	right.add_child(_undo_btn)
	_btn_restart = _make_button("重来", false)
	_btn_restart.pressed.connect(_on_restart)
	right.add_child(_btn_restart)

	# ---------- 右上角：树遮罩透明度滑块 + 旧我跟步延迟开关（在其下方） ----------
	var slider_anchor := Control.new()
	slider_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_ui.add_child(slider_anchor)
	slider_anchor.anchor_left = 1.0
	slider_anchor.anchor_right = 1.0
	slider_anchor.anchor_top = 0.0
	slider_anchor.anchor_bottom = 0.0
	slider_anchor.offset_left = -150.0
	slider_anchor.offset_right = -26.0
	slider_anchor.offset_top = 14.0 + 64.0 + 12.0
	slider_anchor.offset_bottom = 14.0 + 64.0 + 12.0 + 40.0
	var mask_row := HBoxContainer.new()
	mask_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mask_row.add_theme_constant_override("separation", 8)
	slider_anchor.add_child(mask_row)
	var mask_label := Label.new()
	mask_label.text = "遮罩"
	mask_label.add_theme_font_override("font", _ui_font)
	mask_label.add_theme_font_size_override("font_size", 14)
	mask_label.add_theme_color_override("font_color", Color(0.78, 0.86, 1.0, 0.9))
	mask_row.add_child(mask_label)
	_slider_mask = HSlider.new()
	_slider_mask.min_value = 0.0
	_slider_mask.max_value = 0.9
	_slider_mask.step = 0.02
	_slider_mask.value = _tree_mask_alpha
	_slider_mask.custom_minimum_size = Vector2(0, 40)
	_slider_mask.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider_mask.tooltip_text = "时间之树遮罩的透明度：越大盘面越暗，越小越能看清后面的棋盘"
	_slider_mask.value_changed.connect(func(v: float) -> void:
		_tree_mask_alpha = v
		if _view == VIEW_TREE:
			queue_redraw()
	)
	mask_row.add_child(_slider_mask)

	var delay_anchor := Control.new()
	delay_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_ui.add_child(delay_anchor)
	delay_anchor.anchor_left = 1.0
	delay_anchor.anchor_right = 1.0
	delay_anchor.anchor_top = 0.0
	delay_anchor.anchor_bottom = 0.0
	delay_anchor.offset_left = -150.0
	delay_anchor.offset_right = -26.0
	delay_anchor.offset_top = 14.0 + 64.0 + 12.0 + 48.0
	delay_anchor.offset_bottom = 14.0 + 64.0 + 12.0 + 48.0 + 40.0
	_btn_delay = _make_button("延迟：开", false, 124, 40)
	_btn_delay.tooltip_text = "开关循环旧我的跟步延迟：关掉后副本立即跟上，通关演示更快"
	_btn_delay.pressed.connect(_on_toggle_ghost_delay)
	delay_anchor.add_child(_btn_delay)
	_btn_delay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _make_stat_pill(title: String) -> Array:
	var pill := PanelContainer.new()
	pill.custom_minimum_size = Vector2(154, 46)
	pill.add_theme_stylebox_override("panel", _panel_style(Color("#1a2438"), 1.0, 14, Color("#2c3c5a"), 1, 16, 4))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	pill.add_child(hb)
	var t := _make_label(title, 15, C_TEXT_DIM)
	hb.add_child(t)
	var v := _make_label("0", 22, C_TEXT, true)
	v.custom_minimum_size = Vector2(66, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hb.add_child(v)
	return [pill, v, t]


func _refresh_hud() -> void:
	if _custom_mode:
		_level_label.text = "自定义 · %s" % _current_name
	else:
		_level_label.text = "第 %d 关 · %s" % [_level_index + 1, _current_name]
	var in_game: bool = _view == VIEW_NORMAL
	_btn_levels.disabled = not in_game
	_btn_restart.disabled = not in_game
	_undo_btn.disabled = (not in_game) or (not _can_undo())
	if _view == VIEW_TIME or _view == VIEW_TREE:
		# 步数胶囊在时间模式 / 时间之树复用为「回溯 x/y」的光标位置指示（这是回溯功能提示，不是计步数）
		_moves_pill.visible = true
		_moves_title.text = "回溯"
		_moves_value.text = "%d/%d" % [_scrub_idx + 1, maxi(_time_path.size(), 1)]
		_pushes_title.text = "循环"
		_pushes_value.text = str(_remnants.size())
	else:
		# 正常游戏不展示步数（按需求去掉计步数，不给玩家看）；内部仍更新数值以保持状态一致
		_moves_pill.visible = false
		_moves_title.text = "步数"
		_moves_value.text = str(_sok.moves)
		_pushes_title.text = "推箱"
		_pushes_value.text = str(_sok.pushes)


## 循环旧我的环长说明，例如“1 号 6 步、2 号 4 步一循环”。
func _loop_desc() -> String:
	var parts: Array[String] = []
	for g in _remnants:
		parts.append("%d 号 %d 步" % [int(g["num"]), int(g["len"])])
	return "、".join(parts) + "一循环"


# =====================================================================
#  界面：浮层（胜利 / 选关 / 第 4 关回溯教学）
# =====================================================================

func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_overlay_ui = Control.new()
	_overlay_ui.theme = _theme
	_overlay_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_overlay_ui)
	_overlay_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_dim = ColorRect.new()
	_dim.color = Color(0.02, 0.035, 0.075, 0.68)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.visible = false
	_dim.gui_input.connect(_on_dim_gui_input)
	_overlay_ui.add_child(_dim)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_ui.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# ---------- 胜利面板 ----------
	_win_panel = PanelContainer.new()
	_win_panel.custom_minimum_size = Vector2(500, 0)
	_win_panel.add_theme_stylebox_override("panel", _panel_style(Color("#172238"), 1.0, 26, Color("#3b4f78"), 2, 40, 30, 26, Color(0, 0, 0, 0.5)))
	_win_panel.visible = false
	center.add_child(_win_panel)

	var wv := VBoxContainer.new()
	wv.add_theme_constant_override("separation", 8)
	_win_panel.add_child(wv)
	_win_title = _make_label("关卡完成！", 40, Color("#ffd166"), true)
	_win_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(_win_title)
	_win_sub = _make_label("", 18, Color("#9fb0cf"))
	_win_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(_win_sub)
	var spacer1 := Control.new()
	spacer1.custom_minimum_size = Vector2(0, 4)
	wv.add_child(spacer1)
	_win_stats = _make_label("", 25, C_TEXT, true)
	_win_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(_win_stats)
	_win_best = _make_label("", 16, Color("#8fa3c6"))
	_win_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(_win_best)
	var spacer2 := Control.new()
	spacer2.custom_minimum_size = Vector2(0, 10)
	wv.add_child(spacer2)
	var wb := HBoxContainer.new()
	wb.alignment = BoxContainer.ALIGNMENT_CENTER
	wb.add_theme_constant_override("separation", 14)
	wv.add_child(wb)
	var btn_retry := _make_button("重玩", false, 132, 48)
	btn_retry.pressed.connect(_on_restart)
	wb.add_child(btn_retry)
	_btn_win_next = _make_button("下一关 →", true, 150, 48)
	_btn_win_next.pressed.connect(_on_win_primary)
	wb.add_child(_btn_win_next)

	# ---------- 选关面板 ----------
	_select_panel = PanelContainer.new()
	_select_panel.add_theme_stylebox_override("panel", _panel_style(Color("#172238"), 1.0, 26, Color("#3b4f78"), 2, 34, 26, 26, Color(0, 0, 0, 0.5)))
	_select_panel.visible = false
	center.add_child(_select_panel)

	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 16)
	_select_panel.add_child(sv)
	var st := _make_label("选择关卡", 28, C_TEXT, true)
	sv.add_child(st)
	_level_grid = GridContainer.new()
	_level_grid.columns = 5
	_level_grid.add_theme_constant_override("h_separation", 12)
	_level_grid.add_theme_constant_override("v_separation", 12)
	sv.add_child(_level_grid)
	var custom_head := _make_label("自定义关卡", 18, Color("#9fb0cf"), true)
	sv.add_child(custom_head)
	_custom_empty_label = _make_label("还没有自定义关卡：点下方「关卡编辑器」设计一个并保存，就会出现在这里", 14, Color("#7f90b0"))
	sv.add_child(_custom_empty_label)
	_custom_scroll = ScrollContainer.new()
	_custom_scroll.custom_minimum_size = Vector2(610, 0)
	_custom_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_custom_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sv.add_child(_custom_scroll)
	_custom_grid = GridContainer.new()
	_custom_grid.columns = 3
	_custom_grid.add_theme_constant_override("h_separation", 12)
	_custom_grid.add_theme_constant_override("v_separation", 10)
	_custom_scroll.add_child(_custom_grid)
	var closer := HBoxContainer.new()
	closer.alignment = BoxContainer.ALIGNMENT_END
	closer.add_theme_constant_override("separation", 10)
	sv.add_child(closer)
	var btn_editor_select := _make_button("关卡编辑器", false)
	btn_editor_select.tooltip_text = "把当前关卡当草稿改，或从零设计新关卡"
	btn_editor_select.pressed.connect(_on_editor_from_select)
	closer.add_child(btn_editor_select)
	var closer_spacer := Control.new()
	closer_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	closer.add_child(closer_spacer)
	var btn_close := _make_button("关闭", false)
	btn_close.pressed.connect(_close_overlay)
	closer.add_child(btn_close)

	# ---------- 教学悬浮窗（第 4 关：时间回溯 / 第 5 关：因果效应） ----------
	_tutorial_panel = PanelContainer.new()
	_tutorial_panel.custom_minimum_size = Vector2(640, 0)
	_tutorial_panel.add_theme_stylebox_override("panel", _panel_style(Color("#132436"), 1.0, 26, Color("#3f8fa8"), 2, 40, 30, 24, Color(0, 0, 0, 0.5)))
	_tutorial_panel.visible = false
	center.add_child(_tutorial_panel)

	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 12)
	_tutorial_panel.add_child(tv)
	_tutorial_title = _make_label("时间回溯", 36, Color("#8fe0bd"), true)
	_tutorial_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(_tutorial_title)
	_tutorial_sub = _make_label("走错了？时间可以倒回去重来", 17, Color("#9fb0cf"))
	_tutorial_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(_tutorial_sub)

	var key_row := HBoxContainer.new()
	key_row.alignment = BoxContainer.ALIGNMENT_CENTER
	key_row.add_theme_constant_override("separation", 12)
	tv.add_child(key_row)
	var key_cap := PanelContainer.new()
	key_cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	key_cap.add_theme_stylebox_override("panel", _panel_style(Color("#22344f"), 1.0, 10, Color("#7fc7e6"), 2, 16, 4))
	key_row.add_child(key_cap)
	_tutorial_key_cap = _make_label("Tab / C", 24, Color("#c9f1ff"), true)
	key_cap.add_child(_tutorial_key_cap)
	_tutorial_key_text = _make_label("回溯时间", 22, C_TEXT, true)
	key_row.add_child(_tutorial_key_text)

	_tutorial_body = _make_label(TUTORIAL_BACKTRACK_BODY, 16, Color("#c7d3ea"))
	_tutorial_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_body.custom_minimum_size = Vector2(556, 0)
	_tutorial_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tv.add_child(_tutorial_body)

	var tb := HBoxContainer.new()
	tb.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_child(tb)
	var btn_tutorial_ok := _make_button("知道了", true, 170, 48)
	btn_tutorial_ok.pressed.connect(_close_overlay)
	tb.add_child(btn_tutorial_ok)


## 教学悬浮窗：第 4 关讲时间回溯（Tab 回溯时间），第 5 关讲因果效应（记录连锁推动）。
## Enter / 空格 / Esc / Tab / 点击按钮或空白处关闭。
func _open_tutorial(level_index: int) -> void:
	if level_index == TUTORIAL_CAUSAL_LEVEL:
		_tutorial_title.text = "因果效应"
		_tutorial_sub.text = "历史不可违逆：走过的路必须执行"
		_tutorial_key_cap.text = "旧我"
		_tutorial_key_text.text = "连锁推动"
		_tutorial_body.text = TUTORIAL_CAUSAL_BODY
	else:
		_tutorial_title.text = "时间回溯"
		_tutorial_sub.text = "关卡不可能完成？"
		_tutorial_key_cap.text = "Tab / C"
		_tutorial_key_text.text = "Q 过去 · E 未来 · 滚轮"
		_tutorial_body.text = TUTORIAL_BACKTRACK_BODY
	_overlay_mode = "tutorial"
	_dim.visible = true
	_win_panel.visible = false
	_select_panel.visible = false
	_tutorial_panel.visible = true
	call_deferred("_pop_in", _tutorial_panel)


func _open_level_select() -> void:
	if _overlay_mode != "" or _view != VIEW_NORMAL:
		return
	_rebuild_level_buttons()
	_overlay_mode = "select"
	_dim.visible = true
	_win_panel.visible = false
	_select_panel.visible = true
	call_deferred("_pop_in", _select_panel)


func _rebuild_level_buttons() -> void:
	for child in _level_grid.get_children():
		_level_grid.remove_child(child)
		child.queue_free()
	for i in Levels.LIST.size():
		var b := Button.new()
		b.text = "%d  %s" % [i + 1, Levels.LIST[i]["name"]]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(122, 52)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_override("font", _ui_font)
		b.add_theme_font_size_override("font_size", 16)
		_style_level_button(b, _cleared[i], (not _custom_mode) and i == _level_index)
		b.pressed.connect(_on_level_selected.bind(i))
		_level_grid.add_child(b)
	# 自定义关卡（编辑器保存的关卡）
	for child in _custom_grid.get_children():
		_custom_grid.remove_child(child)
		child.queue_free()
	_custom_levels = CustomLevelsScript.load_all(_custom_levels_path)
	_custom_empty_label.visible = _custom_levels.is_empty()
	_custom_scroll.visible = not _custom_levels.is_empty()
	if _custom_levels.is_empty():
		return
	for i in _custom_levels.size():
		var nm := String(_custom_levels[i]["name"])
		var cb := Button.new()
		cb.text = "%d  %s" % [i + 1, nm]
		cb.focus_mode = Control.FOCUS_NONE
		cb.clip_text = true
		cb.custom_minimum_size = Vector2(192, 46)
		cb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		cb.add_theme_font_override("font", _ui_font)
		cb.add_theme_font_size_override("font_size", 15)
		_style_level_button(cb, false, _custom_mode and nm == _current_name)
		cb.pressed.connect(_on_custom_level_selected.bind(i))
		_custom_grid.add_child(cb)
	var shown_rows: int = mini(int(ceil(float(_custom_levels.size()) / 3.0)), 3)
	_custom_scroll.custom_minimum_size = Vector2(610, float(shown_rows) * 56.0)


func _style_level_button(b: Button, cleared: bool, current: bool) -> void:
	var bg := Color("#1c2740")
	var bg_hover := Color("#283755")
	var bg_press := Color("#151e30")
	var border := Color("#31415f")
	var text_col := Color("#dfe7f7")
	if cleared:
		bg = Color("#1b3a35")
		bg_hover = Color("#255049")
		bg_press = Color("#152c28")
		border = Color("#2f6d5c")
		text_col = Color("#9be7c8")
	if current:
		border = C_ACCENT
	var bw := 2 if current else 1
	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg if state == "normal" else (bg_hover if state == "hover" else bg_press)
		sb.set_corner_radius_all(14)
		sb.set_border_width_all(bw)
		sb.border_color = border
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		b.add_theme_stylebox_override(state, sb)
	var empty := StyleBoxEmpty.new()
	b.add_theme_stylebox_override("focus", empty)
	b.add_theme_color_override("font_color", text_col)
	b.add_theme_color_override("font_hover_color", text_col)
	b.add_theme_color_override("font_pressed_color", text_col)


func _show_win_overlay() -> void:
	_overlay_mode = "win"
	if _custom_mode:
		_win_title.text = "关卡完成！"
		_win_sub.text = "自定义关卡 · %s" % _current_name
		_win_best.text = "自定义关卡不计入内置进度"
		_btn_win_next.text = "回到第一关"
	else:
		var is_last: bool = _level_index >= Levels.LIST.size() - 1
		_win_title.text = "全部通关！" if is_last else "关卡完成！"
		if is_last:
			_win_sub.text = "%d 关全部完成，厉害！" % Levels.LIST.size()
		else:
			_win_sub.text = "第 %d 关 · %s" % [_level_index + 1, _current_name]
		_win_best.text = ""
		_btn_win_next.text = "回到第一关" if is_last else "下一关 →"
	_win_stats.text = "推箱 %d" % _sok.pushes
	_dim.visible = true
	_select_panel.visible = false
	_win_panel.visible = true
	call_deferred("_pop_in", _win_panel)


func _close_overlay() -> void:
	_overlay_mode = ""
	_dim.visible = false
	_win_panel.visible = false
	_select_panel.visible = false
	_tutorial_panel.visible = false


func _on_dim_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _overlay_mode != "":
			_close_overlay()


func _pop_in(panel: Control) -> void:
	if not panel.visible:
		return
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2(0.92, 0.92)
	panel.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", 1.0, 0.14)


func _panel_style(bg: Color, alpha: float, radius: int, border_color: Color, border_w: int, pad_h: int, pad_v: int, shadow_size: int = 0, shadow_color: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var c := bg
	c.a *= alpha
	sb.bg_color = c
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border_w)
	sb.border_color = border_color
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	if shadow_size > 0:
		sb.shadow_size = shadow_size
		sb.shadow_color = shadow_color
	return sb


func _make_label(text: String, size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", _bold_font)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_button(text: String, primary: bool, min_w: float = 92.0, min_h: float = 44.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.add_theme_font_override("font", _bold_font)
	b.add_theme_font_size_override("font_size", 18)

	var bg := Color("#233049")
	var bg_hover := Color("#2e3f60")
	var bg_press := Color("#1b2740")
	var border := Color("#3a4d72")
	var text_col := Color("#e8eefc")
	if primary:
		bg = C_ACCENT
		bg_hover = Color("#ffcd6c")
		bg_press = Color("#dfa532")
		border = Color("#ffe2a6")
		text_col = Color("#221806")

	for state in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg if state == "normal" else (bg_hover if state == "hover" else bg_press)
		sb.set_corner_radius_all(14)
		sb.set_border_width_all(1)
		sb.border_color = border
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		b.add_theme_stylebox_override(state, sb)
	var sb_dis := StyleBoxFlat.new()
	sb_dis.bg_color = Color(0.13, 0.17, 0.25, 0.55)
	sb_dis.set_corner_radius_all(14)
	sb_dis.set_border_width_all(1)
	sb_dis.border_color = Color(0.2, 0.26, 0.37, 0.6)
	sb_dis.content_margin_left = 14
	sb_dis.content_margin_right = 14
	b.add_theme_stylebox_override("disabled", sb_dis)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	b.add_theme_color_override("font_color", text_col)
	b.add_theme_color_override("font_hover_color", text_col)
	b.add_theme_color_override("font_pressed_color", text_col)
	b.add_theme_color_override("font_focus_color", text_col)
	b.add_theme_color_override("font_disabled_color", Color("#5f6e8a"))
	return b


# =====================================================================
#  礼花
# =====================================================================

func _spawn_confetti() -> void:
	_confetti.clear()
	var vs: Vector2 = get_viewport_rect().size
	var colors: Array[Color] = [
		Color("#ffc757"), Color("#5c9dff"), Color("#57d6a0"),
		Color("#ff7a9c"), Color("#f2f6ff"), Color("#b78bff"),
	]
	_confetti_rng.seed = 20261227 + _level_index * 131
	for i in 110:
		_confetti.append({
			"pos": Vector2(_confetti_rng.randf_range(0.0, vs.x), _confetti_rng.randf_range(-vs.y * 0.6, -12.0)),
			"vel": Vector2(_confetti_rng.randf_range(-40.0, 40.0), _confetti_rng.randf_range(170.0, 360.0)),
			"rot": _confetti_rng.randf_range(0.0, TAU),
			"spin": _confetti_rng.randf_range(-6.0, 6.0),
			"size": _confetti_rng.randf_range(7.0, 14.0),
			"color": colors[_confetti_rng.randi() % colors.size()],
			"phase": _confetti_rng.randf_range(0.0, TAU),
		})
	_confetti_active = true


func _update_confetti(delta: float) -> void:
	var vs: Vector2 = get_viewport_rect().size
	for p in _confetti:
		var v: Vector2 = p["vel"]
		var pos: Vector2 = p["pos"]
		v.y += 240.0 * delta
		pos.x += (v.x + sin(_time * 2.5 + float(p["phase"])) * 26.0) * delta
		pos.y += v.y * delta
		if pos.y > vs.y + 30.0:
			pos = Vector2(_confetti_rng.randf_range(0.0, vs.x), -20.0)
			v = Vector2(_confetti_rng.randf_range(-40.0, 40.0), _confetti_rng.randf_range(170.0, 360.0))
		p["pos"] = pos
		p["vel"] = v
		p["rot"] = float(p["rot"]) + float(p["spin"]) * delta


# =====================================================================
#  绘制
# =====================================================================

func _process(delta: float) -> void:
	_time += delta
	# 回放时间线：玩家 → 停顿 → 副本；播到总时长就算这一步的动作全部演完
	if _anim_active and not _turn.is_empty():
		var c: float = float(_turn["clock"]) + delta
		var total: float = float(_turn["total"])
		if c >= total:
			_turn["clock"] = total
			_on_anim_finished()
		else:
			_turn["clock"] = c
	if _confetti_active:
		_update_confetti(delta)
	# 箱子爆炸特效（t < 0 表示回放还没走到爆炸那一刻，先倒数等待）
	var i: int = _blasts.size() - 1
	while i >= 0:
		var bt: float = float(_blasts[i]["t"])
		if bt < 0.0:
			_blasts[i]["t"] = minf(0.0, bt + delta)
		else:
			bt += delta / 0.55
			_blasts[i]["t"] = bt
			if bt >= 1.0:
				_blasts.remove_at(i)
		i -= 1
	if _toast_t > 0.0:
		_toast_t = maxf(0.0, _toast_t - delta)
	queue_redraw()


func _sb(bg: Color, radius: int, border_w: int = 0, border_col: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var key := "%s|%d|%d|%s" % [bg.to_html(true), radius, border_w, border_col.to_html(true)]
	if _sb_cache.has(key):
		return _sb_cache[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.corner_detail = 8
	sb.anti_aliasing = true
	if border_w > 0:
		sb.set_border_width_all(border_w)
		sb.border_color = border_col
	_sb_cache[key] = sb
	return sb


func _ease(t: float) -> float:
	return 1.0 - pow(1.0 - t, 3.0)


func _grid_to_px(cell: Vector2) -> Vector2:
	return _origin + (cell + Vector2(0.5, 0.5)) * _ts


## 墙瓦片（bitmask/autotile 思路）：一格墙画深蓝方块，然后按 8 邻域判断，
## 在挨着空地的边上叠浅蓝阴影条；并处理“外凸拐角”——当某一角的两条相邻边都是墙、
## 但该角的对角是空地时，补一块阴影，让横、竖阴影边在拐角处连续，不留空隙。
func _draw_wall_tile(rect: Rect2, cell: Vector2i) -> void:
	var edge_w: float = maxf(1.5, _ts * 0.12)
	var up := not _sok.is_wall(cell + Vector2i(0, -1))
	var down := not _sok.is_wall(cell + Vector2i(0, 1))
	var left := not _sok.is_wall(cell + Vector2i(-1, 0))
	var right := not _sok.is_wall(cell + Vector2i(1, 0))
	var up_left := not _sok.is_wall(cell + Vector2i(-1, -1))
	var up_right := not _sok.is_wall(cell + Vector2i(1, -1))
	var down_left := not _sok.is_wall(cell + Vector2i(-1, 1))
	var down_right := not _sok.is_wall(cell + Vector2i(1, 1))
	# 四条边：挨着空地就画一条浅蓝阴影
	if up:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, edge_w)), C_WALL_SHADOW)
	if down:
		draw_rect(Rect2(rect.position + Vector2(0.0, rect.size.y - edge_w), Vector2(rect.size.x, edge_w)), C_WALL_SHADOW)
	if left:
		draw_rect(Rect2(rect.position, Vector2(edge_w, rect.size.y)), C_WALL_SHADOW)
	if right:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - edge_w, 0.0), Vector2(edge_w, rect.size.y)), C_WALL_SHADOW)
	# 外凸拐角：两条相邻边都是墙、但该角对角是空地 → 补一块阴影连起来
	if not up and not left and up_left:
		draw_rect(Rect2(rect.position, Vector2(edge_w, edge_w)), C_WALL_SHADOW)
	if not up and not right and up_right:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - edge_w, 0.0), Vector2(edge_w, edge_w)), C_WALL_SHADOW)
	if not down and not left and down_left:
		draw_rect(Rect2(rect.position + Vector2(0.0, rect.size.y - edge_w), Vector2(edge_w, edge_w)), C_WALL_SHADOW)
	if not down and not right and down_right:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x - edge_w, rect.size.y - edge_w), Vector2(edge_w, edge_w)), C_WALL_SHADOW)


func _draw() -> void:
	var vs: Vector2 = get_viewport_rect().size
	_draw_background(vs)
	if _sok == null:
		return
	_draw_board()
	if _view == VIEW_TREE:
		_draw_tree_view(vs)
		_draw_tree_banner(vs)
		_draw_toast()
		return
	if _view == VIEW_TIME:
		_draw_time_banner()
	if _confetti_active:
		_draw_confetti()
	_draw_toast()


## 时间回溯顶部横幅：显示光标位置与操作提示；预览过去时高亮。
## 若这一步有箱子正好在玩家脚下（确认回溯后你会站在箱子上），横幅给出绿色说明。
func _draw_time_banner() -> void:
	var vs: Vector2 = get_viewport_rect().size
	var steps: int = maxi(_time_path.size() - 1, 0)
	var pre: bool = _preview_active()
	var on_box: bool = _preview_stands_on_box()
	var txt: String
	if on_box:
		txt = "回溯预览 · 第 %d 步 / 共 %d 步 · 有箱子在你脚下：确认回溯后你会站在箱子上（再走一步就下来）　　Q / ↑滚轮 更早　E / ↓滚轮 往后　Enter / 空格 确认回溯　Esc 取消" % [_scrub_idx, steps]
	elif pre:
		txt = "回溯预览 · 第 %d 步 / 共 %d 步（世界回到这一步，你留在原地）　　Q / ↑滚轮 更早　E / ↓滚轮 往后　Enter / 空格 确认回溯　Esc 取消" % [_scrub_idx, steps]
	else:
		txt = "时间模式 · 现在（第 %d 步 / 共 %d 步）　按 Q 或上下滚轮回到更早的某一步，再按 Enter / 空格 确认回溯" % [steps, steps]
	var fsz: int = 15
	var tw: Vector2 = _bold_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
	var w: float = minf(tw.x + 44.0, vs.x - 32.0)
	var rect := Rect2(roundf((vs.x - w) * 0.5), TOP_H - 16.0, w, 34.0)
	var border: Color = Color(0.52, 0.90, 0.68, 0.85) if on_box else (Color(0.55, 0.88, 1.0, 0.80) if pre else Color(0.42, 0.82, 1.0, 0.45))
	var bg: Color = Color(0.05, 0.14, 0.10, 0.95) if on_box else (Color(0.05, 0.10, 0.18, 0.94) if pre else Color(0.05, 0.09, 0.16, 0.88))
	draw_style_box(_sb(bg, 17, 1, border), rect)
	var col: Color = Color(0.86, 1.0, 0.92, 0.98) if on_box else (Color(0.88, 0.96, 1.0, 0.98) if pre else Color(0.72, 0.83, 0.96, 0.92))
	draw_string(_bold_font, Vector2(rect.position.x + 22.0, rect.position.y + 23.0), txt, HORIZONTAL_ALIGNMENT_LEFT, w - 44.0, fsz, col)


## 时间之树视图绘制：历史树横向铺开，根在最左、新节点向右生长。
## 当前时间线（根 → 现在）用亮色，被放弃的旧分支用暗色；当前节点金色描边、光标节点闪烁绿环。
func _draw_tree_view(vs: Vector2) -> void:
	if _tree_pos.is_empty():
		return
	# 半透明遮罩：时间之树像蒙在盘面上的一层薄纱，棋盘隐约可见（透明度右上角滑块可调）
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.03, 0.07, 0.14, _tree_mask_alpha))
	var path_set := {}
	for nid in _time_path:
		path_set[int(nid)] = true
	var node_r: float = TREE_NODE_R * clampf(_tree_zoom, 0.55, 1.4)
	var cull := Rect2(Vector2(-80.0, -80.0), vs + Vector2(160.0, 160.0))
	var line_on := Color(0.62, 0.84, 1.0, 0.85)
	var line_off := Color(0.29, 0.36, 0.52, 0.5)
	var line_w: float = maxf(1.5, 3.0 * _tree_zoom)
	# —— 时间指示条：贯穿上下的竖线，横坐标 = 回溯光标所在的时间（深度）——
	# 竖直方向永远铺满整屏（拖动/缩放都不影响），只有 x 随光标在时间轴上的位置变化。
	var cur_id: int = _time_path[clampi(_scrub_idx, 0, _time_path.size() - 1)]
	var cur_depth: int = int(_history.nodes[cur_id]["depth"])
	var bar_x: float = (float(cur_depth) * TREE_X_GAP - _tree_cam.x) * _tree_zoom + vs.x * 0.5
	draw_line(Vector2(bar_x, 0.0), Vector2(bar_x, vs.y), Color(0.55, 0.95, 0.70, 0.08), 7.0, true)
	draw_line(Vector2(bar_x, 0.0), Vector2(bar_x, vs.y), Color(0.55, 0.95, 0.70, 0.32), 2.0, true)
	# 条顶的时间标签：光标在“现在”时显示「现在」，否则显示第几步
	var bar_lbl: String = "现在" if int(cur_id) == _history.current else "第 %d 步" % cur_depth
	var bl_sz: Vector2 = _bold_font.get_string_size(bar_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	var bl_x: float = clampf(bar_x, bl_sz.x * 0.5 + 14.0, vs.x - bl_sz.x * 0.5 - 14.0)
	var bl_rect := Rect2(bl_x - bl_sz.x * 0.5 - 9.0, 72.0, bl_sz.x + 18.0, 22.0)
	draw_style_box(_sb(Color(0.04, 0.10, 0.09, 0.88), 11, 1, Color(0.55, 0.95, 0.70, 0.5)), bl_rect)
	draw_string(_bold_font, Vector2(bl_x - bl_sz.x * 0.5, 72.0 + 16.0), bar_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.72, 0.98, 0.82))
	# —— 先画边（父 → 子；按布局父指针，被摘下的旧分支也连回它的分叉点）——
	for id in _tree_pos:
		var pid: int = int(_tree_parent.get(id, -1))
		if pid < 0 or not _tree_pos.has(pid):
			continue
		var a := _tree_to_screen(_tree_pos[pid], vs)
		var b := _tree_to_screen(_tree_pos[id], vs)
		if not (cull.has_point(a) or cull.has_point(b)):
			continue
		var on_line: bool = path_set.has(int(id)) and path_set.has(pid)
		if not (_history.nodes[pid]["children"] as Array).has(int(id)):
			# 被回溯摘除的旧时间线：虚线连回分叉点——像从树上分出的一根旧枝
			draw_dashed_line(a, b, line_off, line_w, maxf(5.0, 7.0 * _tree_zoom))
		else:
			draw_line(a, b, line_on if on_line else line_off, line_w, true)
	# —— 再画节点 ——
	var col_on := Color(0.87, 0.94, 1.0)
	var col_off := Color(0.36, 0.44, 0.62)
	var col_jump := Color(0.45, 0.86, 0.85)
	var col_root := Color(1.0, 0.92, 0.72)
	for id in _tree_pos:
		var sp := _tree_to_screen(_tree_pos[id], vs)
		if not cull.has_point(sp):
			continue
		var node: Dictionary = _history.nodes[id]
		var on_line: bool = path_set.has(int(id))
		var base: Color = col_on if on_line else col_off
		match String(node["kind"]):
			"jump":
				base = col_jump if on_line else Color(col_jump.r * 0.55, col_jump.g * 0.55, col_jump.b * 0.55)
			"root":
				base = col_root if on_line else Color(col_root.r * 0.5, col_root.g * 0.5, col_root.b * 0.5)
		if String(node["kind"]) == "jump":
			# 跳转（回溯分叉）节点画成菱形
			var r: float = node_r * 1.25
			var dia := PackedVector2Array([
				sp + Vector2(0.0, -r), sp + Vector2(r, 0.0),
				sp + Vector2(0.0, r), sp + Vector2(-r, 0.0),
			])
			draw_colored_polygon(dia, base)
			if int(id) == _history.current or int(id) == _time_path[clampi(_scrub_idx, 0, _time_path.size() - 1)]:
				draw_polyline(dia + PackedVector2Array([dia[0]]), Color(0.95, 1.0, 0.98, 0.9), maxf(1.5, 2.0 * _tree_zoom), true)
		else:
			# root / move 节点画方块（root 略大）
			var s: float = node_r * (2.2 if String(node["kind"]) == "root" else 2.0)
			var rect := Rect2(sp - Vector2(s, s) * 0.5, Vector2(s, s))
			draw_rect(rect, base)
			if int(id) == _history.current:
				# 当前节点：金色描边 + 呼吸光晕
				var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
				draw_rect(rect.grow(node_r * 1.1 + 2.0 * pulse), Color(0.96, 0.75, 0.28, 0.14 + 0.10 * pulse), true)
				draw_rect(rect.grow(2.5), Color(0.98, 0.80, 0.34, 0.95), false, maxf(1.5, 2.4 * _tree_zoom))
		# 光标节点：闪烁绿环
		if int(id) == _time_path[clampi(_scrub_idx, 0, _time_path.size() - 1)]:
			var ring: float = node_r + 5.0 + 2.0 * sin(_time * 4.5)
			draw_arc(sp, ring, 0.0, TAU, 32, Color(0.55, 0.95, 0.70, 0.9), maxf(1.5, 2.2 * _tree_zoom), true)
		# 悬停：白色描边 + 信息
		if int(id) == _tree_hover_id:
			draw_rect(Rect2(sp - Vector2(node_r + 4.0, node_r + 4.0), Vector2((node_r + 4.0) * 2.0, (node_r + 4.0) * 2.0)), Color(1, 1, 1, 0.85), false, 1.5)
			var kind_txt: String = "现在" if int(id) == _history.current else ("旧分支" if not on_line else "过去")
			var info: String = "第 %d 步 · 推 %d · %s" % [int(node["depth"]), int(node["pushes"]), kind_txt]
			var isz: Vector2 = _bold_font.get_string_size(info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
			var ipos: Vector2 = sp + Vector2(node_r + 10.0, -node_r - 6.0)
			if ipos.x + isz.x > vs.x - 12.0:
				ipos.x = sp.x - node_r - 10.0 - isz.x
			draw_style_box(_sb(Color(0.03, 0.07, 0.13, 0.92), 8, 1, Color(0.4, 0.55, 0.8, 0.5)), Rect2(ipos - Vector2(8, 4), isz + Vector2(16, 12)))
			draw_string(_bold_font, Vector2(ipos.x, ipos.y + 12.0), info, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.95, 1.0))
	# —— 子树的时间指示：每条被放弃的旧分支上，与光标同一时间的节点正下方画一个正三角指向它 ——
	var tri_col := Color(0.55, 0.95, 0.70, 0.8)
	for tid in _tree_subtree_time_nodes():
		var tsp := _tree_to_screen(_tree_pos[tid], vs)
		var r: float = node_r * 0.85
		var gap: float = 5.0 + 3.0 * _tree_zoom
		var apex := Vector2(tsp.x, tsp.y + node_r + gap)
		var h: float = r * 1.732
		var tri := PackedVector2Array([
			apex, apex + Vector2(-r, h), apex + Vector2(r, h),
		])
		draw_colored_polygon(tri, tri_col)


## 收集每条被放弃的旧分支上与回溯光标同一时间（同深度）的节点 id —— 供正三角指示器标注"循环走到哪一部分"。
## 旧分支都是线性链：从链头（depth 最小）往后走 (光标深度 - 链头深度) 步即对应节点；
## 光标时间早于链头时该分支还没开始，跳过；光标时间超出链尾（在分支终点的右面）时，
## 三角形停在分支最后一个节点上，表示这条旧时间线已经走完。
func _tree_subtree_time_nodes() -> Array[int]:
	var out: Array[int] = []
	if _time_path.is_empty() or _tree_pos.is_empty():
		return out
	var cur_id: int = _time_path[clampi(_scrub_idx, 0, _time_path.size() - 1)]
	var cur_depth: int = int(_history.nodes[cur_id]["depth"])
	for id in _tree_pos:
		var pid: int = int(_history.nodes[id]["parent"])
		if pid < 0 or (_history.nodes[pid]["children"] as Array).has(int(id)):
			continue
		var nid: int = int(id)
		var steps: int = cur_depth - int(_history.nodes[nid]["depth"])
		if steps < 0:
			continue
		for i in steps:
			var kids_arr: Array = _history.nodes[nid]["children"]
			if (kids_arr as Array).is_empty():
				# 分支已经走完了：光标时间还在它的终点右面时，三角形停在分支最后一个节点上
				break
			nid = int(kids_arr[0])
		out.append(nid)
	return out


## 时间之树顶部横幅。
func _draw_tree_banner(vs: Vector2) -> void:
	var steps: int = maxi(_time_path.size() - 1, 0)
	var cursor_depth: int = int(_history.nodes[_time_path[clampi(_scrub_idx, 0, _time_path.size() - 1)]]["depth"])
	var txt: String = "时间之树 · %d 个节点，光标在第 %d / %d 步　　拖动 平移 · 滚轮 缩放 · 点击节点 选光标　　Q / ← 过去 · E / → 未来　Enter / 空格 确认回溯　X / Esc 返回" % [_tree_pos.size(), cursor_depth, steps]
	var fsz: int = 15
	var tw: Vector2 = _bold_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
	var w: float = minf(tw.x + 44.0, vs.x - 32.0)
	# 底部横幅（顶部会被 HUD 面板盖住，Canvas 绘制在 Control 之下）
	var rect := Rect2(roundf((vs.x - w) * 0.5), vs.y - 12.0 - 34.0, w, 34.0)
	draw_style_box(_sb(Color(0.05, 0.10, 0.16, 0.90), 17, 1, Color(0.45, 0.70, 0.65, 0.55)), rect)
	draw_string(_bold_font, Vector2(rect.position.x + 22.0, rect.position.y + 23.0), txt, HORIZONTAL_ALIGNMENT_LEFT, w - 44.0, fsz, Color(0.80, 0.93, 0.90, 0.95))


func _draw_background(vs: Vector2) -> void:
	var pts := PackedVector2Array([
		Vector2.ZERO, Vector2(vs.x, 0.0), vs, Vector2(0.0, vs.y),
	])
	var cols := PackedColorArray([
		Color("#111a2c"), Color("#17233b"), Color("#0c1220"), Color("#0e1626"),
	])
	draw_polygon(pts, cols)
	var m: float = minf(vs.x, vs.y)
	draw_circle(Vector2(vs.x * 0.08, vs.y * 0.20), m * 0.44, Color(0.23, 0.40, 0.85, 0.055))
	draw_circle(Vector2(vs.x * 0.93, vs.y * 0.90), m * 0.48, Color(0.95, 0.66, 0.25, 0.045))


func _draw_board() -> void:
	var gw: int = _sok.width
	var gh: int = _sok.height
	var grid_rect := Rect2(_origin, Vector2(gw, gh) * _ts)
	var pad: float = _ts * 0.40
	var panel := grid_rect.grow(pad)

	# 面板阴影 + 面板
	draw_style_box(_sb(Color(0.0, 0.0, 0.0, 0.32), 26), Rect2(panel.position + Vector2(0.0, 10.0), panel.size + Vector2(0.0, 6.0)))
	draw_style_box(_sb(Color("#121a2b"), 24, 2, Color("#2c3c59")), panel)
	# 时间模式：面板外圈亮起青色边框
	if _view == VIEW_TIME:
		var tp: float = 0.5 + 0.5 * sin(_time * 4.0)
		var glow := Color(0.42, 0.82, 1.0, 0.30 + 0.25 * tp)
		draw_style_box(_sb(Color(0.30, 0.75, 1.0, 0.05 + 0.04 * tp), 24, 5, glow), panel.grow(3.0))

	# 地板 / 目标点（严格直角网格：每个格子是纯色方块，格子间画细网格线）
	for r in gh:
		for c in gw:
			var cell := Vector2i(c, r)
			if _sok.is_wall(cell):
				continue
			var rect := Rect2(_origin + Vector2(c, r) * _ts, Vector2(_ts, _ts))
			var floor_col: Color = C_FLOOR_A if ((c + r) % 2 == 0) else C_FLOOR_B
			draw_rect(rect, floor_col)
			if _sok.is_goal(cell):
				var center := rect.get_center()
				var pulse: float = 0.5 + 0.5 * sin(_time * 2.6 + float(c + r) * 0.6)
				draw_circle(center, _ts * 0.26, Color(0.96, 0.73, 0.26, 0.09 + 0.07 * pulse))
				draw_arc(center, _ts * 0.17, 0.0, TAU, 36, Color(0.96, 0.73, 0.26, 0.72 + 0.28 * pulse), _ts * 0.065, true)
				draw_circle(center, _ts * 0.062, Color(1.0, 0.83, 0.45, 0.95))
			# 玩家终点：青色双环 + 菱形，和箱子终点的金色圆环区分开；必须玩家操控的角色亲自站上去
			if _sok.is_player_goal(cell):
				var pcenter := rect.get_center()
				var ppulse: float = 0.5 + 0.5 * sin(_time * 2.6 + float(c + r) * 0.6)
				draw_circle(pcenter, _ts * 0.31, Color(0.36, 0.80, 1.0, 0.10 + 0.08 * ppulse))
				draw_arc(pcenter, _ts * 0.22, 0.0, TAU, 36, Color(0.55, 0.86, 1.0, 0.78 + 0.22 * ppulse), _ts * 0.07, true)
				var dr: float = _ts * 0.095
				var dia := PackedVector2Array([
					pcenter + Vector2(0.0, -dr), pcenter + Vector2(dr, 0.0),
					pcenter + Vector2(0.0, dr), pcenter + Vector2(-dr, 0.0),
				])
				draw_colored_polygon(dia, Color(0.80, 0.95, 1.0, 0.95))

	# 网格线：严格直角，在地板上画细的网格分隔线（只画在非墙格子的边界上）
	var grid_col := Color(C_FLOOR_EDGE)
	var grid_lw := maxf(1.0, _ts * 0.02)
	for r in gh:
		for c in gw:
			var cell := Vector2i(c, r)
			if _sok.is_wall(cell):
				continue
			var x0: float = _origin.x + c * _ts
			var y0: float = _origin.y + r * _ts
			# 右边界（若右边也是地板/非墙才画内部分隔；外墙由面板边界自然隔开，这里仍统一画细线更整齐）
			var right := Vector2i(c + 1, r)
			if c + 1 < gw and not _sok.is_wall(right):
				draw_line(Vector2(x0 + _ts, y0), Vector2(x0 + _ts, y0 + _ts), grid_col, grid_lw)
			var below := Vector2i(c, r + 1)
			if r + 1 < gh and not _sok.is_wall(below):
				draw_line(Vector2(x0, y0 + _ts), Vector2(x0 + _ts, y0 + _ts), grid_col, grid_lw)

	# 墙：严格深蓝方块，用瓦片技术——挨着空地的边画浅蓝阴影
	for r in gh:
		for c in gw:
			var cell := Vector2i(c, r)
			if not _sok.is_wall(cell):
				continue
			var rect := Rect2(_origin + Vector2(c, r) * _ts, Vector2(_ts, _ts))
			draw_rect(rect, C_WALL_BASE)
			_draw_wall_tile(rect, cell)

	# 单向门：贴在格子边界上（不占格子），绿色发光边 + 指向唯一可通过方向的箭头
	for key in _sok.doors.keys():
		var ends: Array[Vector2i] = Sokoban.edge_cells(key)
		if ends.size() < 2:
			continue
		var pa: Vector2 = _origin + (Vector2(ends[0]) + Vector2(0.5, 0.5)) * _ts
		var pb: Vector2 = _origin + (Vector2(ends[1]) + Vector2(0.5, 0.5)) * _ts
		_draw_edge_door((pa + pb) * 0.5, _sok.doors[key])

	# 时间回溯：用历史节点的盘面做预览（不改动真实盘面）；玩家操控的角色始终留在原地，不跟着回溯
	var pre: bool = _preview_active()
	var anim_vis: bool = (not pre) and _anim_active and not _turn.is_empty()
	var view_boxes: Array = _sok.boxes
	var pre_player: Vector2i = _sok.player
	var player_cell: Vector2 = Vector2(_sok.player)
	var player_k: float = -1.0
	_draw_ghost_override = {}
	_draw_ghost_waiting = {}
	if pre:
		var nd: Dictionary = _preview_node()
		view_boxes = nd["boxes"]
		pre_player = nd["player"]
	elif anim_vis:
		# 回放中：箱子 / 玩家 / 副本都按时间线画在各自的当时位置（可能是两格之间的滑行位置）
		var vis: Dictionary = _turn_visual(float(_turn["clock"]))
		view_boxes = vis["boxes"]
		player_cell = vis["player"]
		player_k = float(vis["player_k"])
		_draw_ghost_override = vis["ghosts"]
		_draw_ghost_waiting = vis["waiting"]

	# 箱子
	for b in view_boxes:
		var cell := Vector2(b)
		_draw_box(_grid_to_px(cell), _sok.is_goal(Vector2i(cell.round())))

	# 箱子爆炸特效（只属于现在）
	if (not pre) and not _blasts.is_empty():
		_draw_blasts()

	# 循环旧我（衔尾蛇）：灰色、带编号 + 环状旧路。
	# 回溯预览时也要画出“已经诞生的自己”——只要光标那一步的 depth 到了某条轨迹的 born_depth，
	# 就说明那个“过去的自己”在当时已经存在，按它当时站的位置半透明地画出来。
	if pre:
		var pre_moves: int = int(_preview_node()["moves"])
		for g in _remnants:
			var bm: int = int(g.get("born_moves", 0))
			# 旧我诞生于 born_moves 那一刻就站在 cells[0]；紧接着的 jump 回溯节点不增加 moves、它不走步仍站 cells[0]，
			# 之后玩家每真正走一步 moves +1 且旧我跟一步。所以旧我在 moves M 时刻已经走了 max(0, M - born_moves) 步。
			# 用 moves 差而非 depth 差，避免把中间夹杂的多个 jump 误算成旧我步数（否则越早诞生的旧我落后越多）。
			if pre_moves >= bm:
				_draw_preview_remnant(g, pre_moves - bm)
	else:
		for g in _remnants:
			_draw_board_remnant(g)

	# 时间回溯预览：在光标那一步的位置画一个半透明的“那时的自己”（回溯完成时它就从这里出发成环）
	if pre and pre_player != _sok.player:
		_draw_preview_old_self(_grid_to_px(Vector2(pre_player)))

	# 玩家：始终画在自己实际站的位置上——按 Enter 回溯完成时也不会跟着回到过去
	# 若正好有一只箱子和玩家同格（回溯到“箱子压在脚下”的步），把玩家稍微抬高画在箱子上方，看得出是“站在箱子上”
	var player_on_box := false
	for vb in view_boxes:
		if Vector2(vb).distance_to(player_cell) < 0.08:
			player_on_box = true
			break
	var pcenter := _grid_to_px(player_cell)
	if (not pre) and player_k >= 0.0:
		pcenter.y -= sin(player_k * PI) * _ts * 0.10
	elif (not pre) and (not anim_vis):
		pcenter.y += sin(_time * 2.4) * _ts * 0.012
	if (not pre) and _bump_t < 1.0:
		pcenter += Vector2(_bump_dir) * sin(_bump_t * PI) * _ts * 0.07
	if player_on_box:
		pcenter.y -= _ts * 0.12
	_draw_player(pcenter)

	# 编号最后统一画在最上层：即使旧我与当前的自己同格也看得见编号
	if not pre:
		for g in _remnants:
			_draw_board_remnant_badge(g)


## 回溯预览时，一个“已经诞生的过去的自己”在光标那一步站的位置：半透明灰色 + 编号，提示它当时也在场。
## steps = 光标那一步时这个旧我已经走了多少步；它在 cells 里循环，位置 = cells[steps % len]（len = 旧路线步数）。
func _draw_preview_remnant(g: Dictionary, steps: int) -> void:
	var cells: Array = g["cells"]
	if cells.is_empty():
		return
	var len: int = int(g["len"])
	if len <= 0:
		return
	var at: Vector2i = cells[clampi(posmod(steps, len), 0, cells.size() - 1)]
	var c: Vector2 = _grid_to_px(Vector2(at))
	var ts: float = _ts
	draw_circle(c, ts * 0.46, Color(0.37, 0.83, 1.0, 0.08))
	draw_arc(c, ts * 0.40, 0.0, TAU, 30, Color(0.55, 0.88, 1.0, 0.55), maxf(1.5, ts * 0.042), true)
	_draw_gray_self(c, ts, 0.55)
	_draw_num_badge(c, ts, int(g["num"]), 0.6)


## 回溯预览时，过去那一刻的“自己”：半透明灰色 + 虚线圈，只作位置提示，不是真的旧我。
func _draw_preview_old_self(c: Vector2) -> void:
	var ts: float = _ts
	draw_circle(c, ts * 0.46, Color(0.60, 0.86, 1.0, 0.07))
	var ring := maxf(1.5, ts * 0.042)
	var seg: int = 14
	for k in seg:
		var a0: float = TAU * float(k) / float(seg)
		draw_arc(c, ts * 0.40, a0, a0 + TAU / float(seg) * 0.55, 4, Color(0.78, 0.88, 1.0, 0.60), ring, true)
	_draw_gray_self(c, ts, 0.62)


## 单向门贴图：贴在两个相邻格子的公共边界上（不占格子）——绿色发光边 + 跨过边界的箭头，箭头指向唯一能通过的方向。
## mid = 边界中点的像素坐标；dir = 允许跨过这条边的方向（与边界垂直）。
func _draw_edge_door(mid: Vector2, dir: Vector2i, alpha: float = 1.0) -> void:
	var s: float = _ts
	var d := Vector2(float(dir.x), float(dir.y))
	var t := Vector2(-d.y, d.x)      # 沿边界的方向
	var u := Vector2(absf(t.x), absf(t.y))
	var v := Vector2(absf(d.x), absf(d.y))
	var pulse: float = 0.5 + 0.5 * sin(_time * 3.0)
	# 沿边界的柔光
	var glow_sz: Vector2 = u * (s * 0.92) + v * (s * 0.30)
	draw_style_box(_sb(Color(C_DOOR_GLOW.r, C_DOOR_GLOW.g, C_DOOR_GLOW.b, 0.28 * alpha), int(s * 0.22)), Rect2(mid - glow_sz * 0.5, glow_sz))
	# 边界发光条：深色描边 + 亮绿内芯
	var bar_sz: Vector2 = u * (s * 0.74) + v * (s * 0.135)
	draw_style_box(_sb(Color(0.05, 0.24, 0.15, 0.92 * alpha), int(s * 0.14)), Rect2(mid - bar_sz * 0.5, bar_sz))
	var core_sz: Vector2 = u * (s * 0.68) + v * (s * 0.07)
	draw_style_box(_sb(Color(C_DOOR_ARROW.r, C_DOOR_ARROW.g, C_DOOR_ARROW.b, (0.80 + 0.20 * pulse) * alpha), int(s * 0.10)), Rect2(mid - core_sz * 0.5, core_sz))
	# 跨过边界的箭头：尾在来源格一侧，尖端指向能通过的方向
	var col := Color(C_DOOR_ARROW.r, C_DOOR_ARROW.g, C_DOOR_ARROW.b, (0.90 + 0.10 * pulse) * alpha)
	var edge := Color(0.05, 0.25, 0.15, 0.9 * alpha)
	var shaft: Array[Vector2] = [
		mid + d * (-s * 0.34) + t * (-s * 0.105),
		mid + d * (s * 0.02) + t * (-s * 0.105),
		mid + d * (s * 0.02) + t * (s * 0.105),
		mid + d * (-s * 0.34) + t * (s * 0.105),
	]
	var head: Array[Vector2] = [
		mid + d * (s * 0.02) + t * (-s * 0.22),
		mid + d * (s * 0.34),
		mid + d * (s * 0.02) + t * (s * 0.22),
	]
	draw_colored_polygon(PackedVector2Array([shaft[0], shaft[1], shaft[2], shaft[3]]), col)
	draw_colored_polygon(PackedVector2Array([head[0], head[1], head[2]]), col)
	var lw: float = maxf(1.2, s * 0.028)
	draw_polyline(PackedVector2Array([shaft[0], shaft[1], shaft[2], shaft[3], shaft[0]]), edge, lw, true)
	draw_polyline(PackedVector2Array([head[0], head[1], head[2], head[0]]), edge, lw, true)


func _draw_box(center: Vector2, on_goal: bool, size: float = -1.0, fade: float = 1.0, desat: float = 0.0) -> void:
	var s: float = _ts if size < 0.0 else size
	# 严格正方形箱子：与格子同大的纯色方块，加一条深色描边
	var body := Rect2(center - Vector2(s * 0.5, s * 0.5), Vector2(s, s))

	var base: Color = C_BOX_OK if on_goal else C_BOX
	var dark: Color = C_BOX_OK_DARK if on_goal else C_BOX_DARK
	base = Color(base.r, base.g, base.b, base.a * fade)
	dark = Color(dark.r, dark.g, dark.b, dark.a * fade)

	if on_goal:
		draw_rect(body.grow(-s * 0.02), Color(0.35, 0.90, 0.65, 0.22 * fade))
	draw_rect(body, base)
	# 深色描边
	draw_rect(body, dark, false, maxf(1.5, s * 0.04))
	# 内凹微光，保持一点点立体但仍是直角
	draw_rect(body.grow(-s * 0.10), Color(1.0, 1.0, 1.0, 0.10 * fade))


func _draw_player(c: Vector2, size: float = -1.0) -> void:
	var s: float = _ts if size < 0.0 else size
	# 严格正方形玩家：与箱子同大的方块，蓝色，用两只眼睛指示朝向（Parabox 风格）
	var body := Rect2(c - Vector2(s * 0.5, s * 0.5), Vector2(s, s))
	draw_rect(body, C_PLAYER_RIM)
	draw_rect(body.grow(-s * 0.07), C_PLAYER_BODY)
	draw_rect(body, C_PLAYER_RIM, false, maxf(1.5, s * 0.04))
	# 眼睛：两个黑色小方块，朝向由 _facing 偏移
	var look := Vector2(_facing) * s * 0.04
	var eye_y: float = c.y - s * 0.05 + look.y
	for sx in [-1.0, 1.0]:
		var ep := Vector2(c.x + sx * s * 0.14 + look.x, eye_y)
		var pr := s * 0.055
		var off := Vector2(float(_facing.x) * s * 0.03, float(_facing.y) * s * 0.025)
		draw_rect(Rect2(ep + off - Vector2(pr, pr), Vector2(pr * 2.0, pr * 2.0)), C_PLAYER_EYE)


## 棋盘上的循环旧我：环状旧路（实线 = 一步步走的，虚线 = 旧路线尽头瞬间跳回起点）+ 灰色旧我；时间模式下高亮并画出下一步箭头。
func _draw_board_remnant(g: Dictionary) -> void:
	var cells: Array = g["cells"]
	if cells.size() < 2:
		return
	var ts: float = _ts
	var in_time: bool = _view == VIEW_TIME
	var pts := PackedVector2Array()
	for k in cells.size():
		pts.append(_grid_to_px(Vector2(cells[k])))
	# 旧路线本体：每一步走出来的站位，用实线连起来
	draw_polyline(pts, Color(0.47, 0.83, 1.0, 0.40 if in_time else 0.22), maxf(1.5, ts * 0.05), true)
	# 衔尾蛇回头：从旧路线尽头瞬间回到环起点，用暖色虚线区分于一步步走的实线，并带箭头指明跳转方向
	var jump_from: Vector2 = pts[pts.size() - 1]
	var jump_to: Vector2 = pts[0]
	var jump_vec: Vector2 = jump_to - jump_from
	var jump_len: float = jump_vec.length()
	var start_px: Vector2 = jump_to
	if jump_len > 0.5:
		var jdir: Vector2 = jump_vec / jump_len
		var jump_col := Color(1.0, 0.80, 0.42, 0.80 if in_time else 0.52)
		_draw_dashed_segment(jump_from, jump_to - jdir * ts * 0.20, jump_col, maxf(1.5, ts * 0.055), ts * 0.15, ts * 0.11)
		# 落点处的箭头（指向环起点）
		var head_size: float = ts * 0.15
		var head_tip: Vector2 = jump_to - jdir * ts * 0.14
		_draw_chevron(head_tip - jdir * head_size, jdir, head_size, jump_col)
		# 跳转较长时，虚线中段再加一个同向箭头，一眼看出这是“瞬间跳回”
		if jump_len > ts * 2.0:
			_draw_chevron(jump_from.lerp(jump_to, 0.46), jdir, ts * 0.13, jump_col)
	# 起点（分叉点）画一个小菱形，提示这是衔尾蛇咬住的位置
	var dr: float = ts * 0.10
	draw_colored_polygon(PackedVector2Array([
		start_px + Vector2(0.0, -dr), start_px + Vector2(dr, 0.0),
		start_px + Vector2(0.0, dr), start_px + Vector2(-dr, 0.0),
	]), Color(0.55, 0.88, 1.0, 0.85 if in_time else 0.55))
	var c: Vector2 = _remnant_draw_center(g)
	if in_time:
		draw_circle(c, ts * 0.48, Color(0.37, 0.83, 1.0, 0.10))
		draw_arc(c, ts * 0.42, 0.0, TAU, 36, Color(0.55, 0.88, 1.0, 0.66), maxf(1.5, ts * 0.045), true)
		_draw_remnant_step_arrow(g, c)
	elif _draw_ghost_waiting.has(int(g["num"])):
		# 玩家走完后、副本起身前的停顿里：还没出发的副本闪一圈暖色光环（蓄势），提示“马上轮到它”
		var beat: float = 0.5 + 0.5 * sin(_time * 20.0 + float(g["num"]) * 1.3)
		draw_arc(c, ts * (0.40 + 0.05 * beat), 0.0, TAU, 30, Color(1.0, 0.82, 0.45, 0.30 + 0.45 * beat), maxf(1.5, ts * 0.05), true)
	_draw_gray_self(c, ts, 1.0)


## 从 a 到 b 的虚线，用来表示瞬时跳转（不是一步步走出来的路）。
func _draw_dashed_segment(a: Vector2, b: Vector2, col: Color, width: float, dash: float, gap: float) -> void:
	var total: float = a.distance_to(b)
	if total < 0.5:
		return
	var dirv: Vector2 = (b - a) / total
	var pos: float = 0.0
	while pos < total:
		var seg_end: float = minf(pos + dash, total)
		draw_line(a + dirv * pos, a + dirv * seg_end, col, width, true)
		pos = seg_end + gap


## 虚线中段的箭头，指明瞬间跳转的方向（落点是环起点）。
func _draw_chevron(center: Vector2, dirv: Vector2, size: float, col: Color) -> void:
	var perp := Vector2(-dirv.y, dirv.x)
	var tip: Vector2 = center + dirv * size
	var back: Vector2 = center - dirv * size * 0.55
	draw_colored_polygon(PackedVector2Array([tip, back + perp * size * 0.85, back - perp * size * 0.85]), col)


## 循环旧我在棋盘上的绘制中心（带轻微上下浮动）。回放期间会按时间线画在两格之间的滑行位置。
func _remnant_draw_center(g: Dictionary) -> Vector2:
	var c: Vector2
	var num: int = int(g["num"])
	if _draw_ghost_override.has(num):
		c = _grid_to_px(_draw_ghost_override[num])
	else:
		c = _grid_to_px(Vector2(_remnant_cell(g)))
	c.y += sin(_time * 2.2 + float(num)) * _ts * 0.012
	return c


## 循环旧我左上角的编号，画在玩家之上。
func _draw_board_remnant_badge(g: Dictionary) -> void:
	if (g["cells"] as Array).is_empty():
		return
	_draw_num_badge(_remnant_draw_center(g), _ts, int(g["num"]), 1.0)


## 时间模式下，从循环旧我指向“下一步”（你走一步它就跟到哪）的箭头。
## 下一步如果是走到旧路线尽头后瞬间跳回环起点，箭头直接指向起点并用跳转的暖色。
func _draw_remnant_step_arrow(g: Dictionary, ghost_px: Vector2) -> void:
	var cells: Array = g["cells"]
	var n: int = int(g["len"])
	var idx: int = clampi(int(g["idx"]), 0, maxi(0, n - 1))
	if n <= 0 or cells.size() < 2:
		return
	var from_cell: Vector2i = cells[idx]
	var to_cell: Vector2i
	var col := Color(0.60, 0.92, 1.0, 0.90)
	if idx + 1 >= n:
		to_cell = cells[0]
		col = Color(1.0, 0.80, 0.42, 0.95)
	else:
		to_cell = cells[idx + 1]
	var from_px: Vector2 = _grid_to_px(Vector2(from_cell))
	var to_px: Vector2 = _grid_to_px(Vector2(to_cell))
	var delta: Vector2 = to_px - from_px
	if delta.length() < 0.5:
		return
	_draw_chevron(ghost_px.lerp(to_px, 0.62), delta.normalized(), _ts * 0.13, col)


## 灰色旧我。
func _draw_gray_self(c: Vector2, s: float, fade: float = 1.0) -> void:
	var body := Rect2(c - Vector2(s * 0.5, s * 0.5), Vector2(s, s))
	draw_rect(body, Color(0.24, 0.28, 0.36, 0.96 * fade))
	draw_rect(body.grow(-s * 0.07), Color(0.52, 0.58, 0.68, 0.97 * fade))
	draw_rect(body, Color(0.20, 0.24, 0.31, 0.96 * fade), false, maxf(1.5, s * 0.04))
	for sx in [-1.0, 1.0]:
		var ep := Vector2(c.x + sx * s * 0.14, c.y - s * 0.05)
		var pr := s * 0.055
		draw_rect(Rect2(ep + Vector2(0.0, s * 0.025) - Vector2(pr, pr), Vector2(pr * 2.0, pr * 2.0)), Color(0.20, 0.24, 0.31, 0.96 * fade))


## 副本左上角的编号（登记先后顺序）。
func _draw_num_badge(c: Vector2, s: float, num: int, fade: float = 1.0) -> void:
	var bp: Vector2 = c + Vector2(-0.42, -0.42) * s
	var br: float = s * 0.20
	draw_circle(bp, br, Color(0.07, 0.10, 0.16, 0.95 * fade))
	draw_circle(bp, br * 0.82, Color(0.93, 0.95, 1.0, 1.0 * fade))
	var txt := str(num)
	var fsz: int = int(clampf(s * 0.26, 9.0, 15.0))
	var tw: Vector2 = _bold_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
	draw_string(_bold_font, bp + Vector2(-tw.x * 0.5, fsz * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.10, 0.14, 0.22, 1.0 * fade))


## 箱子撞墙爆炸：扩散的橙红光圈 + 碎屑。
func _draw_blasts() -> void:
	for b in _blasts:
		var raw: float = float(b["t"])
		if raw < 0.0:
			continue  # 回放还没走到爆炸那一刻
		var t: float = clampf(raw, 0.0, 1.0)
		var c: Vector2 = _grid_to_px(Vector2(b["cell"]))
		var e: float = _ease(t)
		var a: float = 1.0 - t
		draw_circle(c, _ts * (0.18 + 0.42 * e), Color(1.0, 0.62, 0.22, 0.38 * a))
		draw_circle(c, _ts * (0.10 + 0.22 * e), Color(1.0, 0.86, 0.45, 0.55 * a))
		draw_arc(c, _ts * (0.20 + 0.68 * e), 0.0, TAU, 32, Color(1.0, 0.72, 0.30, 0.92 * a), maxf(2.0, _ts * 0.07), true)
		for k in 8:
			var ang: float = TAU * float(k) / 8.0 + 0.4
			var dirv := Vector2(cos(ang), sin(ang))
			var p0: Vector2 = c + dirv * _ts * (0.26 + 0.62 * e)
			var p1: Vector2 = c + dirv * _ts * (0.40 + 0.92 * e)
			draw_line(p0, p1, Color(1.0, 0.80, 0.42, 0.85 * a), maxf(1.5, _ts * 0.055), true)


func _draw_confetti() -> void:
	for p in _confetti:
		var sz: float = p["size"]
		draw_set_transform(p["pos"], float(p["rot"]), Vector2(1.0, 0.55 + 0.45 * absf(sin(_time * 7.0 + float(p["phase"])))))
		draw_rect(Rect2(-sz * 0.5, -sz * 0.32, sz, sz * 0.64), p["color"])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_toast() -> void:
	if _toast_t <= 0.0 or _toast_text == "":
		return
	var vs: Vector2 = get_viewport_rect().size
	var a: float = snappedf(clampf(_toast_t / 0.28, 0.0, 1.0), 0.1)
	if a <= 0.0:
		return
	var fsz := 17
	var txt_size: Vector2 = _ui_font.get_string_size(_toast_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
	var w: float = txt_size.x + 46.0
	var h: float = 40.0
	var rect := Rect2(roundf((vs.x - w) * 0.5), vs.y - BOTTOM_H - 68.0, w, h)
	draw_style_box(_sb(Color(0.06, 0.09, 0.15, 0.92 * a), 18, 1, Color(_toast_col.r, _toast_col.g, _toast_col.b, 0.75 * a)), rect)
	draw_string(_ui_font, rect.position + Vector2(23.0, 27.0), _toast_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(_toast_col.r, _toast_col.g, _toast_col.b, a))


func _draw_arrow_glyph(center: Vector2, dir: Vector2i, size: float, col: Color) -> void:
	var v := Vector2(dir)
	var perp := Vector2(-v.y, v.x)
	var tip: Vector2 = center + v * size
	var back: Vector2 = center - v * size * 0.55
	draw_colored_polygon(PackedVector2Array([tip, back + perp * size * 0.85, back - perp * size * 0.85]), col)
