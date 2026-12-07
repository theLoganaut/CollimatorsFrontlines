class_name Demo
extends RefCounted
## The demo build's switches (data/demo.json; the `demo` branch): locations
## held back for release, and whether the Hangar locks parts not seen yet.

const PATH := "res://data/demo.json"
static var _data = null

static func _d() -> Dictionary:
	if _data == null:
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
		_data = parsed if typeof(parsed) == TYPE_DICTIONARY else {}
	return _data

## Location ids held back from the demo.
static func hidden_locations() -> Array:
	return _d().get("hidden_locations", [])

static func location_hidden(id: String) -> bool:
	return hidden_locations().has(id)

## sectors.json locations without the hidden ones.
static func visible_locations(all: Array) -> Array:
	return all.filter(func(l): return not location_hidden(str(l.get("id", ""))))

## The Hangar only mounts parts the pilot has seen.
static func lock_unseen_parts() -> bool:
	return bool(_d().get("lock_unseen_parts", false))
