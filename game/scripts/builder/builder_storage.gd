class_name BuilderStorage
extends RefCounted
## Maps on disk: user://maps/<slug>.json (IndexedDB in the browser, kept
## between visits), plus export (download) and import (file picker).

static var root_dir := "user://maps"
static var _js_refs: Array = []      ## JavaScript callbacks must stay referenced


static func _slug(name: String) -> String:
	var out := ""
	for c in name.to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
		elif not out.ends_with("-"):
			out += "-"
	out = out.strip_edges().trim_prefix("-").trim_suffix("-")
	return out if out != "" else "map"


## Write the map; returns its path. A map keeps its own file once saved;
## a new map whose name is taken gets "-2", "-3", ...
static func save(map: BuilderMap) -> String:
	DirAccess.make_dir_recursive_absolute(root_dir)
	var path := map.file
	if path == "" or not path.begins_with(root_dir + "/"):
		var base := _slug(map.name)
		path = "%s/%s.json" % [root_dir, base]
		var k := 2
		while FileAccess.file_exists(path):
			path = "%s/%s-%d.json" % [root_dir, base, k]
			k += 1
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("BuilderStorage: can't write %s" % tmp)
		return ""
	var d := map.to_dict()
	d["saved"] = int(Time.get_unix_time_from_system())
	f.store_string(JSON.stringify(d))
	f.close()
	# write then swap, so a crash mid-save never leaves a half file
	DirAccess.rename_absolute(tmp, path)
	map.file = path
	return path


## Saved maps, newest first: {"name", "path", "size": Vector2, "modified": int}.
static func list() -> Array:
	var out: Array = []
	var dir := DirAccess.open(root_dir)
	if dir == null:
		return out
	for fn in dir.get_files():
		if not fn.ends_with(".json"):
			continue
		var path := "%s/%s" % [root_dir, fn]
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var size: Array = d.get("size", [100, 150])
		out.append({"name": String(d.get("name", fn.get_basename())), "path": path,
			"size": Vector2(float(size[0]), float(size[1])),
			"modified": int(d.get("saved", FileAccess.get_modified_time(path)))})
	out.sort_custom(func(a, b): return a["modified"] > b["modified"] or (a["modified"] == b["modified"] and a["path"] > b["path"]))
	return out


static func load(path: String) -> BuilderMap:
	if not FileAccess.file_exists(path):
		return null
	var m := BuilderMap.from_dict(JSON.parse_string(FileAccess.get_file_as_string(path)))
	if m:
		m.file = path
	return m


static func delete(path: String) -> void:
	if path.begins_with(root_dir + "/") and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## Download the map as a file (browser), or write it to user://exports/.
## Returns where it went.
static func export_file(map: BuilderMap) -> String:
	var name := _slug(map.name) + ".mtbmap.json"
	var bytes := JSON.stringify(map.to_dict()).to_utf8_buffer()
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(bytes, name, "application/json")
		return name
	DirAccess.make_dir_recursive_absolute("user://exports")
	var path := "user://exports/" + name
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_buffer(bytes)
		f.close()
	return ProjectSettings.globalize_path(path)


## Ask the player for a map file; calls callback(BuilderMap or null).
static func import_file(callback: Callable) -> void:
	if OS.has_feature("web"):
		var doc: JavaScriptObject = JavaScriptBridge.get_interface("document")
		var input: JavaScriptObject = doc.createElement("input")
		input.type = "file"
		input.accept = ".json,application/json"
		var on_text := JavaScriptBridge.create_callback(func(args: Array) -> void:
			callback.call(from_text(String(args[0])))
			_js_refs.clear())
		var on_change := JavaScriptBridge.create_callback(func(_args: Array) -> void:
			if input.files.length > 0:
				input.files[0].text().then(on_text))
		_js_refs = [input, on_text, on_change]
		input.addEventListener("change", on_change)
		input.click()
		return
	var tree := Engine.get_main_loop() as SceneTree
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(["*.json ; Map files"])
	fd.use_native_dialog = true
	fd.file_selected.connect(func(p: String) -> void:
		callback.call(from_text(FileAccess.get_file_as_string(p)))
		fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	tree.root.add_child(fd)
	fd.popup_centered_ratio(0.6)


static func from_text(text: String) -> BuilderMap:
	return BuilderMap.from_dict(JSON.parse_string(text))
