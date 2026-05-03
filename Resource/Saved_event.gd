class_name Saved_event
extends Resource

@export var Reminders:Array = []

func add_event(day: String, month: String, year: String, event: String, Unix: int, Embed:PackedFloat32Array) -> void:
	var new_event = {
		"day": day,
		"month": month,
		"year": year,
		"event": event,
		"Unix": Unix,
		"Embed": Embed
	}
	Reminders.append(new_event)
