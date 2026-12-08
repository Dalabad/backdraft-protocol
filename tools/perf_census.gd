extends SceneTree
## Which models carry the triangles: groups visible meshes by maker + mesh type.
const MainScript = preload("res://scripts/core/main.gd")
var game: Node
func _initialize() -> void:
	game = MainScript.new()
	game.manual_step = true
	root.add_child(game)
	_run.call_deferred()
func _run() -> void:
	game.start_mission(1, 42)
	var rows := {}
	var total := 0
	var stack: Array[Node] = [game]
	var cache := {}
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Node3D and not n.visible:
			continue
		stack.append_array(n.get_children())
		if n is MeshInstance3D and n.mesh:
			var p := n.get_parent()
			var maker := ""
			while p and maker == "":
				if p.get_script():
					maker = p.get_script().resource_path.get_file()
				p = p.get_parent()
			var m: Mesh = n.mesh
			if not cache.has(m):
				cache[m] = m.get_faces().size() / 3
			var key := "%s | %s" % [maker, m.get_class()]
			if n in game.block_meshes:
				key = "BUILDING BLOCK"
			if not rows.has(key):
				rows[key] = [0, 0, 0]
			rows[key][0] += 1
			rows[key][1] += cache[m]
			rows[key][2] = max(rows[key][2], cache[m])
			total += cache[m]
		if n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh:
			var t: int = n.multimesh.mesh.get_faces().size() / 3 * n.multimesh.visible_instance_count if n.multimesh.visible_instance_count >= 0 else n.multimesh.mesh.get_faces().size() / 3 * n.multimesh.instance_count
			var key2 := "MULTIMESH " + str(n.get_parent().name)
			rows[key2] = [n.multimesh.instance_count, t, n.multimesh.mesh.get_faces().size() / 3]
			total += t
	var keys := rows.keys()
	keys.sort_custom(func(a, b): return rows[a][1] > rows[b][1])
	print("CENSUS total %d tris" % total)
	for k in keys.slice(0, 14):
		print("CENSUS %8d tris %5d models (max %6d each)  %s" % [rows[k][1], rows[k][0], rows[k][2], k])
	quit()
