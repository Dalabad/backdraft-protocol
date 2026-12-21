extends SceneTree
## Key sheet export for the printable key list (tools/key_sheet_pdf.py): renders the All keys
## keyboard (key_map.gd) at 3x on a transparent background to keys_<lang>.png and writes
## keys_<lang>.json with every job, its keys and its text, grouped as on the help card.
## Needs a window (not --headless): the dummy renderer draws nothing.
##   Godot --audio-driver Dummy --path . -s res://tools/key_sheet.gd -- <out dir> <de|en>

const KeyMap = preload("res://scripts/ui/key_map.gd")
const SCALE := 3.0

var out := ""
var lang := "de"
var vp: SubViewport
var km: Control
var frames := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	lang = args[1] if args.size() > 1 else "de"
	TranslationServer.set_locale(lang)
	km = KeyMap.new()
	vp = SubViewport.new()
	vp.transparent_bg = true
	vp.size = Vector2i((km.custom_minimum_size * SCALE).ceil()) + Vector2i(4, 8)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var holder := Control.new()
	holder.scale = Vector2(SCALE, SCALE)
	holder.position = Vector2(2, 2)
	holder.add_child(km)
	vp.add_child(holder)
	root.add_child(vp)


func _process(_delta: float) -> bool:
	frames += 1
	if frames < 4:
		return false
	vp.get_texture().get_image().save_png(out.path_join("keys_%s.png" % lang))
	_write_json()
	return true


## Every job once, in the help card's group order; the ten bay keys as one row.
func _write_json() -> void:
	var groups: Array = []
	for g: String in KeyMap.GROUP_ORDER:
		var rows: Array = []
		var bays_done := false
		for act: String in KeyMap.ACTS:
			if KeyMap.ACTS[act][0] != g:
				continue
			if act.begins_with("bay"):
				if bays_done:
					continue
				bays_done = true
				rows.append({"keys": ["1", "…", "9", "0"],
					"title": tr("keys.bay.title").replace("%d", "1–10"),
					"text": tr("keys.bay.text").replace("%d", "1–10") + " (6–10: " + tr("keys.bay.more") + ")"})
				continue
			rows.append({"keys": Array(km.labels_for(act)), "title": tr("keys.%s.title" % act), "text": tr("keys.%s.text" % act)})
		groups.append({"name": tr(KeyMap.GROUPS[g].name), "color": KeyMap.GROUPS[g].color.to_html(false), "rows": rows})
	var data := {"lang": lang, "heading": tr("help.all_keys").strip_edges(), "groups": groups}
	var f := FileAccess.open(out.path_join("keys_%s.json" % lang), FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "  "))
