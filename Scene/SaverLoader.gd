class_name SaverLoader
extends Node

func save_game(reminders:Array) -> void:
	var saved_data:Saved_event = Saved_event.new()
	saved_data.Reminders = reminders
	ResourceSaver.save(saved_data, "res://Resource/Data/reminder.tres")
	print("saved")
	pass
	
func load_game() -> Array:
	var saved_data:Saved_event = load("res://Resource/Data/reminder.tres") as Saved_event
	print("loaded")
	if saved_data == null:
		return []
	return saved_data.Reminders
