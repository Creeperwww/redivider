class_name HistoryTree
extends RefCounted
## 时间线（历史树）：每一次成功的移动是一个节点。
## 撤销 = 指针回到父节点（历史保留）；正常移动必定创建节点。
## 时间回溯分叉（add_jump）时，旧节点保留，但从分叉点摘下旧子分支、挂上跳转节点。
## 每个节点还记着 log_idx：这个节点对应的时刻，玩家实际走过的路径（动画/旧我用的 _log）已经走到第几格。

var nodes: Array[Dictionary] = []
var current: int = 0


func reset(player: Vector2i, boxes: Array[Vector2i]) -> void:
	nodes.clear()
	nodes.append({
		"id": 0,
		"parent": -1,
		"dir": Vector2i.ZERO,
		"kind": "root",
		"depth": 0,
		"player": player,
		"boxes": boxes.duplicate(),
		"moves": 0,
		"pushes": 0,
		"pushed": false,
		"log_idx": 0,
		"children": [] as Array[int],
	})
	current = 0


## 记录一步成功移动，返回（可能复用已有分支后的）新指针节点 id。
func record_move(dir: Vector2i, pushed: bool, player: Vector2i, boxes: Array[Vector2i], moves: int, pushes: int, log_idx: int = -1) -> int:
	var cur: Dictionary = nodes[current]
	for cid in cur["children"]:
		if nodes[cid]["kind"] == "move" and nodes[cid]["dir"] == dir:
			current = int(cid)
			return current
	var id: int = nodes.size()
	nodes.append({
		"id": id,
		"parent": current,
		"dir": dir,
		"kind": "move",
		"depth": int(cur["depth"]) + 1,
		"player": player,
		"boxes": boxes.duplicate(),
		"moves": moves,
		"pushes": pushes,
		"pushed": pushed,
		"log_idx": log_idx if log_idx >= 0 else moves,
		"children": [] as Array[int],
	})
	cur["children"].append(id)
	current = id
	return id


## 从 parent 的子分支里摘掉 child（不删节点：旧时间线仍保留在 nodes 里）。
func detach_child(parent_id: int, child_id: int) -> void:
	if parent_id < 0 or parent_id >= nodes.size():
		return
	var ch: Array = nodes[parent_id]["children"]
	var at: int = ch.find(child_id)
	if at != -1:
		ch.remove_at(at)


## 在 parent_id 下新建一个时间回溯分叉节点：盘面/计数与 parent 相同，深度 +1，成为当前节点。
func add_jump(parent_id: int, player: Vector2i, boxes: Array, moves: int, pushes: int, log_idx: int = -1) -> int:
	if parent_id < 0 or parent_id >= nodes.size():
		return current
	var par: Dictionary = nodes[parent_id]
	var id: int = nodes.size()
	nodes.append({
		"id": id,
		"parent": parent_id,
		"dir": Vector2i.ZERO,
		"kind": "jump",
		"depth": int(par["depth"]) + 1,
		"player": player,
		"boxes": boxes.duplicate(),
		"moves": moves,
		"pushes": pushes,
		"pushed": false,
		"log_idx": log_idx if log_idx >= 0 else moves,
		"children": [] as Array[int],
	})
	(par["children"] as Array).append(id)
	current = id
	return id


func undo() -> bool:
	if current == 0:
		return false
	current = int(nodes[current]["parent"])
	return true


## 完整快照（全部节点深拷贝 + 当前指针），用于主场景的撤销栈（回溯后也能撤销回旧时间线）。
func snapshot() -> Dictionary:
	return {
		"nodes": nodes.duplicate(true),
		"current": current,
	}


## 从快照原样恢复：节点、分支挂载关系、当前指针都回到快照那一刻。
func restore(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	nodes.assign((snap["nodes"] as Array).duplicate(true))
	current = int(snap["current"])


func node(id: int) -> Dictionary:
	return nodes[id]


func depth_of(id: int) -> int:
	return int(nodes[id]["depth"])


## 从根节点到 id 的节点 id 列表（时间线）。
func path_to(id: int) -> Array[int]:
	var out: Array[int] = []
	var cur: int = id
	while cur >= 0:
		out.append(cur)
		cur = int(nodes[cur]["parent"])
	out.reverse()
	return out


## id 是否在 anc 之后（含 anc 本身）。
func is_ancestor(anc: int, id: int) -> bool:
	if anc < 0 or id < 0 or anc >= nodes.size() or id >= nodes.size():
		return false
	var cur: int = id
	while cur >= 0:
		if cur == anc:
			return true
		cur = int(nodes[cur]["parent"])
	return false


## 连续时间段 anc..id 的节点 id（含两端），按时间顺序；不合法时返回空数组。
func segment_ids(anc: int, id: int) -> Array[int]:
	var out: Array[int] = []
	if not is_ancestor(anc, id):
		return out
	var cur: int = id
	while cur != anc:
		out.append(cur)
		cur = int(nodes[cur]["parent"])
	out.append(anc)
	out.reverse()
	return out


## 连续时间段 anc..id 的节点（含两端，按时间顺序）；不合法时返回空数组。
func segment(anc: int, id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Array[int] = segment_ids(anc, id)
	for nid in ids:
		out.append(nodes[nid])
	return out


## 叶子分支数（时间线条数）。
func branch_count() -> int:
	if nodes.size() <= 1:
		return 0
	var leaves := 0
	for n in nodes:
		if int(n["parent"]) >= 0 and (n["children"] as Array).is_empty():
			leaves += 1
	return leaves
