extends SceneTree
## Writes every sound the Sfx autoload knows (synthesized or from files) to build/trailer/sfx/<key>.wav,
## for trailer_edit.py to mix under the footage from the recorder's "sfx" events.
##   Godot --headless --path . -s art_src/trailer/sfx_dump.gd

func _initialize() -> void:
	_dump.call_deferred()

func _dump() -> void:
	await process_frame
	var sfx := root.get_node_or_null("Sfx")
	if sfx == null:
		printerr("sfx_dump: no Sfx autoload")
		quit(1)
		return
	var dir := ProjectSettings.globalize_path("res://build/trailer/sfx")
	DirAccess.make_dir_recursive_absolute(dir)
	var n := 0
	for key in sfx._streams:
		var s = sfx._streams[key]
		var src := ProjectSettings.globalize_path(AttackFxData.SOUND_DIR + key + ".wav")
		if FileAccess.file_exists(src): # the attack sounds are files already: copy them as they are
			DirAccess.copy_absolute(src, dir.path_join(key + ".wav"))
			n += 1
		elif s is AudioStreamWAV:
			s.save_to_wav(dir.path_join(key + ".wav"))
			n += 1
		else:
			printerr("sfx_dump: %s isn't a WAV stream" % key)
	print("sfx_dump: %d sounds -> %s" % [n, dir])
	quit()
