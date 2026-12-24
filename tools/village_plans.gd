extends SceneTree
## Draws generated maps (districts.gd), checks each one and prints what is wrong with it.
##   godot --headless --path . -s res://tools/village_plans.gd -- <city|mixed|villages> <first seed> <count> [<folder for the rows>]

const Districts = preload("res://scripts/core/districts.gd")
const Tool = preload("res://tools/city_plans.gd")


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for s in range(int(args[1]), int(args[1]) + int(args[2])):
		var t := Time.get_ticks_msec()
		var rows := Districts.draw(args[0], s)
		var ms := Time.get_ticks_msec() - t
		print(args[0], " ", s, " ", ms, " ms, try ", Districts.last_try, " ", "NO PLAN" if rows.is_empty() else str(Tool.stats(rows)))
		if args.size() > 3:
			var f := FileAccess.open("%s/%s_%d.txt" % [args[3], args[0], s], FileAccess.WRITE)
			f.store_string("\n".join(rows))
			f.close()
	quit()
