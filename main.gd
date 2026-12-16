extends Node2D

func _ready() -> void:
	var loaded: Dictionary = SaveManager.consume_pending_load()
	if not loaded.is_empty():
		call_deferred("_apply_pending_save", loaded)

func _apply_pending_save(loaded: Dictionary) -> void:
	SaveManager.apply_loaded_state(loaded)
