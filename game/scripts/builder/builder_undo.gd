class_name BuilderUndo
extends RefCounted
## Undo/redo as pairs of functions. push() runs the change; undo() runs its
## inverse. Brush strokes, path edits and piece edits all go through here.

const LIMIT := 200

var _done: Array = []      ## {"do": Callable, "undo": Callable, "label": String}
var _undone: Array = []


func push(do_fn: Callable, undo_fn: Callable, label: String) -> void:
	do_fn.call()
	record(do_fn, undo_fn, label)


## Add a change that has already been applied (e.g. a finished brush drag).
func record(do_fn: Callable, undo_fn: Callable, label: String) -> void:
	_done.append({"do": do_fn, "undo": undo_fn, "label": label})
	_undone.clear()
	while _done.size() > LIMIT:
		_done.pop_front()


func undo() -> bool:
	if _done.is_empty():
		return false
	var e: Dictionary = _done.pop_back()
	e["undo"].call()
	_undone.append(e)
	return true


func redo() -> bool:
	if _undone.is_empty():
		return false
	var e: Dictionary = _undone.pop_back()
	e["do"].call()
	_done.append(e)
	return true


func last_label() -> String:
	return "" if _done.is_empty() else String(_done[-1]["label"])


func clear() -> void:
	_done.clear()
	_undone.clear()
